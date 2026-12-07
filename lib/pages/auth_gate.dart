import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/remote_config.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/auth/auth_view.dart';
import 'package:fl_clash/views/support/account_reminders.dart';
import 'package:flutter/material.dart';

/// 登录墙：启动恢复登录态，未登录显示 [AuthView]，登录后进入主界面。
///
/// 远程站点配置在后台拉取（失败沿用内置 OSS 地址），不阻塞登录页展示。
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AuthService.loggedIn.addListener(_onAuthChanged);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await AuthService.load();
    // 登录页需要站点 API 地址（面板 OSS 下发），未登录也要先拉一次。
    await _refreshRemoteConfig();
    if (mounted) setState(() => _loaded = true);
    _scheduleReminders();
  }

  /// 登录态就绪后检查到期/流量/设备强提醒（延到首帧之后，才有 Navigator）。
  void _scheduleReminders() {
    if (!AuthService.isLoggedIn) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(AccountReminders.check(context));
      }
    });
  }

  void _onAuthChanged() {
    if (!mounted) return;
    setState(() {});
    if (AuthService.isLoggedIn) {
      unawaited(_refreshRemoteConfig());
      _scheduleReminders();
    }
  }

  Future<void> _refreshRemoteConfig() async {
    try {
      final remote = await fetchRemoteSiteConfig(
        currentSite.remoteConfigUrls,
        base: currentSite,
      );
      setRemoteSites([remote]);
    } catch (e) {
      commonPrint.log('[SITE] 远程配置拉取失败（沿用内置地址）：$e', logLevel: LogLevel.warning);
    }
  }

  @override
  void dispose() {
    AuthService.loggedIn.removeListener(_onAuthChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const ColoredBox(
        color: Color(0xFF0A0A0A),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!AuthService.isLoggedIn) {
      return const AuthView();
    }
    return widget.child;
  }
}
