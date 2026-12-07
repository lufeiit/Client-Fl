import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../enum/enum.dart';

import 'file.dart';
import 'path.dart';
import 'print.dart';

/// 订阅密文的「信封」：与 <id>.yaml 同目录、后缀 .enc.json 的自述元数据。
///
/// 为什么需要它（2026-10-26 真机取证）：订阅落盘是**密文**，能不能解全靠元数据里
/// 的 subscribeIv / subscribeEncrypted；而 `Profiles.put` 的数据库写入是 unawaited 的，
/// 下载完成后 App 一旦被挂起（锁屏、切后台），文件已经写成新密文、元数据却还停在
/// 上一批 —— 于是文件是密文、元数据写着明文，本地兜底和内核都读不懂，用户看到的就
/// 是「订阅下载成功但切换节点里没有节点」。信封与密文在同一条 await 链里写，读时又
/// 用 cipherSha 自检，错批立刻可辨，不再依赖那个可能滞后的标记。
class SubscribeEnvelope {
  SubscribeEnvelope({
    required this.iv,
    required this.cipherSha,
    this.plainSha,
    this.plainLen,
    this.tsMs = 0,
  });

  /// 这批密文下发时用的 X-IV（32 个 hex 字符）
  final String iv;

  /// 密文文件字节的 sha256 前 16 hex：用于判断信封是不是**这一份**文件的
  final String cipherSha;

  /// 面板 X-Content-Sha（gzip 后的明文 sha 前 16 hex），解出来可直接校验
  final String? plainSha;

  /// 解密解压后的明文长度，仅用于日志/排查
  final int? plainLen;

  final int tsMs;

  static String sha16(Uint8List bytes) {
    return sha256.convert(bytes).toString().substring(0, 16);
  }

  static Future<File> _getFile(String profileId) async {
    return File(await appPath.getProfileEnvelopePath(profileId));
  }

  /// 写入信封（与密文文件同一条 await 链调用，别放进 fire-and-forget）
  static Future<void> write({
    required String profileId,
    required String iv,
    required Uint8List cipher,
    String? plainSha,
    int? plainLen,
  }) async {
    final body = jsonEncode({
      'v': 1,
      'iv': iv,
      'cipherSha': sha16(cipher),
      if (plainSha != null) 'plainSha': plainSha,
      if (plainLen != null) 'plainLen': plainLen,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final file = await _getFile(profileId);
      await file.safeWriteAsString(body);
      commonPrint.log(
        '[SUBSCRIBE] 信封已落盘 profile=$profileId cipherSha=${sha16(cipher)} '
        'iv=${iv.length}字符 plain=${plainLen ?? -1}',
      );
    } catch (e) {
      commonPrint.log(
        '[SUBSCRIBE] 信封写入失败 profile=$profileId：$e',
        logLevel: LogLevel.warning,
      );
    }
  }

  /// 读取信封；文件不存在/内容坏了给 null（调用方退回数据库标记）
  static Future<SubscribeEnvelope?> read(String profileId) async {
    try {
      final file = await _getFile(profileId);
      if (!await file.exists()) return null;
      final obj = jsonDecode(await file.readAsString());
      if (obj is! Map) return null;
      final iv = obj['iv'];
      if (iv is! String || iv.isEmpty) return null;
      return SubscribeEnvelope(
        iv: iv,
        cipherSha: (obj['cipherSha'] is String)
            ? obj['cipherSha'] as String
            : '',
        plainSha: (obj['plainSha'] is String)
            ? obj['plainSha'] as String
            : null,
        plainLen: (obj['plainLen'] is int) ? obj['plainLen'] as int : null,
        tsMs: (obj['ts'] is int) ? obj['ts'] as int : 0,
      );
    } catch (e) {
      commonPrint.log(
        '[SUBSCRIBE] 信封读取失败 profile=$profileId：$e',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  /// 订阅改成明文 / 删除订阅时清掉，避免留一个解不开的陈旧信封
  static Future<void> remove(String profileId) async {
    try {
      final file = await _getFile(profileId);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// 信封是否对得上这份密文文件（对不上就是错批，别信它的 iv）
  bool matches(Uint8List cipher) {
    if (cipherSha.isEmpty) return false;
    return cipherSha == sha16(cipher);
  }
}
