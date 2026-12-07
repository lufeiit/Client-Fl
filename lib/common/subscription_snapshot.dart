import 'dart:convert';

import 'package:fl_clash/common/subscription_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 订阅状态的本地快照（2026-11-19）。
///
/// 为什么要它：强提醒原先每次都要打面板 `getSubscribe` + `deviceBindings`
/// （外加必要时的 `orders`），启动、连上、掉线都会触发，一天下来会撞上面板的
/// 单 IP 拉取风控。这里把最近一次成功拿到的订阅与设备状态落一份本地副本：
///
/// - **能本地确定的直接判**：已过期 / 流量耗尽 / 设备超限 —— 不请求面板；
/// - **本地正常且快照新鲜**（6 小时内）—— 也不请求面板；
/// - 只有本地看不出来（快照过期、或状态正常但需要确认是否有变化）才请求一次。
///
/// 存的是面板原始响应（订阅 map 与设备 map），判定逻辑继续复用
/// [SubscriptionStatus] / [DeviceBindStatus]，不另写一套口径。
class SubscriptionSnapshot {
  SubscriptionSnapshot._({
    required this.subscribe,
    required this.devices,
    required this.savedAt,
  });

  final Map<String, dynamic> subscribe;
  final Map<String, dynamic> devices;
  final DateTime savedAt;

  static const _key = 'lfexp_sub_snapshot_v1';

  /// 快照有效期：超过它就不再凭本地数据判定「一切正常」。
  static const Duration maxAge = Duration(hours: 6);

  bool get isFresh => DateTime.now().difference(savedAt) < maxAge;

  SubscriptionStatus get status => SubscriptionStatus.from(subscribe);

  DeviceBindStatus get dev => DeviceBindStatus.parse(devices);

  static Future<SubscriptionSnapshot?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final subscribe = decoded['subscribe'];
      final devices = decoded['devices'];
      final savedAt = decoded['savedAt'];
      if (subscribe is! Map || savedAt is! num) return null;
      return SubscriptionSnapshot._(
        subscribe: Map<String, dynamic>.from(subscribe),
        devices: devices is Map
            ? Map<String, dynamic>.from(devices)
            : const <String, dynamic>{},
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt.toInt()),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required Map<String, dynamic> subscribe,
    required Map<String, dynamic> devices,
  }) async {
    if (subscribe.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'subscribe': subscribe,
          'devices': devices,
          'savedAt': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // 存不下就退回「每次问面板」，不影响提醒本身。
    }
  }
}
