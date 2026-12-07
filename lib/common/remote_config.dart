import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/sensitive_cipher.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/custom/http/panel_http.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_sources.dart';
import 'package:fl_clash/common/sites.dart';

import 'obf_key.dart'; // 内置主/备用 configKey 还原
import 'package:fl_clash/enum/enum.dart';

/// 远程站点配置（oss-config 格式，每站点一份）
///
/// 明文格式见 docs/oss-config-fields.md（字段口径已按代码校准，含签名与 https 迁移注意）。
///
/// 加密格式（与官方加密工具一致）：
///   `{ "data": "<base64>" }` 或裸 base64
///   data = base64( IV[16B] + sha256(明文)[16B] + AES-256-CBC 密文 )
///
/// P2-17 完整性签名（Ed25519，过渡期，**内嵌单文件版**）：
///   OSS 硬限制=一个链接只能出一个独立文件（无法旁挂 .sig），签名直接内嵌在
///   密文包装里：`{ "data": "<base64>", "sig": "<base64>" }`。
///   签名覆盖对象 = **data 字符串的 UTF-8 字节**（对字符串值签名而非文件原始
///   字节——OSS/代理的传输重编码、JSON 序列化差异均不影响验证）。
///   旧客户端忽略未知 `sig` 字段，完全兼容（无签名时走现状行为）。
///   迁移步骤：
///   1) `python3 scripts/sign_remote_config.py keygen -k lfexp-config.pem`
///      生成 Ed25519 密钥对；
///   2) 公钥 raw hex 已注入下方 [_remoteConfigSignPubKeyHex]（注入点）；
///   3) 发布前 `python3 scripts/sign_remote_config.py sign <配置文件> -k
///      lfexp-config.pem`——**就地内嵌** sig 后整个文件上传 OSS（单文件）；
///   4) 客户端解析包装后验证 sig。带了 sig 但验签失败则不解密；未带 sig 且
///      未声明 require_sig 时只告警仍解密；声明 require_sig 时必须验过才解密。

/// configKey 仍是服务端覆盖入口；空值必须保持现网共享 legacy seed。
Uint8List _keyFromPlain(String plain) =>
    Uint8List.fromList(sha256.convert(utf8.encode(plain)).bytes);

/// 现网共享 legacy 密钥：sha256(cfgSalt + cfgKeyParts)，与旧发布端逐字节一致。
Uint8List _legacyConfigKey() => deriveRemoteConfigLegacyKey();
Uint8List? _builtinConfigKey() {
  try {
    return _keyFromPlain(restoreConfigKey());
  } catch (_) {
    return null;
  }
}

Uint8List? _builtinConfigKeyAlt() {
  try {
    final alt = restoreConfigKeyAlt();
    return alt == null ? null : _keyFromPlain(alt);
  } catch (_) {
    return null;
  }
}

/// 候选解密密钥，按优先级排好并去重；解密按这个顺序**依次试解**，命中即停。
///   1) extraPlainKeys：测试注入或调用方临时给的密钥
///   2) 服务端/站点给的 configKey（现网正常路径）
///   3) 内置主 key（本地还原，防站点字段与 payload 短暂不同步）
///   4) 内置备用 key（换密钥迁移期：新老 payload 都能解，切 key 不用再发版）
///   5) 现网共享 legacy seed（老发布端写的老 payload）
///
/// 轮换口径见 docs/oss-config-fields.md 第十一节。机密性本来就弱（密钥内嵌客户端），
/// 真实性靠 Ed25519 签名兜，多试几把候选不会削弱这一点。
List<Uint8List> _deriveKeys([
  String? configKey,
  List<String> extraPlainKeys = const [],
]) {
  final keys = <Uint8List>[];
  void add(Uint8List? key) {
    if (key == null || key.isEmpty) {
      return;
    }
    for (final exist in keys) {
      if (_bytesEqual(exist, key)) {
        return;
      }
    }
    keys.add(key);
  }

  for (final plain in extraPlainKeys) {
    if (plain.isNotEmpty) {
      add(_keyFromPlain(plain));
    }
  }
  if (configKey != null && configKey.isNotEmpty) {
    add(_keyFromPlain(configKey));
  }
  add(_builtinConfigKey());
  add(_builtinConfigKeyAlt());
  add(_legacyConfigKey());
  return keys;
}

/// 解密远程配置密文，返回明文 JSON Map（oss-config 单对象格式）。
///
/// 按 [_deriveKeys] 的顺序依次试解：这把对不上就换下一把，全都不对才回 null。
/// 换密钥时只要先发一版内置两把 key 的客户端，之后 payload 在主 key 与备用 key 之间
/// 来回切（含回滚）都不需要再发版；包格式完全没变，只是多试几把。
/// 测试直接调它：注入 extraPlainKeys 就能造出「只有备用 key 解得开」的样本。
Map<String, dynamic>? decryptRemoteConfigData(
  String data, {
  String? configKey,
  List<String> extraPlainKeys = const [],
}) {
  final buf = base64.decode(data);
  if (buf.length < 48) return null;
  final iv = buf.sublist(0, 16);
  final sha = buf.sublist(16, 32);
  final ciphertext = buf.sublist(32);
  final keys = _deriveKeys(configKey, extraPlainKeys);
  for (var i = 0; i < keys.length; i++) {
    List<int> plaintext;
    try {
      final encrypter = enc.Encrypter(
        enc.AES(enc.Key(keys[i]), mode: enc.AESMode.cbc),
      );
      plaintext = encrypter.decryptBytes(
        enc.Encrypted(Uint8List.fromList(ciphertext)),
        iv: enc.IV(Uint8List.fromList(iv)),
      );
    } catch (_) {
      continue;
    }
    final calcSha = sha256.convert(plaintext).bytes.sublist(0, 16);
    if (!_bytesEqual(calcSha, sha)) {
      continue;
    }
    final Map<String, dynamic> parsed;
    try {
      final decoded = jsonDecode(utf8.decode(plaintext));
      parsed = decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      continue;
    }
    if (i > 0) {
      commonPrint.log('oss-config 用第 ${i + 1} 把候选密钥解开（密钥轮换迁移期正常）');
    }
    return parsed;
  }
  return null;
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 内置 Ed25519 公钥（raw 32 字节 hex）—— **公钥注入点**（P2-17）：
/// 占位值 `PENDING_REPLACE_WITH_REAL_PUBKEY`，主审生成真实密钥对后替换
/// （见文件头迁移步骤；替换前签名校验整体跳过，保持现状行为）。
const _remoteConfigSignPubKeyHex =
    '030b148fb62cccf38d086bf5c3533b21460b5abd592b224ff17f10110121b295';

bool get _remoteConfigSignEnabled =>
    !_remoteConfigSignPubKeyHex.startsWith('PENDING_REPLACE');

List<int> _hexDecode(String hex) {
  final result = <int>[];
  for (var i = 0; i + 1 < hex.length; i += 2) {
    result.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return result;
}

/// 验证内嵌签名（过渡期：失败仅记日志不拦截）。
/// 签名覆盖 = 包装 JSON 里 `data` 字符串的 UTF-8 字节；sig 同文件内嵌
///（OSS 单文件硬限制，无法旁挂 .sig）。
Future<bool> checkRemoteConfigSignature(
  String data,
  String sigB64, {
  String? url,
  String? pubKeyHex,
}) async {
  final hex = pubKeyHex ?? _remoteConfigSignPubKeyHex;
  if (!_remoteConfigSignEnabled && pubKeyHex == null) {
    return false; // 公钥未注入：迁移期跳过（现状行为）
  }
  try {
    final algorithm = Ed25519();
    final verified = await algorithm.verify(
      utf8.encode(data),
      signature: Signature(
        base64.decode(sigB64),
        publicKey: SimplePublicKey(_hexDecode(hex), type: KeyPairType.ed25519),
      ),
    );
    if (verified) {
      commonPrint.log(
        'remote config signature verified${url == null ? '' : ': $url'}',
      );
    } else {
      // 过渡期：验证失败仅记日志不拦截（配置仍经 AES+sha 自校验）；
      // 全量覆盖后应改为抛异常拒绝下发
      commonPrint.log(
        'remote config signature verification FAILED${url == null ? '' : ': $url'}',
        logLevel: LogLevel.error,
      );
    }
    return verified;
  } catch (e) {
    // 签名格式损坏等异常按「验证未通过」处理，不阻断配置下发（过渡期）
    commonPrint.log(
      'remote config signature check error: $e',
      logLevel: LogLevel.warning,
    );
    return false;
  }
}

/// 从单个地址拉取并解密，返回明文配置 Map（单请求超时 12s，收敛）
Future<Map<String, dynamic>> _fetchFromUrl(
  String url, {
  String? configKey,
}) async {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  // OSS 配置是控制面流量：强制直连（与订阅下载同款 connectV4），不进内核代理
  // —— 否则首次安装/隧道未就绪时 OSS 拉取也被黑洞，而站点无内置兜底域名。
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      // 强制直连：同 _directDio，覆盖 overrides 强设的 findProxy。
      client.findProxy = (_) => 'DIRECT';
      client.connectionFactory = connectPanelV4;
      return client;
    },
  );
  final res = await dio.get<Uint8List>(
    url,
    options: Options(responseType: ResponseType.bytes),
  );
  var data = utf8.decode(res.data ?? Uint8List(0), allowMalformed: true).trim();
  // 兼容 { "data": "<base64>", "sig": "<可选>", "require_sig": <可选> } 与裸 base64。
  // sig 内嵌单文件，签名覆盖 data 字符串字节。require_sig 为 true 时必须先验过才解密。
  var requireSig = false;
  var sigPresent = false;
  var verified = false;
  try {
    final parsed = jsonDecode(data);
    if (parsed is Map && parsed['data'] is String) {
      data = parsed['data'] as String;
      requireSig = parsed['require_sig'] == true;
      final sig = parsed['sig'];
      if (sig is String && sig.trim().isNotEmpty) {
        sigPresent = true;
        verified = await checkRemoteConfigSignature(data, sig.trim(), url: url);
      } else if (!requireSig) {
        commonPrint.log(
          'remote config signature missing${' ($url)'}',
          logLevel: LogLevel.warning,
        );
      }
    }
  } catch (_) {}
  // 带了签名却没验过，或者 OSS 声明必须签名但没验过：不解密。
  if ((sigPresent || requireSig) && !verified) {
    throw Exception('remote config signature required ($url)');
  }
  if (data.isEmpty) {
    throw Exception(currentAppLocalizations.remoteConfigEmpty(url));
  }
  final config = decryptRemoteConfigData(data, configKey: configKey);
  if (config == null) {
    throw Exception(currentAppLocalizations.remoteConfigDecryptFailed(url));
  }
  // 明文里的声明被签名覆盖，删掉外层包装的 require_sig 仍然拒绝连接。
  if (config['require_sig'] == true && !verified) {
    throw Exception('remote config signature required ($url)');
  }
  return config;
}

/// 拉取远程站点配置：**并发**请求全部地址，取第一个成功（最坏单 URL 超时 12s）；
/// 全部失败时抛最后错误；总超时 [totalTimeout]（默认 120s）兜底。
/// 调用方不得内置站点兜底（远程为唯一站点来源）。
Future<SiteConfig> fetchRemoteSiteConfig(
  List<String> urls, {
  required SiteConfig base,
  Duration totalTimeout = const Duration(seconds: 120),
}) async {
  final list = urls.where((u) => u.trim().isNotEmpty).toList();
  if (list.isEmpty) {
    throw Exception(currentAppLocalizations.remoteConfigNoEndpoint);
  }
  final completer = Completer<Map<String, dynamic>>();
  String? lastError;
  var pending = list.length;
  for (final url in list) {
    _fetchFromUrl(url, configKey: base.configKey)
        .then((config) {
          if (!completer.isCompleted) completer.complete(config);
        })
        .catchError((Object e) {
          lastError = e.toString();
          pending--;
          if (!completer.isCompleted && pending == 0) {
            completer.completeError(
              Exception(
                lastError ?? currentAppLocalizations.remoteConfigFetchFailed,
              ),
            );
          }
        });
  }
  try {
    final config = await completer.future.timeout(
      totalTimeout,
      onTimeout: () => throw Exception(
        currentAppLocalizations.remoteConfigTimeout(totalTimeout.inSeconds),
      ),
    );
    // 顺带应用网络检测探测源（oss-config 可选字段，两级各自独立）：
    //   ip-sources = 一级出口源（境外域名，开代理时回代理节点出口）
    //   ip-sources-domestic = 二级兜底源（一级全失败才用，国内直连可达）
    // 缺字段/坏条目时保持内置默认（见 IpSources.applyRemote）。
    IpSources.applyRemote(
      config['ip-sources'],
      domestic: config['ip-sources-domestic'],
    );
    commonPrint.log(
      '[DELAY] 远程配置 minLatencyThresholdMs=${config['minLatencyThresholdMs']} '
      'latencyReductionPct=${config['latencyReductionPct']}',
    );
    // 成功即写本地缓存（断网/死隧道时兜底放行用，后续成功会自动覆盖）
    unawaited(saveRemoteSiteCache(base.id, config));
    return base.copyWithRemote(config);
  } on TimeoutException {
    throw Exception(
      currentAppLocalizations.remoteConfigTimeout(totalTimeout.inSeconds),
    );
  }
}

/// —— 本地缓存（last-known-good）——
/// 目的：断网 / VPN 死隧道 / 更新 App 后残留态等场景不再把用户卡在门禁页
/// （2026-10-07 实机反馈「更新后偶发 Failed host lookup 卡住」，与 iOS 线同一套）。
Future<void> saveRemoteSiteCache(
  String siteId,
  Map<String, dynamic> config,
) async {
  try {
    final file = File('${await appPath.homeDirPath}/remote_site_$siteId.json');
    // 2026-11-20：OSS/API 配置属于「安装后获取的配置」，落盘一律密文
    //（SensitiveCipher：AES-256-CBC + HMAC，enc1: 前缀，密钥绑定安装实例）。
    // 初始化失败时 encrypt 返回原文，读取端两种都认，不阻塞启动。
    final raw = jsonEncode({
      'fetchedAt': DateTime.now().toIso8601String(),
      'config': config,
    });
    await file.writeAsString(SensitiveCipher.encrypt(raw) ?? raw);
  } catch (_) {
    // 缓存写失败不影响主流程
  }
}

/// 读取本地缓存的远程配置；无缓存/损坏时返回 null。
Future<SiteConfig?> loadCachedRemoteSiteConfig(SiteConfig base) async {
  try {
    final file = File('${await appPath.homeDirPath}/remote_site_${base.id}.json');
    if (!await file.exists()) return null;
    final stored = await file.readAsString();
    // 兼容升级前的明文缓存：decrypt 对非 enc1: 内容原样返回。
    final parsed = jsonDecode(SensitiveCipher.decrypt(stored) ?? stored);
    if (parsed is! Map) return null;
    final config = parsed['config'];
    if (config is! Map<String, dynamic>) return null;
    IpSources.applyRemote(
      config['ip-sources'],
      domestic: config['ip-sources-domestic'],
    );
    return base.copyWithRemote(config);
  } catch (_) {
    return null;
  }
}
