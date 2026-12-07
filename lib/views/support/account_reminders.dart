import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 账号强提醒：到期、流量、设备超限。
///
/// - 已过期 / 流量耗尽 / 设备超限：每次进程只弹一次，直到处理完；
/// - 剩余天数 ≤7 天 / 剩余流量 ≤10%：每天提醒一次（按账号记日期）。
class AccountReminders {
  AccountReminders._();

  static const _expiryThresholdDays = 7;
  static const _trafficThreshold = 0.1;

  static bool _hardShown = false;
  static bool _checking = false;

  /// 登录后/启动恢复登录态后调用，失败静默。
  static Future<void> check(BuildContext context) async {
    if (_checking || _hardShown || !AuthService.isLoggedIn) {
      return;
    }
    _checking = true;
    try {
      final info = await SiteApi.userInfo();
      if (info == null || !context.mounted) {
        return;
      }
      final now = DateTime.now();
      final expiredAt = (info['expired_at'] as num?)?.toInt() ?? 0;
      final total = (info['transfer_enable'] as num?)?.toInt() ?? 0;
      final used =
          ((info['u'] as num?)?.toInt() ?? 0) +
          ((info['d'] as num?)?.toInt() ?? 0);

      final expired =
          expiredAt > 0 &&
          DateTime.fromMillisecondsSinceEpoch(expiredAt * 1000).isBefore(now);
      final daysLeft = expiredAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(
              expiredAt * 1000,
            ).difference(now).inDays
          : null;
      final trafficOut = total > 0 && used >= total;

      final devices = await SiteApi.deviceBindings();
      final limit = (devices?['device_limit'] as num?)?.toInt() ?? 0;
      final bound = (devices?['devices'] as List?)?.length ?? 0;
      final deviceOver = limit > 0 && bound >= limit;

      if (expired) {
        _hardShown = true;
        await _show(
          context,
          title: '订阅已到期',
          message: '您的订阅已经到期，节点将无法使用。请续费或购买新订阅后继续使用。',
          confirm: '去续费',
          page: PageLabel.shop,
        );
        return;
      }
      if (trafficOut) {
        _hardShown = true;
        await _show(
          context,
          title: '流量已用尽',
          message: '当月流量已全部用完，节点将无法连接。可购买流量重置包或升级订阅。',
          confirm: '去购买',
          page: PageLabel.shop,
        );
        return;
      }
      if (deviceOver) {
        _hardShown = true;
        await _show(
          context,
          title: '设备数量已达上限',
          message: '已绑定 $bound/$limit 台设备，超出后新设备无法登录。请在设备管理中解绑不用的设备。',
          confirm: '去设备管理',
          page: PageLabel.user,
        );
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final key = 'reminder.${AuthService.email ?? '-'}';
      final today = '${now.year}-${now.month}-${now.day}';

      if (daysLeft != null && daysLeft <= _expiryThresholdDays) {
        if (prefs.getString('$key.expiry') != today) {
          await prefs.setString('$key.expiry', today);
          if (!context.mounted) return;
          await _show(
            context,
            title: '订阅即将到期',
            message: '您的订阅还剩 $daysLeft 天，到期后节点将无法使用，建议提前续费。',
            confirm: '去续费',
            page: PageLabel.shop,
            soft: true,
          );
          return;
        }
      }
      if (total > 0 && used >= total * (1 - _trafficThreshold)) {
        if (prefs.getString('$key.traffic') != today) {
          await prefs.setString('$key.traffic', today);
          if (!context.mounted) return;
          await _show(
            context,
            title: '流量即将用尽',
            message:
                '本月流量已使用 ${(used / total * 100).toStringAsFixed(0)}%，'
                '用尽后节点将无法连接，可提前购买流量重置包。',
            confirm: '去购买',
            page: PageLabel.shop,
            soft: true,
          );
        }
      }
    } catch (_) {
      // 提醒失败不影响主流程
    } finally {
      _checking = false;
    }
  }

  static Future<void> _show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirm,
    required PageLabel page,
    bool soft = false,
  }) async {
    final result = await dialogs.showMessage(
      title: title,
      message: TextSpan(text: message),
      confirmText: confirm,
      cancelText: '稍后',
    );
    if (result == true && context.mounted) {
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(currentPageLabelProvider.notifier).toPage(page);
    }
  }
}
