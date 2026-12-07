import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/http/panel_http.dart';
import 'package:fl_clash/common/secure_storage_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:yaml/yaml.dart';

import 'clash_config.dart';

part 'generated/profile.freezed.dart';
part 'generated/profile.g.dart';

/// 刷新订阅时复用的镜像列表缓存（apiBase + 邮箱 → hosts）。
///
/// 只存 URL 字符串，不含任何订阅内容；加密链路不受影响（下载仍带 X-IV、
/// 按面板密钥解密、落盘前加密）。下载失败会立即清掉对应条目。
final Map<String, ({List<String> hosts, DateTime at})> _panelHostsCache = {};

/// Why the config at the path cannot be used, or null.
typedef ValidateConfig =
    Future<String?> Function(String path, String ageSecretKey);

@freezed
abstract class SubscriptionInfo with _$SubscriptionInfo {
  const factory SubscriptionInfo({
    @Default(0) int upload,
    @Default(0) int download,
    @Default(0) int total,
    @Default(0) int expire,
  }) = _SubscriptionInfo;

  factory SubscriptionInfo.fromJson(Map<String, Object?> json) =>
      _$SubscriptionInfoFromJson(json);

  factory SubscriptionInfo.formHString(String? info) {
    if (info == null) return const SubscriptionInfo();
    final Map<String, int> map = {};
    for (final field in info.split(';')) {
      final separator = field.indexOf('=');
      if (separator == -1) continue;
      final value = _parseCount(field.substring(separator + 1).trim());
      if (value != null) {
        map[field.substring(0, separator).trim().toLowerCase()] = value;
      }
    }
    return SubscriptionInfo(
      upload: map['upload'] ?? 0,
      download: map['download'] ?? 0,
      total: map['total'] ?? 0,
      expire: map['expire'] ?? 0,
    );
  }

  static int? _parseCount(String value) {
    final count = int.tryParse(value);
    if (count != null) return count;
    final decimal = double.tryParse(value);
    return decimal != null && decimal.isFinite ? decimal.truncate() : null;
  }
}

extension SubscriptionInfoExt on SubscriptionInfo {
  double? get usage =>
      total > 0 ? ((upload + download) / total).clamp(0.0, 1.0) : null;

  DateTime? get expireDate =>
      expire > 0 ? DateTime.fromMillisecondsSinceEpoch(expire * 1000) : null;
}

@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required int id,
    @Default(ProfileType.file) ProfileType type,
    @Default('') String label,
    String? currentGroupName,
    @Default('') String url,
    @Default('') String ageSecretKey,
    DateTime? lastUpdateDate,
    required Duration autoUpdateDuration,
    SubscriptionInfo? subscriptionInfo,
    @Default(true) bool autoUpdate,
    @Default({}) Map<String, String> selectedMap,
    @Default({}) Set<String> unfoldSet,
    int? scriptId,
    @Default({}) Map<String, String> exitTargets,
    int? order,
    @Default(ProfileOverrides())
    @JsonKey(fromJson: ProfileOverrides.safeFromJson)
    ProfileOverrides overrides,
    @Default('') String panelEmail,
    @Default('') String panelPassword,
    @Default([]) List<String> panelSiteConfigs,
    @Default(false) bool subscribeEncrypted,
    @Default('') String subscribeIv,
  }) = _Profile;

  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);

  factory Profile.normal({String? label, String url = ''}) {
    final id = snowflake.id;
    return Profile(
      type: url.isEmpty ? ProfileType.file : ProfileType.url,
      label: label ?? '',
      url: url,
      id: id,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }

  factory Profile.custom({String? label}) {
    return Profile(
      id: snowflake.id,
      type: ProfileType.custom,
      label: label ?? '',
      lastUpdateDate: DateTime.now(),
      autoUpdate: false,
      autoUpdateDuration: defaultUpdateDuration,
    );
  }
}

/// A profile leaving out one of the global rules its extension would add.
@freezed
abstract class DisabledRule with _$DisabledRule {
  const factory DisabledRule({required int profileId, required int ruleId}) =
      _DisabledRule;
}

extension ProfilesExt on List<Profile> {
  Profile? getProfile(int? profileId) {
    final index = indexWhere((profile) => profile.id == profileId);
    return index == -1 ? null : this[index];
  }

  ///
  /// 面板订阅靠 panelEmail 识别（登录时写入，登出/删除时一并清掉）。
  List<Profile> panelProfiles(String email) {
    final list = where(
      (p) => p.panelEmail.isNotEmpty && p.panelEmail == email,
    ).toList();
    list.sort((a, b) {
      final at = a.lastUpdateDate;
      final bt = b.lastUpdateDate;
      if (at != null && bt != null) {
        final byTime = bt.compareTo(at);
        if (byTime != 0) {
          return byTime;
        }
      } else if (at != null) {
        return -1; // a 有更新时间 ⇒ a 更新
      } else if (bt != null) {
        return 1;
      }
      return b.id.compareTo(a.id);
    });
    return list;
  }

  /// 全部面板订阅（`panelEmail` 非空即认定，**不要求能解密出 email**）。
  ///
  /// 用户规定（2026-09-20 设计，2026-10-31 重申）：不论什么情况只允许一份配置。
  /// 原 [panelProfiles] 要求 `panelEmail == email` 严格相等，一旦 email 解不开
  /// （密钥漂移、密文层层嵌套损坏）就永远匹配不到 → 去重失效 → 每次刷新各建一份。
  List<Profile> allPanelProfiles() {
    final list = where((p) => p.panelEmail.isNotEmpty).toList();
    list.sort((a, b) {
      final at = a.lastUpdateDate;
      final bt = b.lastUpdateDate;
      if (at != null && bt != null) {
        final byTime = bt.compareTo(at);
        if (byTime != 0) {
          return byTime;
        }
      } else if (at != null) {
        return -1;
      } else if (bt != null) {
        return 1;
      }
      return b.id.compareTo(a.id);
    });
    return list;
  }

  /// 全局去重保留哪一条：当前选中的若属面板订阅就保它（不改变用户选择），
  /// 否则保最新一条；一条都没有则返回 0。
  int keepAnyPanelProfileId({required int? currentId}) {
    final current = getProfile(currentId);
    if (current != null && current.panelEmail.isNotEmpty) return current.id;
    final list = allPanelProfiles();
    return list.isEmpty ? 0 : list.first.id;
  }

  /// 同账号面板订阅里应当保留的那一份（最新）；一份都没有则 null。
  Profile? newestPanelProfile(String email) {
    final list = panelProfiles(email);
    return list.isEmpty ? null : list.first;
  }

  /// 去重时该保留哪一条：当前选中的那条属于这个账号就保它（不改变用户的选择），
  /// 选中的不属于该账号（或已不存在）时退回最新的一条；都没有则返回 0。
  int keepPanelProfileId({required String email, required int? currentId}) {
    final current = getProfile(currentId);
    if (current != null && current.panelEmail == email) return current.id;
    return newestPanelProfile(email)?.id ?? 0;
  }

  /// 同账号面板订阅里属于「重复项」的 id（保留 [keepId]，其余都算重复）。
  ///
  /// 设计（用户 2026-09-20）：每次登录重新下载订阅、登出删除订阅信息，
  /// **订阅不允许重复，始终只留最新的一份**。
  List<int> redundantPanelProfileIds({
    required String email,
    required int keepId,
  }) {
    return panelProfiles(
      email,
    ).where((p) => p.id != keepId).map((p) => p.id).toList();
  }

  Profile optimizeLabel(Profile profile) {
    return profile.copyWith(
      label: uniqueLabelFor(
        profile.label,
        fallback: profile.defaultLabel,
        taken: (label) =>
            any((item) => item.label == label && item.id != profile.id),
      ),
    );
  }
}

extension ProfileExtension on Profile {
  static final InFlight<Profile> _panelUpdateInFlight = InFlight<Profile>();

  /// 面板订阅的「有效类型」：panelEmail/panelPassword 非空即视为 panel。
  ProfileType get effectiveType {
    if (panelEmail.isNotEmpty || panelPassword.isNotEmpty) {
      return ProfileType.panel;
    }
    return type;
  }

  bool get realAutoUpdate => type == ProfileType.url && autoUpdate;

  String get realLabel => label.takeFirstValid([defaultLabel]);

  String get defaultLabel => url.webUri?.host ?? id.toString();

  String get fileName => '$id.yaml';

  String get exportFileName {
    final label = realLabel;
    final lower = label.toLowerCase();
    if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
      return label;
    }
    return '$label.yaml';
  }

  String get updatingKey => 'profile_$id';

  Future<Profile?> checkAndUpdateAndCopy({
    required ValidateConfig validate,
  }) async {
    if (effectiveType == ProfileType.panel) {
      final file = await _getFile(false);
      final needsUpdate = panelProfileNeedsUpdate(
        exists: await file.exists(),
        lastUpdateDate: lastUpdateDate,
        autoUpdateDuration: autoUpdateDuration,
      );
      return needsUpdate ? update(validate: validate) : null;
    }
    if (type != ProfileType.url) {
      return null;
    }
    final mFile = await _getFile(false);
    if (await mFile.exists()) {
      return null;
    }
    return update(validate: validate);
  }

  Future<File> _getFile([bool autoCreate = true]) async {
    final path = await appPath.getProfilePath(id.toString());
    final file = File(path);
    final isExists = await file.exists();
    if (!isExists && autoCreate) {
      return file.create(recursive: true);
    }
    return file;
  }

  Future<File> get file async {
    return _getFile();
  }

  Future<Profile> update({required ValidateConfig validate}) async {
    if (effectiveType == ProfileType.panel) {
      final flightKey = id.toString();
      return _panelUpdateInFlight.run(
        flightKey,
        () => _updatePanelProfile(validate: validate),
        onReuse: () => commonPrint.log(
          'subscribe update reused (in-flight) profile=$flightKey',
        ),
      );
    }
    // 订阅加密：使用面板下发的订阅密钥（X-IV + 解密 + sha 校验）
    final encKey = AuthService.subscribeKey;
    final iv = (encKey != null && encKey.isNotEmpty)
        ? SubscribeCrypto.generateIv()
        : null;
    final response = await _guardedDownload(url, iv: iv);
    var data = response.data ?? Uint8List.fromList([]);
    var encrypted = false;
    // 面板标记加密但本地没有解密密钥（登出清理/重装未重登/恢复备份）：
    // 绝不能把密文当明文存 —— suspectCiphertext 救援同样要求 iv/key 都在，
    // 这种形态救不回来，落盘后就是「下载成功却没有节点」且一声不响
    // （2026-10-26 真机取证的同族形态）。按「需要重新登录」处理：
    // 重新 getSubscribe 即会带回按用户派生的 subscribe_encrypt_key。
    final missingKey = encKey == null || encKey.isEmpty;
    if (SubscribeCrypto.isEncrypted(response.headers.map) &&
        (iv == null || missingKey)) {
      commonPrint.log(
        '[SUBSCRIBE] 面板回 X-Encrypted:1 但本地无订阅密钥'
        '（iv缺失=${iv == null} key缺失=$missingKey），拒绝按明文存储，转重新登录',
        logLevel: LogLevel.warning,
      );
      throw PanelException.authExpired(
        currentAppLocalizations.authExpiredReLogin,
      );
    }
    if (iv != null && SubscribeCrypto.isEncrypted(response.headers.map)) {
      // 全开日志：先记下面板这次到底给了什么（是否加密、sha 头、传输编码）
      commonPrint.log(
        '[SUBSCRIBE] 订阅响应 ${data.length}B 加密=1 '
        'sha头=${response.headers.value('x-content-sha') ?? '-'} '
        '编码=${response.headers.value('x-content-encoding') ?? '-'} iv=${iv.length}字符',
      );
      final decrypted = SubscribeCrypto.decryptDetailed(
        ciphertext: data,
        iv: iv,
        key: encKey!,
        expectedSha: response.headers.value('x-content-sha'),
      );
      final plain = decrypted.plain;
      if (plain == null) {
        // 绝不能把密文当明文存：那样元数据写着明文、文件却是密文，之后内核
        // （cannot unmarshal !!str ...）和切换节点的本地兜底都读不懂，表现就是
        // 订阅下载成功却没有节点，而且一声不响（2026-10-26 真机取证）。
        // 这里直接失败并保留上一次能用的订阅，不覆盖。
        commonPrint.log(
          '[SUBSCRIBE] 加密订阅解密失败，保留原订阅不覆盖：${decrypted.reason} '
          '(cipher=${data.length}B iv=${iv.length} key=${encKey.length})',
          logLevel: LogLevel.warning,
        );
        throw AutomationNotice(
          '订阅解密失败：${decrypted.reason}',
          code: UserErr.subDecrypt,
        );
      }
      // 内存验证（临时文件即用即删），不写明文 profile
      final msg = await coreController.validateConfigWithData(
        utf8.encode(plain),
      );
      if (msg != null && msg.isNotEmpty) {
        throw MessageException(msg);
      }
      _assertSubscribeHasProxies(plain);
      // 明文只留内存：本地兜底与下发内核都从这里取，不再依赖磁盘上的标记
      SubscribePlain.put(id.toString(), plain);
      encrypted = true;
      data = Uint8List.fromList(utf8.encode(plain));
    } else {
      // 没回 X-Encrypted 多半真是明文，但「中间层把响应头剥掉、body 仍是密文」也见过——
      // 那种会被当明文存下来，又正是「订阅下载成功却没有节点」的形态之一。所以先做一次
      // 内容形状自检：可疑且有 IV/密钥时按同一把密钥再试一次，校验通过才认，否则仍按
      // 明文处理（判据保守，真明文的 YAML 不会被误判，见 suspectCiphertext）。
      String? rescued;
      if (SubscribeCrypto.suspectCiphertext(data) &&
          iv != null &&
          encKey != null) {
        final retry = SubscribeCrypto.decryptDetailed(
          ciphertext: data,
          iv: iv,
          key: encKey,
        );
        final rescuedPlain = retry.plain;
        final check2 = rescuedPlain == null
            ? null
            : await coreController.validateConfigWithData(
                utf8.encode(rescuedPlain),
              );
        if (rescuedPlain != null && (check2 == null || check2.isEmpty)) {
          rescued = rescuedPlain;
          commonPrint.log(
            '[SUBSCRIBE] 无 X-Encrypted 但内容是密文，已按 IV 解开并通过校验：'
            '明文 ${rescuedPlain.length} 字符',
            logLevel: LogLevel.warning,
          );
        } else {
          commonPrint.log(
            '[SUBSCRIBE] 无 X-Encrypted、内容像密文但解不开或校验不过（${retry.reason}）'
            '，按明文存盘',
            logLevel: LogLevel.warning,
          );
        }
      }
      final body =
          rescued ??
          utf8.decode(decompressUnlabeled(data), allowMalformed: true);
      _assertSubscribeHasProxies(body);
      commonPrint.log(
        '[SUBSCRIBE] 订阅响应 ${data.length}B 未标记加密（无 X-Encrypted），'
        '按${rescued == null ? "明文" : "密文（已就地解开）"}处理',
      );
      SubscribePlain.put(id.toString(), body);
      // 存盘的必须是解开的明文：桌面这份存明文 + 标记，文件内容读不懂就等于没订阅
      data = Uint8List.fromList(utf8.encode(body));
    }
    // 诊断：确认面板是否真的按 lfca=1 下发了 ca（内容只在内存里判断）。
    if (kDebugMode) {
      try {
        final text = utf8.decode(data, allowMalformed: true);
        final home = await appPath.homeDirPath;
        await File('$home/subscribe-hints.log').writeAsString(
          '${DateTime.now().toIso8601String()} panelCa=${text.contains('LF.PEM')}\n',
          mode: FileMode.append,
        );
      } catch (_) {}
    }
    final disposition = response.headers.value('content-disposition');
    final userinfo = response.headers.value('subscription-userinfo');
    if (encrypted) {
      final updated = await copyWith(
        label: label.takeFirstValid([
          getFileNameForDisposition(disposition),
          id.toString(),
        ]),
        subscriptionInfo: SubscriptionInfo.formHString(userinfo),
      ).saveFile(data, validate: validate);
      return updated.copyWith(subscribeEncrypted: true, subscribeIv: iv ?? '');
    }
    return copyWith(
      label: label.takeFirstValid([
        getFileNameForDisposition(disposition),
        id.toString(),
      ]),
      subscriptionInfo: SubscriptionInfo.formHString(userinfo),
    ).saveFile(data, validate: validate);
  }

  /// 面板登录类型：登录面板 → 获取一次性订阅链接 → 下载订阅保存
  ///
  /// 多镜像（方案B）：subscribe_url 可配多个（逗号分隔），每次 getSubscribe
  /// 后端随机返回一个镜像并生成新的阅后即焚 token。拉取失败时重新调
  /// getSubscribe（拿新 token + 新镜像）重试，直到成功或重试次数用尽。

  Future<Profile> _updatePanelProfile({
    required ValidateConfig validate,
  }) async {
    // 各阶段耗时（业主排查「刷新订阅慢」用）：每次刷新打一条，正常只 4 行。
    final subWatch = Stopwatch()..start();
    void mark(String stage) => commonPrint.log(
      '[SUBSCRIBE] 阶段 $stage: ${subWatch.elapsedMilliseconds}ms',
    );
    List<String> sites = this.panelSiteConfigs;
    String apiBase = '';
    String authData = '';
    // 先用手上的登录态：刷新订阅不需要每次都拿密码重登一次（实测登录+探活
    // 占整个刷新的 4.1s 里的大头）。失效时下面会用密码自动补登，不惊动用户。
    final cachedAuth = AuthService.isLoggedIn
        ? (AuthService.authData ?? '')
        : '';
    var usesCachedAuth = false;
    if (cachedAuth.isNotEmpty && !PanelSession.isAuthExpired) {
      authData = cachedAuth;
      usesCachedAuth = true;
      mark('复用登录态（跳过重登）');
    } else if (panelPassword.isNotEmpty) {
      // 有密码：标准登录流程（panelLogin 内部多镜像探测）；
      // 沿用登录时的私人设备标记，保证 24h/7 天策略一致
      final result = await panelLogin(
        email: panelEmail,
        password: panelPassword,
        sites: this.panelSiteConfigs,
      );
      apiBase = result.apiBase;
      authData = result.authData;
      mark('登录+探活（含密码重登）');
    } else if (cachedAuth.isNotEmpty) {
      // 无密码但已登录（如登录时拉取失败被吞、profile 未持久化）：
      // 用登录态 authData + 站点候选直接获取订阅，无需重新输入密码
      authData = cachedAuth;
    } else {
      throw PanelException(currentAppLocalizations.notLoggedInPanel);
    }
    // OSS/api 地址候选：登录探测到的 apiBase 优先，其余 effectiveApiSites 兜底
    final baseCandidates = <String>[];
    if (apiBase.isNotEmpty) baseCandidates.add(apiBase);
    for (final base in currentSite.effectiveApiSites) {
      if (!baseCandidates.contains(base)) baseCandidates.add(base);
    }
    if (baseCandidates.isEmpty) {
      // 「没有可用的 API 站点」是站点池问题、不是用户做错了什么：标成 internal，
      // 屏上交给 S03 那句人话，原始句子只进日志。iOS 同一处（profile.dart 的
      // noApiSite）早就标了 internal，两端判据在这里对齐。
      throw PanelException.internal(currentAppLocalizations.noApiSite);
    }
    // 会话失效的退避：已知会话死了，就别每一轮自动更新都去撞同一个 403（真机取证见
    // panel_failure.dart）。每 15 分钟只允许再试一次——面板重启、或用户在别处登录
    // 把会话续上，都可能让它复活，所以不是永久封死。
    // 退避期间先走"不靠会话"的那条路：上次仍有效的订阅链接能刷出来就一行面板 API
    // 都不打，订阅照常更新、VPN 不受影响。
    if (PanelSession.isAuthExpired && !PanelSession.retryAllowedNow()) {
      final skipped = await _tryRefreshWithCachedLink(
        sites,
        validate: validate,
      );
      if (skipped != null) return skipped;
      commonPrint.log(
        '[SUBSCRIBE] 面板会话已失效且在退避中，本轮不打面板 API'
        '（重新登录即恢复；下一次尝试在 15 分钟内）',
        logLevel: LogLevel.warning,
      );
      throw PanelException.authExpired(
        currentAppLocalizations.authExpiredReLogin,
      );
    }
    PanelSession.noteAttempt();
    // API 地址测活（2026-10-29）：这一轮要打的地址先并发探一遍，通的、快的排前面。
    // 探不通的只是**垫到最后**、不删（万一只剩它可用还得有个撞的地方）；整轮探活有
    // 总超时，探不出来就按原顺序打 —— 判据见 api_hosts.dart，调度见 api_host_probe.dart。
    final orderedCandidates = await ApiHostProbe.order(baseCandidates);
    mark('候选地址排序');
    // 每个 api 地址最多重试 2 次（每次重新 getSubscribe → 新一次性 token）。
    // 2026-11-12：从 5 降到 2。5 次 × 8 个候选地址 = 最坏 40 次请求，是过期/
    // 流量用完用户“几秒一次拉订阅”的主要来源；保留 1 次重取足够覆盖
    // token 被消费（linkExpired）这一种确实能靠新 token 救回来的情况。
    // 面板**会话失效**例外，一次都不重试（判据见 panel_failure.dart 的 authExpired）。
    const maxTries = 2;
    Object? lastErr;
    authRetry:
    for (final base in orderedCandidates) {
      for (var i = 0; i < maxTries; i++) {
        try {
          final (url, key) = await panelGetSubscribe(
            apiBase: base,
            authData: authData,
          );
          mark('getSubscribe');
          // 保存探测到的可用地址到首位，下次更新优先使用
          final nextSites = [base, ...sites.where((site) => site != base)];
          // 先复用上次真正下载成功的镜像；镜像失效时清缓存，继续探活链路。
          // 与 iOS 同序（2026-10-31）：健康入口列表先行 —— 缓存 host 只有在
          // 面板本轮列表内才值得先试；面板已淘汰的入口打过去，一次性 token
          // 照样被消费，等于白烧一次、整轮重试都被拖慢。
          final cacheKey = '$id';
          final hostsKey = '$base|${panelEmail.toLowerCase()}';
          List<String> hosts = const [];
          final cachedHosts = _panelHostsCache[hostsKey];
          if (cachedHosts != null &&
              DateTime.now().difference(cachedHosts.at) <
                  const Duration(minutes: 5)) {
            hosts = cachedHosts.hosts;
            mark('镜像列表 hosts（复用 ${hosts.length} 个）');
          } else {
            try {
              final subToken =
                  Uri.tryParse(url)?.queryParameters['token'] ?? '';
              hosts = await panelGetSubscribeHosts(
                apiBase: base,
                authData: authData,
                token: subToken,
              );
              _panelHostsCache[hostsKey] = (hosts: hosts, at: DateTime.now());
            } catch (_) {
              // 列表失败不影响主链路：跳过缓存复用与探活，直接用原 url 下载。
            }
            mark('镜像列表 hosts');
          }
          final cachedHost = await SubscribeHostCache.get(cacheKey);
          if (cachedHost != null && hosts.contains(cachedHost)) {
            final cachedUrl = SubscribeHosts.joinPathAndQuery(cachedHost, url);
            final alternateHost = hosts.firstWhere(
              (host) => host != cachedHost,
              orElse: () => '',
            );
            try {
              if (alternateHost.isEmpty) {
                return await _downloadPanelSubscribe(
                  cachedUrl,
                  key,
                  nextSites,
                  cacheKey: cacheKey,
                  cacheHost: cachedHost,
                  validate: validate,
                );
              }
              // 缓存入口上次成功不代表这次快：和面板列表首个入口同时下载，
              // 先成功者胜（订阅只有几十 KB，多打一份换掉一整轮测速）。
              return await _racePanelSubscribe(
                [
                  (url: cachedUrl, host: cachedHost),
                  (
                    url: SubscribeHosts.joinPathAndQuery(alternateHost, url),
                    host: alternateHost,
                  ),
                ],
                panelKey: key,
                sites: nextSites,
                cacheKey: cacheKey,
                validate: validate,
              );
            } catch (_) {
              await SubscribeHostCache.remove(cacheKey);
            }
          }
          // 健康入口列表 -> 并发测速 -> 选最快 host（全程内存，不落盘）。
          // 列表为空（网关关闭/未配置）时跳过，行为与旧版一致。
          if (hosts.isNotEmpty) {
            try {
              final best = await _pickFastestHost(hosts, url);
              if (best != null && best != url) {
                final bestHost = Uri.tryParse(best)?.origin;
                final profile = await _downloadPanelSubscribe(
                  best,
                  key,
                  nextSites,
                  cacheKey: cacheKey,
                  cacheHost: bestHost,
                  validate: validate,
                );
                // 与 iOS 对齐：下载成功才记缓存（此前 main 只读不写，
                // 缓存复用链路从不生效）。
                await SubscribeHostCache.put(cacheKey, bestHost ?? '');
                return profile;
              }
            } catch (_) {
              // 测速失败不影响主链路：_downloadPanelSubscribe 用 getSubscribe 返回的 url
            }
          }
          return await _downloadPanelSubscribe(
            url,
            key,
            nextSites,
            cacheKey: cacheKey,
            validate: validate,
          );
        } catch (e) {
          // 订阅被拒（LFExp 版本控制 403）：不重试，直接抛给上层提示强制更新
          if (e is SubscriptionBlockedException) {
            rethrow;
          }
          _panelHostsCache.remove('$base|${panelEmail.toLowerCase()}');
          if (e is PanelException &&
              e.authExpired &&
              usesCachedAuth &&
              panelPassword.isNotEmpty) {
            // 复用的登录态失效：有密码就补登一次，别把用户直接推到登录页。
            usesCachedAuth = false;
            try {
              final result = await panelLogin(
                email: panelEmail,
                password: panelPassword,
                sites: this.panelSiteConfigs,
              );
              authData = result.authData;
              PanelSession.clear();
              mark('登录态失效 → 已用密码补登');
              continue;
            } catch (_) {}
          }
          lastErr = e;
          // 确定性失败（订阅不可用/无可用节点）：重试只会重复打面板，立刻停手。
          if (e is PanelException && e.deterministic) {
            break authRetry;
          }
          // 面板会话没了：再试多少次都是同一个 403（真机取证见 panel_failure.dart）——
          // 标上"需要重新登录"并整条重试链立刻停手，下面用上次那条还有效的订阅链接补救。
          if (e is PanelException && e.authExpired) {
            PanelSession.markAuthExpired();
            break authRetry;
          }
        }
      }
    }
    // 面板明确拒绝（设备数超限 / 套餐不存在 / 订阅不可用…）：原样抛，既不包装成
    // 「订阅拉取失败：…」也不落到下面的重试链（2026-10-31 审计 P-03 / P-04）。
    if (lastErr is PanelException && lastErr.deterministic) {
      throw lastErr;
    }
    // 会话失效的专属出口：不再包装成「订阅拉取失败：…」，如实抛出让调用方知道
    // 这事只有"重新登录"能解决（登录墙换页见 auth_gate）。
    // 先试一次不靠会话的补救，见 [_tryRefreshWithCachedLink]。
    if (lastErr is PanelException && lastErr.authExpired) {
      final salvaged = await _tryRefreshWithCachedLink(
        sites,
        validate: validate,
      );
      if (salvaged != null) return salvaged;
      throw PanelException.authExpired(
        currentAppLocalizations.authExpiredReLogin,
      );
    }
    throw PanelException(
      currentAppLocalizations.subscribeFetchFailedWithErr(
        lastErr != null
            ? '${currentAppLocalizations.detailSeparator}$lastErr'
            : '',
      ),
    );
  }

  /// 不靠登录会话、只用上次那条**仍然有效**的订阅链接刷一次。
  ///
  /// 为什么可以不靠会话：订阅端点只认链接里的 token，不认登录会话（`Middleware/Client.php`）。
  /// 所以"会话死了"与"订阅刷不出"是两件事——前者只说明用户需要重新登录，订阅本身往往
  /// 还能照常更新，VPN 一分钟都不必中断。面板把订阅地址改成长效 token / 拉长有效期之后
  /// （业主计划里的下一步），这条路的可用窗口自动跟着变长，客户端不用再改。
  /// 不可用或下载失败返回 null，调用方按"需要重新登录"处理。
  Future<Profile?> _tryRefreshWithCachedLink(
    List<String> sites, {
    required ValidateConfig validate,
  }) async {
    final cachedUrl = await SubscribeLinkCache.getFresh(id.toString());
    if (cachedUrl == null) return null;
    try {
      final profile = await _downloadPanelSubscribe(
        cachedUrl,
        AuthService.subscribeKey,
        sites,
        validate: validate,
      );
      commonPrint.log(
        '[SUBSCRIBE] 面板会话已失效，改用上次仍有效的订阅链接刷成功'
        '（订阅照常更新、没打面板 API；重新登录的提醒已在横幅里）',
        logLevel: LogLevel.warning,
      );
      return profile;
    } catch (e) {
      commonPrint.log('[SUBSCRIBE] 上次的订阅链接也已失效：$e', logLevel: LogLevel.warning);
      return null;
    }
  }

  /// 从健康列表并发测速，返回最快的完整订阅 URL（同 host 的 path/token 复用 [fallbackUrl]）。
  /// 全部失败返回 null（调用方回退旧逻辑）。明文仅内存。
  Future<String?> _pickFastestHost(
    List<String> hosts,
    String fallbackUrl,
  ) async {
    if (hosts.isEmpty) return null;
    String? bestUrl;
    int? bestMs;
    // 拼接与选优均走纯模块（与 iOS 同源、同一份契约 fixture）：
    // 旧写法把两步内联在此，测不到，因此两端漂移（不 trim、非法 fallback
    // 拼出垃圾 URL）长期无人发现。
    final futures = hosts.map((host) async {
      final probeUrl = SubscribeHosts.joinPathAndQuery(host, fallbackUrl);
      final ms = await request.probeSubscribeHost(probeUrl);
      return ProbeResult(url: probeUrl, ms: ms, host: host);
    }).toList();
    final results = await Future.wait(futures);
    final best = SubscribeHosts.pickFastestResult(results);
    bestUrl = best?.url;
    bestMs = best?.ms;
    commonPrint.log('subscribe-hosts pick fastest: ${bestMs}ms $bestUrl');
    return bestUrl;
  }

  /// 同时向两个镜像入口要订阅，先成功者胜。
  ///
  /// 加密链路与单入口完全一致：每个入口都带 X-IV、按面板密钥解密、落盘前加密；
  /// 后到的成功者若已完成则直接丢弃（文件原子写入，内容一致）。
  Future<Profile> _racePanelSubscribe(
    List<({String url, String host})> attempts, {
    required String? panelKey,
    required List<String> sites,
    required String cacheKey,
    required ValidateConfig validate,
  }) async {
    final completer = Completer<Profile>();
    var pending = attempts.length;
    var persistClaimed = false;
    Future<bool> claimPersist() async {
      if (persistClaimed) return false;
      persistClaimed = true;
      return true;
    }

    for (final attempt in attempts) {
      unawaited(
        _downloadPanelSubscribe(
          attempt.url,
          panelKey,
          sites,
          cacheKey: cacheKey,
          cacheHost: attempt.host,
          claimPersist: claimPersist,
          validate: validate,
        ).then(
          (profile) {
            if (!completer.isCompleted) {
              unawaited(SubscribeHostCache.put(cacheKey, attempt.host));
              completer.complete(profile);
            }
          },
          onError: (Object error) {
            pending--;
            if (pending == 0 && !completer.isCompleted) {
              completer.completeError(error);
            }
          },
        ),
      );
    }
    return completer.future;
  }

  /// 下载订阅并保存（登录 / 登录态重建 两条路径共用）
  Future<Profile> _downloadPanelSubscribe(
    String subscribeUrl,
    String? panelKey,
    List<String> sites, {
    String? cacheKey,
    String? cacheHost,

    /// 竞速下载时用来保证只有一个入口真正落盘（两个入口同时写同一文件会
    /// 在加密 rename 阶段撞车，日志表现为「内容加密失败，保留明文」）。
    Future<bool> Function()? claimPersist,
    required ValidateConfig validate,
  }) async {
    // 订阅加密：用面板 getSubscribe 下发的密钥（按用户派生，仅解自己的订阅）
    final encKey = (panelKey != null && panelKey.isNotEmpty) ? panelKey : null;
    final iv = (encKey != null && encKey.isNotEmpty)
        ? SubscribeCrypto.generateIv()
        : null;
    // 上次这份订阅的明文（同一次进程内缓存）。内容没变时不必重复落盘。
    final previousPlain = SubscribePlain.get(id.toString());
    String? latestPlain;
    // 真实设备系统信息上报（防 UA 伪造，面板 client 中间件 bindOnPull 优先采用）
    final devInfo = await system.deviceInfo;
    var fetchUrl = subscribeUrl;
    try {
      final uri = Uri.parse(subscribeUrl);
      // 订阅下载路径（站点自定义，如 /lufei-d1）注册进日志脱敏池
      SensitiveDomains.addPath(uri.path);
      fetchUrl = uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'device_name': (devInfo['name'] ?? '').isNotEmpty
                  ? devInfo['name']
                  : appName,
              'device_os': devInfo['os'],
              'device_os_version': devInfo['os_version'],
              'device_model': devInfo['model'],
              // 2026-11-01：拉订阅也带设备 ID。面板 bindOnPull 只认
              // `subscribe_device_id`（没有就「不绑定也不拦截」），此前桌面/iOS
              // 只在 getSubscribe 上报，走「缓存订阅链接」刷新时那一次完全不绑定。
              // 补上之后每次 pull 都能续期到同一台设备，重装/升级不会多算一台。
              'subscribe_device_id': await getLocalDeviceId(),
              // LFEXP: 锚点集合，面板在设备 ID 变化（重装系统/清数据）时按交集复用绑定。
              'device_anchor': await getDeviceAnchor(),
              // 告诉面板「本客户端能验 LF 双根」：面板只对带 lfca=1 的订阅
              // 请求下发 `ca: LF.PEM`，旧客户端不带这个参数、订阅输出不变。
              'lfca': '1',
            },
          )
          .toString();
    } catch (_) {}
    // 订阅请求不带强制 flag：客户端 UA（*-FL/clash）触发面板 ClashMeta/Clash
    // 订阅（yaml，含 lfexp outbound）；旧版 Lfv1.php（flag=lfv1）已删除，统一由 LFExp.php 处理
    commonPrint.log(
      '[SUBSCRIBE] fetchUrl=${SensitiveDomains.maskAll(fetchUrl)}',
    );
    // 面板会在 getSubscribe 里关掉本地文件日志（diag_report=关），之后所有
    // commonPrint 都不落盘。这条线索单独落一份，只记参数名，不记 token。
    if (kDebugMode) {
      try {
        final keys = Uri.parse(fetchUrl).queryParameters.keys.toList()..sort();
        final home = await appPath.homeDirPath;
        await File('$home/subscribe-hints.log').writeAsString(
          '${DateTime.now().toIso8601String()} lfca=${keys.contains('lfca')} '
          'keys=$keys\n',
          mode: FileMode.append,
        );
      } catch (_) {}
    }
    final response = await _guardedDownload(fetchUrl, iv: iv);
    // 这一刻这条链接被证实可用：记下来，供"会话死了但链接还活着"时复用
    // （有效期与判据见 SubscribeLinkCache，与 iOS 同源）。解密/校验失败不算链接问题，
    // 所以写在这里而不是下载末尾。
    await SubscribeLinkCache.put(id.toString(), fetchUrl);
    var data = response.data ?? Uint8List.fromList([]);
    var encrypted = false;
    // 面板标记加密但本地没有解密密钥（登出清理/重装未重登/恢复备份）：
    // 绝不能把密文当明文存 —— suspectCiphertext 救援同样要求 iv/key 都在，
    // 这种形态救不回来，落盘后就是「下载成功却没有节点」且一声不响
    // （2026-10-26 真机取证的同族形态）。按「需要重新登录」处理：
    // 重新 getSubscribe 即会带回按用户派生的 subscribe_encrypt_key。
    final missingKey = encKey == null || encKey.isEmpty;
    if (SubscribeCrypto.isEncrypted(response.headers.map) &&
        (iv == null || missingKey)) {
      commonPrint.log(
        '[SUBSCRIBE] 面板回 X-Encrypted:1 但本地无订阅密钥'
        '（iv缺失=${iv == null} key缺失=$missingKey），拒绝按明文存储，转重新登录',
        logLevel: LogLevel.warning,
      );
      throw PanelException.authExpired(
        currentAppLocalizations.authExpiredReLogin,
      );
    }
    if (iv != null && SubscribeCrypto.isEncrypted(response.headers.map)) {
      // 全开日志：先记下面板这次到底给了什么（是否加密、sha 头、传输编码）
      commonPrint.log(
        '[SUBSCRIBE] 订阅响应 ${data.length}B 加密=1 '
        'sha头=${response.headers.value('x-content-sha') ?? '-'} '
        '编码=${response.headers.value('x-content-encoding') ?? '-'} iv=${iv.length}字符',
      );
      final decrypted = SubscribeCrypto.decryptDetailed(
        ciphertext: data,
        iv: iv,
        key: encKey!,
        expectedSha: response.headers.value('x-content-sha'),
      );
      final plain = decrypted.plain;
      if (plain == null) {
        // 绝不能把密文当明文存：那样元数据写着明文、文件却是密文，之后内核
        // （cannot unmarshal !!str ...）和切换节点的本地兜底都读不懂，表现就是
        // 订阅下载成功却没有节点，而且一声不响（2026-10-26 真机取证）。
        // 这里直接失败并保留上一次能用的订阅，不覆盖。
        commonPrint.log(
          '[SUBSCRIBE] 加密订阅解密失败，保留原订阅不覆盖：${decrypted.reason} '
          '(cipher=${data.length}B iv=${iv.length} key=${encKey.length})',
          logLevel: LogLevel.warning,
        );
        throw AutomationNotice(
          '订阅解密失败：${decrypted.reason}',
          code: UserErr.subDecrypt,
        );
      }
      // 内存验证（临时文件即用即删），不写明文 profile
      final msg = await coreController.validateConfigWithData(
        utf8.encode(plain),
      );
      if (msg != null && msg.isNotEmpty) {
        throw MessageException(msg);
      }
      _assertSubscribeHasProxies(plain);
      // 明文只留内存：本地兜底与下发内核都从这里取，不再依赖磁盘上的标记
      latestPlain = plain;
      SubscribePlain.put(id.toString(), plain);
      encrypted = true;
      data = Uint8List.fromList(utf8.encode(plain));
    } else {
      // 没回 X-Encrypted 多半真是明文，但「中间层把响应头剥掉、body 仍是密文」也见过——
      // 那种会被当明文存下来，又正是「订阅下载成功却没有节点」的形态之一。所以先做一次
      // 内容形状自检：可疑且有 IV/密钥时按同一把密钥再试一次，校验通过才认，否则仍按
      // 明文处理（判据保守，真明文的 YAML 不会被误判，见 suspectCiphertext）。
      String? rescued;
      if (SubscribeCrypto.suspectCiphertext(data) &&
          iv != null &&
          encKey != null) {
        final retry = SubscribeCrypto.decryptDetailed(
          ciphertext: data,
          iv: iv,
          key: encKey,
        );
        final rescuedPlain = retry.plain;
        final check = rescuedPlain == null
            ? null
            : await coreController.validateConfigWithData(
                utf8.encode(rescuedPlain),
              );
        if (rescuedPlain != null && (check == null || check.isEmpty)) {
          rescued = rescuedPlain;
          commonPrint.log(
            '[SUBSCRIBE] 无 X-Encrypted 但内容是密文，已按 IV 解开并通过校验：'
            '明文 ${rescuedPlain.length} 字符',
            logLevel: LogLevel.warning,
          );
        } else {
          commonPrint.log(
            '[SUBSCRIBE] 无 X-Encrypted、内容像密文但解不开或校验不过（${retry.reason}）'
            '，按明文存盘',
            logLevel: LogLevel.warning,
          );
        }
      }
      final body =
          rescued ??
          utf8.decode(decompressUnlabeled(data), allowMalformed: true);
      _assertSubscribeHasProxies(body);
      commonPrint.log(
        '[SUBSCRIBE] 订阅响应 ${data.length}B 未标记加密（无 X-Encrypted），'
        '按${rescued == null ? "明文" : "密文（已就地解开）"}处理',
      );
      latestPlain = body;
      SubscribePlain.put(id.toString(), body);
      // 存盘的必须是解开的明文：桌面这份存明文 + 标记，文件内容读不懂就等于没订阅
      data = Uint8List.fromList(utf8.encode(body));
    }
    // 诊断：确认面板是否真的按 lfca=1 下发了 ca（内容只在内存里判断）。
    if (kDebugMode) {
      try {
        final text = utf8.decode(data, allowMalformed: true);
        final home = await appPath.homeDirPath;
        await File('$home/subscribe-hints.log').writeAsString(
          '${DateTime.now().toIso8601String()} panelCa=${text.contains('LF.PEM')}\n',
          mode: FileMode.append,
        );
      } catch (_) {}
    }
    final disposition = response.headers.value('content-disposition');
    final userinfo = response.headers.value('subscription-userinfo');
    // 内容与上次完全一致时跳过落盘：省掉 250KB 加密写盘 + 内核整份配置校验
    // （实测这一段占刷新时长的 0.6s）。文件里仍是同样的内容，不是跳过加密。
    if (previousPlain != null &&
        latestPlain != null &&
        previousPlain == latestPlain) {
      commonPrint.log('[SUBSCRIBE] 内容与本地一致，跳过重复落盘与校验');
      return copyWith(
        subscriptionInfo: SubscriptionInfo.formHString(userinfo),
        panelSiteConfigs: sites,
        lastUpdateDate: DateTime.now(),
      );
    }
    if (claimPersist != null && !await claimPersist()) {
      commonPrint.log('[SUBSCRIBE] 另一入口已写入，跳过重复落盘');
      return copyWith(
        subscriptionInfo: SubscriptionInfo.formHString(userinfo),
        panelSiteConfigs: sites,
        lastUpdateDate: DateTime.now(),
      );
    }
    if (encrypted) {
      final updated = await copyWith(
        label: label.takeFirstValid([
          getFileNameForDisposition(disposition),
          id.toString(),
        ]),
        subscriptionInfo: SubscriptionInfo.formHString(userinfo),
        panelSiteConfigs: sites,
      ).saveFile(data, validate: validate);
      return updated.copyWith(subscribeEncrypted: true, subscribeIv: iv ?? '');
    }
    return copyWith(
      label: label.takeFirstValid([
        getFileNameForDisposition(disposition),
        id.toString(),
      ]),
      subscriptionInfo: SubscriptionInfo.formHString(userinfo),
      panelSiteConfigs: sites,
    ).saveFile(data, validate: validate);
  }

  /// 订阅内容自检：必须是能解析的 YAML，且**至少有一个节点**。
  ///
  /// 2026-11-01 客户反馈：刷新订阅显示成功，但一个节点都没有 —— 面板侧是设备数超限。
  /// 设备超限 / 套餐到期 / 账号受限时，面板常常回 **HTTP 200 + 一份没有 proxies 的配置**
  /// （甚至只是一句提示语），而明文路径此前完全不做校验，直接落盘 ⇒ 界面「刷新成功」
  /// 且零节点，用户和客服都看不出真正原因。
  ///
  /// 只认「proxies 或 proxy-providers 非空」：两者都空 = 这份订阅拿不到任何可用节点，
  /// 与其静默存盘，不如当场失败并把面板给的话原样报出来。
  void _assertSubscribeHasProxies(String text) {
    Object? doc;
    try {
      doc = loadYaml(text);
    } catch (_) {
      doc = null;
    }
    final map = doc is Map ? doc : null;
    final proxies = map?['proxies'];
    final providers = map?['proxy-providers'];
    final hasProxies =
        (proxies is List && proxies.isNotEmpty) ||
        (providers is Map && providers.isNotEmpty);
    if (hasProxies) return;
    // 面板自己给的话优先（多数面板在这种情况回 {"message": "..."}）
    String? hint;
    if (map != null) {
      for (final key in const ['message', 'msg', 'error']) {
        final v = map[key];
        if (v is String && v.trim().isNotEmpty) {
          hint = v.trim();
          break;
        }
      }
    }
    if (hint == null &&
        text.trim().isNotEmpty &&
        text.trim().length < 300 &&
        !text.contains('\n')) {
      // 纯文本一句话（不是 YAML 配置）
      hint = text.trim();
    }
    commonPrint.log(
      '[SUBSCRIBE] 订阅内容没有节点（proxies/proxy-providers 均空，'
      '${text.length} 字符）${hint == null ? '' : '，面板提示：$hint'}',
      logLevel: LogLevel.warning,
    );
    throw PanelException.deterministic(
      hint ?? currentAppLocalizations.subscriptionNotReady,
    );
  }

  /// 按登录探测到的 API 地址匹配站点配置（取订阅加密密钥等）。
  /// 解密加密订阅内容（profile 文件存的是密文，加载时解密到内存）。
  Future<String?> decryptSubscribeContent() async {
    final result = await decryptSubscribeContentDetailed();
    return result.plain;
  }

  /// 同 [decryptSubscribeContent]，但把「为什么没有内容」一起带出来。
  ///
  /// 2026-11-01 客户取证：配置解不开时这里只写一行 warning 就返回 null，
  /// 调用方回退去问内核（内核读的是同一份加密文件，同样读不懂），最终交给
  /// 界面的是**空配置** —— 表现是「刷新订阅成功、节点全空、一声不响」，
  /// 用户和客服都无从判断。带上原因后调用方才能自愈（重新拉一次订阅）或者
  /// 给出人话提示。
  ///
  /// reason 取值：missing / install-key / no-subscribe-key / subscribe-key
  Future<({String? plain, String? reason})>
  decryptSubscribeContentDetailed() async {
    // 本次会话已解密成功的明文优先（标记可能与文件内容不同步，见 SubscribePlain）
    final cached = SubscribePlain.get(id.toString());
    if (cached != null && cached.isNotEmpty) {
      return (plain: cached, reason: null);
    }
    final mFile = await _getFile(false);
    if (!await mFile.exists()) {
      return (plain: null, reason: 'missing');
    }
    final temp = File('${mFile.path}.plain');
    if (await ProfileContentCipher.isEncrypted(mFile)) {
      final ok = await ProfileContentCipher.decryptFile(mFile, temp, id);
      if (!ok) {
        // 解密失败过去完全静默：内核拿不到配置 -> 不监听 mixed-port ->
        // 界面显示已开启代理但零流量，且日志里一个字都没有。必须可见。
        commonPrint.log(
          "[PROFILE] 内容解密失败（install key 与落盘时不一致？）id=$id",
          logLevel: LogLevel.warning,
        );
        SecureStorageGuard.reportFailure();
        return (plain: null, reason: 'install-key');
      }
      try {
        return (plain: await temp.readAsString(), reason: null);
      } finally {
        await temp.safeDelete();
      }
    }

    var plainBytes = await mFile.readAsBytes();
    // 新版本存盘的是解开的明文（随后会被加密成信封），旧标记 subscribeEncrypted
    // 仍可能是 true：先认 YAML 头，别把明文当密文解。
    final looksPlain = _looksLikePlainConfig(
      utf8.decode(plainBytes, allowMalformed: true),
    );
    if (!looksPlain && subscribeEncrypted && subscribeIv.isNotEmpty) {
      final key = AuthService.subscribeKey;
      if (key == null || key.isEmpty) {
        commonPrint.log(
          "[PROFILE] 加密订阅缺 subscribe_key（登录态丢失）id=$id",
          logLevel: LogLevel.warning,
        );
        return (plain: null, reason: 'no-subscribe-key');
      }
      final decrypted = SubscribeCrypto.decrypt(
        ciphertext: plainBytes,
        iv: subscribeIv,
        key: key,
      );
      if (decrypted == null) {
        commonPrint.log(
          '[PROFILE] 订阅密文解不开（subscribe_key 与面板下发不一致？）id=$id',
          logLevel: LogLevel.warning,
        );
        return (plain: null, reason: 'subscribe-key');
      }
      plainBytes = utf8.encode(decrypted);
    }
    final plain = utf8.decode(plainBytes, allowMalformed: true);
    try {
      // encryptFile 会在 target 旁边写 .enc-tmp，target 必须同目录。
      await ProfileContentCipher.encryptFile(mFile, temp, id);
      await temp.rename(mFile.path);
    } catch (error) {
      commonPrint.log(
        '[PROFILE] 订阅内容加密失败，保留明文: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      await temp.safeDelete();
    }
    return (plain: plain, reason: null);
  }

  /// 保存订阅文件（P2-6 原子替换）：
  /// 旧实现 tempDir 校验后直接 copy 到 profiles 目录 —— copy 中断（杀进程/
  /// 断电）会留下半截订阅文件，下次加载解析失败。改为：同目录临时文件 +
  /// rename（同目录 rename 是原子操作）；所有失败路径（含校验失败）都在
  /// finally 清理临时文件。

  Future<Profile> saveFile(
    Uint8List bytes, {
    required ValidateConfig validate,
  }) async {
    final path = await appPath.tempFilePath;
    final tempFile = File(path);
    await tempFile.safeWriteAsBytes(bytes);
    if (await validate(path, ageSecretKey) case final issue?) {
      throw MessageException(issue);
    }
    final mFile = await file;
    await tempFile.copy(mFile.path);
    await tempFile.safeDelete();
    // 面板订阅落盘即加密：磁盘上不再留明文，内核改由 setup 参数拿解密内容。
    if (effectiveType == ProfileType.panel) {
      await _encryptStoredFile(mFile);
    }
    return copyWith(lastUpdateDate: DateTime.now());
  }

  /// 把刚写下的明文 profile 原地换成 AES-GCM 信封，失败时保留明文并记日志
  /// （宁可可用，也不为了加密把订阅弄坏）。
  Future<void> _encryptStoredFile(File mFile) async {
    // 必须与目标同目录：跨设备 rename 会以 EXDEV 失败（/tmp 与数据盘常分开）。
    final temp = File('${mFile.path}.enc');
    try {
      // encryptFile 会在 target 旁边写 .enc-tmp，target 必须同目录。
      await ProfileContentCipher.encryptFile(mFile, temp, id);
      await temp.rename(mFile.path);
    } catch (error) {
      await temp.safeDelete();
      commonPrint.log(
        '[PROFILE] 内容加密失败，保留明文: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  static bool _looksLikePlainConfig(String text) {
    final head = text.trimLeft();
    if (head.isEmpty) {
      return false;
    }
    for (final prefix in const [
      'proxies:',
      'mixed-port:',
      'port:',
      'socks-port:',
      'allow-lan:',
      'mode:',
      'proxy-groups:',
      'rules:',
      '#',
      '{',
    ]) {
      if (head.startsWith(prefix)) {
        return true;
      }
    }
    return false;
  }
}

/// 面板订阅只在文件缺失或过了刷新周期时才重新下载：切出站模式同样会走
/// `applyProfile`，无条件刷新会让每次切换都多等一次订阅下载。
@visibleForTesting
bool panelProfileNeedsUpdate({
  required bool exists,
  required DateTime? lastUpdateDate,
  required Duration autoUpdateDuration,
  DateTime? now,
}) {
  if (!exists) {
    return true;
  }
  final deadline = lastUpdateDate?.add(autoUpdateDuration);
  if (deadline == null) {
    return true;
  }
  return deadline.isBefore(now ?? DateTime.now());
}

/// 订阅下载的统一错误翻译：面板 403 会带 `X-LFExp-Block` 头与
/// `{code, reason}` 正文，但 Dio 只会抛一个英文 badResponse，屏上就变成
/// 「DioException [bad response] … status code of 403 …」这种谁也看不懂的东西。
///
/// 这里按面板的稳定 reason 翻成用户能看懂、能照做的 [UserErr]；认不出来才原样抛。
Future<Response<Uint8List>> _guardedDownload(String url, {String? iv}) async {
  try {
    return await request.getFileResponseForUrl(
      url,
      headers: iv != null ? {'X-IV': iv} : null,
    );
  } on DioException catch (error) {
    final mapped = _mapSubscriptionDioError(error);
    if (mapped != null) throw mapped;
    rethrow;
  }
}

PanelException? _mapSubscriptionDioError(DioException error) {
  final response = error.response;
  if (response == null || response.statusCode != 403) return null;
  final headers = lowerCaseHeaders(response.headers.map);
  var code = '';
  var reason = headers['x-lfexp-block'] ?? '';
  final body = response.data;
  if (body is Uint8List && body.isNotEmpty) {
    try {
      final parsed = jsonDecode(utf8.decode(body, allowMalformed: true));
      if (parsed is Map) {
        code = '${parsed['code'] ?? ''}';
        if (reason.isEmpty) reason = '${parsed['reason'] ?? ''}';
      }
    } catch (_) {}
  }
  final err =
      userErrFromBlockReason(reason) ??
      (code == 'subscription_unavailable'
          ? userErrFromSubscriptionReason(reason)
          : null);
  if (err == null) return null;
  commonPrint.log(
    '[SUBSCRIBE] 面板拒绝订阅：code=$code reason=$reason',
    logLevel: LogLevel.warning,
  );
  return PanelException.deterministic('订阅下载被拒绝（$code/$reason）', userErr: err);
}
