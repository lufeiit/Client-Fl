import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 订阅自动刷新的失败退避（跨启动持久化，2026-11-12）。
///
/// 背景：既有设计是「登录/打开拉一次，之后每 24 小时一次」，但 `lastUpdateDate`
/// 只在成功时写入；失败后它保持旧值，于是任何一次触发（启动、切页、回前台、
/// 远程配置就绪）都会立刻再打一轮，且每轮内部还有 5 次重试 × 多个候选地址。
/// 面板日志里 1.1～3.4 秒一次的连续请求就是这么来的。
///
/// 这里只做一件事：**失败后记住下一次允许再试的时间**，成功即清除。
/// 手动刷新（force）不经过这里；终止性拒绝（账号过期/流量用完/设备超限）
/// 用更长冷却，避免用户每次开软件都白打一轮。
class SubscribeBackoff {
  SubscribeBackoff._();

  static const _prefix = 'subscribe_backoff_v1_';

  /// 普通失败（网络/超时/解密）首次冷却。
  static const baseDelay = Duration(minutes: 2);

  /// 普通失败指数退避上限。
  static const maxDelay = Duration(minutes: 30);

  /// 终止性拒绝（`PanelException.deterministic`：订阅不可用、设备超限…）。
  ///
  /// 取 6 小时而不是 24 小时：用户续费/解绑后不必等到第二天，手动刷新也能立即越过。
  static const terminalDelay = Duration(hours: 6);

  static String _key(String profileId) => '$_prefix$profileId';

  /// 第 [attempt] 次连续失败应冷却多久（attempt 从 1 开始）。
  static Duration delayFor(int attempt, {required bool terminal}) {
    if (terminal) return terminalDelay;
    final n = attempt < 1 ? 1 : attempt;
    // 2, 4, 8, 16, 30(封顶) 分钟
    var seconds = baseDelay.inSeconds;
    for (var i = 1; i < n && seconds < maxDelay.inSeconds; i++) {
      seconds *= 2;
    }
    return Duration(
      seconds: seconds.clamp(baseDelay.inSeconds, maxDelay.inSeconds).toInt(),
    );
  }

  /// 距离允许下一次自动刷新还有多久；null = 现在就可以试。
  static Future<Duration?> remaining(String profileId, {DateTime? now}) async {
    final state = await _read(profileId);
    if (state == null) return null;
    final allowAt = state.at.add(
      delayFor(state.attempt, terminal: state.terminal),
    );
    final left = allowAt.difference(now ?? DateTime.now());
    return left > Duration.zero ? left : null;
  }

  /// 现在是否允许自动刷新（手动刷新不要调用）。
  static Future<bool> allow(String profileId, {DateTime? now}) async =>
      await remaining(profileId, now: now) == null;

  /// 记录一次失败；同一 profile 连续失败会累加 attempt 做指数退避。
  static Future<void> recordFailure(
    String profileId, {
    required bool terminal,
    DateTime? now,
  }) async {
    final previous = await _read(profileId);
    final attempt = (previous?.attempt ?? 0) + 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(profileId),
      jsonEncode({
        'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
        'attempt': attempt,
        'terminal': terminal,
      }),
    );
  }

  /// 成功一次即清除退避（下次按正常 24 小时节奏）。
  static Future<void> clear(String profileId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(profileId));
  }

  static Future<_BackoffState?> _read(String profileId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(profileId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final at = decoded['at'];
      if (at is! num) return null;
      return _BackoffState(
        at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
        attempt: (decoded['attempt'] as num?)?.toInt() ?? 1,
        terminal: decoded['terminal'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

class _BackoffState {
  const _BackoffState({
    required this.at,
    required this.attempt,
    required this.terminal,
  });

  final DateTime at;
  final int attempt;
  final bool terminal;
}
