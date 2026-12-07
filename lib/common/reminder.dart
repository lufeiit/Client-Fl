import 'dart:async';
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/auth_service.dart';
import 'package:fl_clash/common/site_api.dart';
import 'package:fl_clash/common/subscription_snapshot.dart';
import 'package:fl_clash/common/subscription_status.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 提醒动作结果（供调用方导航）
enum ReminderAction { none, goShop, goDevice }

/// 全平台 到期/流量/设备 强提醒（登录后/启动时调用，不区分平台）
///
/// 规则（用户确认 2026-08-29；到期两档 2026-10-30 方案 C）：
/// - 可用状态（有流量+有日期+设备未超限）：
///   - 强档快到期（剩余 ≤7 天）/ 低流量 → 弹窗，每天每种提醒一次
///   - 弱档快到期（剩余 ≤ 周期比例阈值，见 subscription_status.dart）
///     → 轻提示（Notifier），每天一次；周期推断不出来弱档自动关闭
/// - 不可用状态（已过期 / 流量耗尽 / 设备超限）：
///   每次启动强提醒（App 生命周期内一次），动作=去商店购买订阅 / 去设备管理
class ReminderManager {
  /// 本次 App 生命周期内是否已弹过强提醒（强提醒：每次启动一次）
  static bool _strongShownThisSession = false;

  /// 防止并发重复检查
  static bool _checking = false;

  static const _prefsPrefix = 'last_reminder_';

  /// 「不可用」判定 = 强提醒的触发条件：已过期 / 流量耗尽 / 设备超限 / 达到上限。
  /// 抽成纯函数便于测试钉住（与 iOS 仓库 reminder.dart 同名函数一致，
  /// 桌面无 App Store 合规分支，勿把合规开关加进判据）。
  /// 判据钉在 test/common/reminder_policy_test.dart，改动先看那个测试。
  static bool unusableForStrongReminder({
    required SubscriptionStatus status,
    required DeviceBindStatus dev,
  }) =>
      status.expired ||
      status.trafficDepleted ||
      dev.overQuota ||
      dev.reachedLimit;

  /// 同一进程内的最小检查间隔。
  ///
  /// 2026-11-19：从 10 分钟改成 **6 小时**。连上/掉线都会触发检查，10 分钟一次
  /// 等于一天最多 144 次 getSubscribe（外加 orders / deviceBindings），足以撞上
  /// 面板的单 IP 拉取风控。6 小时后一天最多 4 次，用户主动进用户页仍可 force。
  static const _minInterval = Duration(hours: 6);
  static DateTime? _lastCheckedAt;

  static Future<ReminderAction> checkAndShow({bool force = false}) async {
    if (_checking || !AuthService.isLoggedIn) return ReminderAction.none;
    final now = DateTime.now();
    if (!force &&
        _lastCheckedAt != null &&
        now.difference(_lastCheckedAt!) < _minInterval) {
      return ReminderAction.none;
    }
    _lastCheckedAt = now;
    _checking = true;
    try {
      // 0. 本地快照先判：能确定的直接弹，不请求面板；本地正常且新鲜也直接结束。
      //    force（用户主动刷新）跳过这一步，保证看到的是面板最新状态。
      if (!force) {
        final snap = await SubscriptionSnapshot.load();
        if (snap != null) {
          final localStatus = snap.status;
          final localDev = snap.dev;
          if (unusableForStrongReminder(status: localStatus, dev: localDev)) {
            return await _showStrong(localStatus, localDev);
          }
          if (snap.isFresh) return ReminderAction.none;
        }
      }
      // 1. 订阅状态
      // 设备超限时后端会拒绝订阅接口（403 device_binding_limit），此处不能早退，
      // 否则设备超限提醒永远不会出现。
      Map<String, dynamic> sub = const <String, dynamic>{};
      try {
        sub = await SiteApi.getSubscribe();
      } catch (_) {}
      var status = SubscriptionStatus.from(sub);

      // 弱档需要套餐周期；getSubscribe 不下发周期字段时懒取一次订单推断
      // （弱档开启的条件很窄——仅「周期未知且剩余超过强档阈值」的活跃订阅，
      // 月卡临近到期等常见路径不会多打一次接口）。
      if (status.hasPlan && !status.permanent && status.periodDays == 0) {
        try {
          status = SubscriptionStatus.from(sub, orders: await SiteApi.orders());
        } catch (_) {}
      }

      // 2. 设备绑定状态
      Map<String, dynamic> devRaw = const <String, dynamic>{};
      DeviceBindStatus dev;
      try {
        devRaw = await SiteApi.deviceBindings() ?? const <String, dynamic>{};
        dev = DeviceBindStatus.parse(devRaw);
      } catch (_) {
        dev = const DeviceBindStatus(
          count: 0,
          limit: 0,
          remainingUnbind: 0,
          reachedLimit: false,
        );
      }

      // 状态拿到了：落一份本地快照，下次能本地判的直接本地判。
      await SubscriptionSnapshot.save(subscribe: sub, devices: devRaw);

      // ===== 不可用状态：强提醒（每次启动一次）=====
      if (unusableForStrongReminder(status: status, dev: dev)) {
        return _showStrong(status, dev);
      }

      // ===== 可用状态：每天每种提醒一次 =====
      final day = _dayKey(DateTime.now());

      // 弱档快到期（按套餐周期比例，见 subscription_status.dart）：轻提示不打断，
      // 与强档各自记当天是否提醒过（key=expiringEarly，互不影响）。
      if (status.expiringEarly && await _notShownToday('expiringEarly', day)) {
        final periodKey = sub['period'] is String
            ? sub['period'] as String
            : _periodKeyForDays(status.periodDays);
        final periodText = switch (periodKey) {
          'month_price' => currentAppLocalizations.monthPay,
          'quarter_price' => currentAppLocalizations.quarterPay,
          'half_year_price' => currentAppLocalizations.halfYearPay,
          'year_price' => currentAppLocalizations.yearPay,
          'two_year_price' => currentAppLocalizations.twoYearPay,
          'three_year_price' => currentAppLocalizations.threeYearPay,
          _ => currentAppLocalizations.planSub,
        };
        await _showEarly(
          type: 'expiringEarly',
          day: day,
          body: currentAppLocalizations.reminderExpiringEarlyBody(
            periodText,
            status.remainingDays.toString(),
          ),
        );
      }
      if (status.expiring && await _notShownToday('expiring', day)) {
        await _showDaily(
          type: 'expiring',
          day: day,
          title: currentAppLocalizations.reminderExpiringTitle,
          body: currentAppLocalizations.reminderExpiringBody(
            status.remainingDays,
          ),
        );
      }
      if (status.lowTraffic && await _notShownToday('lowTraffic', day)) {
        await _showDaily(
          type: 'lowTraffic',
          day: day,
          title: currentAppLocalizations.reminderLowTrafficTitle,
          body: currentAppLocalizations.reminderLowTrafficBody(
            status.remainingPct.toStringAsFixed(1),
          ),
        );
      }
      return ReminderAction.none;
    } finally {
      _checking = false;
    }
  }

  /// 每日提醒：弹窗+标记（弹过才标记）
  /// 不可用状态的强提醒（过期 / 流量耗尽 / 设备超限）。
  ///
  /// 抽成方法是因为它有两个调用点：本地快照判定与面板刷新后判定。
  static Future<ReminderAction> _showStrong(
    SubscriptionStatus status,
    DeviceBindStatus dev,
  ) async {
    if (_strongShownThisSession) return ReminderAction.none;
    _strongShownThisSession = true;

    final l10n = currentAppLocalizations;
    final goShop = status.expired || status.trafficDepleted;
    String title;
    String body;
    if (status.expired) {
      title = l10n.reminderExpiredTitle;
      body = l10n.reminderExpiredBody;
    } else if (status.trafficDepleted) {
      title = l10n.reminderTrafficDepletedTitle;
      body = l10n.reminderTrafficDepletedBody;
    } else if (dev.overQuota) {
      title = l10n.reminderDeviceOverQuotaTitle;
      body = l10n.reminderDeviceOverQuotaBody(dev.count, dev.limit);
    } else {
      title = l10n.reminderDeviceLimitTitle;
      body = l10n.reminderDeviceLimitBody(dev.count, dev.limit);
    }
    final confirmed = await globalState.showMessage(
      title: title,
      message: TextSpan(text: body),
      confirmText: goShop ? l10n.reminderGoShop : l10n.reminderGoDeviceManage,
      cancelText: l10n.reminderLater,
      dismissible: false,
    );
    if (confirmed == true && !goShop) {
      // 去设备管理前强制刷新一次快照：用户可能刚在别的设备上解绑过，
      // 本地快照还停留在「超限」，不刷新会反复弹同一条提醒。
      unawaited(refreshSnapshot());
    }
    return confirmed == true
        ? (goShop ? ReminderAction.goShop : ReminderAction.goDevice)
        : ReminderAction.none;
  }

  /// 强制拉一次订阅与设备状态并写入本地快照（不打乱当前提醒的节流状态）。
  static Future<void> refreshSnapshot() async {
    if (!AuthService.isLoggedIn) return;
    try {
      final sub = await SiteApi.getSubscribe();
      final devices =
          await SiteApi.deviceBindings() ?? const <String, dynamic>{};
      await SubscriptionSnapshot.save(subscribe: sub, devices: devices);
    } catch (_) {}
  }

  static Future<void> _showDaily({
    required String type,
    required String day,
    required String title,
    required String body,
  }) async {
    await globalState.showMessage(
      title: title,
      message: TextSpan(text: body),
      confirmText: currentAppLocalizations.confirm,
      cancelText: currentAppLocalizations.cancel,
    );
    await _markShownToday(type, day);
  }

  /// 弱档快到期：轻提示（Notifier，不打断操作）+ 标记
  static Future<void> _showEarly({
    required String type,
    required String day,
    required String body,
  }) async {
    globalState.showNotifier(body);
    await _markShownToday(type, day);
  }

  /// 推断出的周期天数 → 周期文案键（订单/订阅里 period 就是价格键名；
  /// 订单推断只剩天数时用最近似天数反查，对不上用「订阅套餐」兜底）
  static String _periodKeyForDays(int periodDays) {
    for (final entry in subscribePeriodDays.entries) {
      if (entry.value == periodDays) return entry.key;
    }
    return '';
  }

  static Future<bool> _notShownToday(String type, String day) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString('$_prefsPrefix$type');
    return last != day;
  }

  static Future<void> _markShownToday(String type, String day) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefsPrefix$type', day);
  }

  static String _dayKey(DateTime now) => '${now.year}-${now.month}-${now.day}';
}
