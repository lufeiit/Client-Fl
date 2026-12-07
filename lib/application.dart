import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/diag_bundle.dart';
import 'package:fl_clash/common/legacy_data.dart';
import 'package:fl_clash/common/log_mask_mode.dart';
import 'package:fl_clash/common/reminder.dart';
import 'package:fl_clash/common/secure_storage_guard.dart';
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/common/window.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:fl_clash/core/diag_report_flag.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/pages/auth_gate.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/pages.dart';
import 'ui/sidebar_overlay.dart';

Widget buildManagerStack({
  required bool isDesktop,
  required Future<void> Function(List<ConnectivityResult> results)
  onConnectivityChanged,
  Stream<ProcessSignal>? terminateSignals,
  required Widget child,
}) {
  final platformApp = isDesktop
      ? WindowHeaderContainer(child: child)
      : VpnManager(child: child);
  final state = AppStateManager(
    child: CoreManager(
      child: ConnectivityManager(
        onConnectivityChanged: onConnectivityChanged,
        child: platformApp,
      ),
    ),
  );
  final platformState = isDesktop
      ? WindowManager(
          terminateSignals: terminateSignals,
          child: TrayManager(
            child: HotKeyManager(child: ProxyManager(child: state)),
          ),
        )
      : AndroidManager(child: TileManager(child: state));
  return AppEnvManager(
    child: LocaleManager(child: ThemeManager(child: platformState)),
  );
}

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

class ApplicationState extends ConsumerState<Application> {
  Timer? _autoUpdateProfilesTaskTimer;
  Timer? _autoUpdateResourcesTaskTimer;
  bool _preHasVpn = false;
  // Windows can only watch SIGINT and SIGHUP.
  final _terminateSignals = system.isDesktop && !system.isWindows
      ? ProcessSignal.sigterm.watch()
      : null;

  @override
  void initState() {
    super.initState();
    SystemNavigator.setFrameworkHandlesBack(true);
    // 订阅是异步从数据库读出来的，首帧时还是空列表；等它真有数据了再修
    // 旧版本留下的面板订阅元数据（panelEmail / 品牌名 label）。
    // fireImmediately：订阅可能在监听器挂上之前就已从数据库加载完。
    ref.listenManual(profilesProvider, (previous, next) {
      if (next.isNotEmpty) {
        ref.read(profilesActionProvider.notifier).repairPanelProfiles();
      }
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        await bootstrap.attach();
      } else {
        exit(0);
      }
      // 密钥对不上时先提示，再继续；桌面端没有 connectivity 回调，这里主动
      // 取一次内网 IP，否则卡片一直停在「检测中」。
      unawaited(SecureStorageGuard.check());
      // 2026-11-19：面板给账号下发的「日志明文」与「整包上报」两个开关要在启动时
      // 先按本地副本恢复，否则重启后一律按默认（掩码/不上报）跑，直到下次拉订阅
      // 才被面板纠正 —— 用户在面板上开了明文却看不到效果，就是缺这一步。
      unawaited(restoreLogMaskMode());
      // 上报口径与本地口径分开（2026-11-20）：面板的 log_plaintext 只管诊断包，
      // 不能把本地界面一起变成明文；这里把上次下发的上报口径也恢复回来。
      unawaited(restoreReportPlaintext());
      unawaited(DiagReport.restoreUserFlag());
      // 整包日志上报的口子：以前从没注册过，DiagReport.uploadable 恒为 false，
      // 面板开了「设备日志」也永远不会真的上报（2026-11-19 实测确认）。
      DiagReport.register((source) async {
        final lines = ref
            .read(logsProvider)
            .list
            .map((log) => log.payload)
            .toList(growable: false);
        return buildDiagBundle(appName: appName, memoryLines: lines);
      });
      // 强提醒（已过期 / 流量用完 / 设备超限）：以前 ReminderManager 从未被调用，
      // 这些状态只能等用户点刷新才看到。启动时检查一次（内部按登录态与节流判断）。
      unawaited(ReminderManager.checkAndShow());
      // 2026-11-19 业主口径：资源自动更新 / 查找进程 / 仅统计代理默认打开。
      // 只改 @Default 只对新装有效，老机器 prefs 里存着 false，这里做一次性迁移。
      unawaited(_applyLfexpDefaults());
      unawaited(_warnPlaintextInstallKey());
      _warnCleanedLegacyData();
      unawaited(ref.read(systemActionProvider.notifier).updateLocalIp());
      _migrateProxiesDefaults();
      ref.read(profilesActionProvider.notifier).repairPanelProfiles();
      _autoUpdateProfilesTask();
      _autoUpdateResourcesTask();
      _initLink();
      if (!safeModeBuild) {
        unawaited(app?.initShortcuts());
      }
    });
  }

  void _warnCleanedLegacyData() {
    if (!LegacyDataCleanup.cleaned) {
      return;
    }
    LegacyDataCleanup.cleaned = false;
    unawaited(
      dialogs.showMessage(
        title: currentAppLocalizations.legacyDataTitle,
        message: TextSpan(text: currentAppLocalizations.legacyDataBody),
      ),
    );
  }

  void _initLink() {
    linkManager.initAppLinksListen((url) async {
      unawaited(window?.show());
      final message = currentAppLocalizations.createProfileFromUrlTip(url);
      final parts = message.split(url);
      final res = await dialogs.showMessage(
        title: currentAppLocalizations.addProfile,
        message: TextSpan(
          children: [
            TextSpan(text: parts.first),
            TextSpan(
              text: url,
              style: TextStyle(
                color: context.colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: context.colorScheme.primary,
              ),
            ),
            if (parts.length > 1) TextSpan(text: parts.last),
          ],
        ),
      );
      if (res != true) return;
      unawaited(
        ref.read(profilesActionProvider.notifier).addProfileFromLink(url),
      );
    });
  }

  /// 订阅：登录时拉一次，之后 **24 小时**再检查一次。
  ///
  /// 2026-11-19 业主口径：不要再「每 20 分钟扫一遍」，除了登录后的首次与这里的
  /// 24 小时周期，其他刷新只来自用户主动点击刷新按钮。
  Future<void> _applyLfexpDefaults() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var changed = false;
      if (prefs.getBool('lfexp_defaults_v1') != true) {
        final clash = ref.read(patchClashConfigProvider);
        if (!clash.geoAutoUpdate ||
            clash.findProcessMode != FindProcessMode.always) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  geoAutoUpdate: true,
                  findProcessMode: FindProcessMode.always,
                ),
              );
        }
        if (!ref.read(appSettingProvider).onlyStatisticsProxy) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(onlyStatisticsProxy: true));
        }
        changed = true;
        await prefs.setBool('lfexp_defaults_v1', true);
        commonPrint.log('[DEFAULTS] 已迁移：资源自动更新 / 查找进程 / 仅统计代理 = 开');
      }
      if (prefs.getBool('lf_defaults_v2') != true) {
        final vpn = ref.read(vpnSettingProvider);
        if (!vpn.ipv6) {
          ref.read(vpnSettingProvider.notifier).value = vpn.copyWith(
            ipv6: true,
          );
        }
        final clash = ref.read(patchClashConfigProvider);
        if (!clash.ipv6 || !clash.dns.ipv6) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  ipv6: true,
                  dns: state.dns.copyWith(ipv6: true),
                ),
              );
        }
        if (clash.tun.congestionController != 'bbr') {
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  tun: state.tun.copyWith(congestionController: 'bbr'),
                ),
              );
        }
        changed = true;
        await prefs.setBool('lf_defaults_v2', true);
        commonPrint.log('[DEFAULTS] 已迁移：IPv6 = 开 / 拥塞控制 = bbr');
      }
      if (prefs.getBool('lf_defaults_v3') != true) {
        final network = ref.read(networkSettingProvider);
        if (network.bypassPrivateRoute) {
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(bypassPrivateRoute: false));
        }
        final clash = ref.read(patchClashConfigProvider);
        if (!clash.tunOverrideKeys.contains(
          TunOverrideKey.congestionController,
        )) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  tunOverrideKeys: {
                    ...state.tunOverrideKeys,
                    TunOverrideKey.congestionController,
                  },
                ),
              );
        }
        changed = true;
        await prefs.setBool('lf_defaults_v3', true);
        commonPrint.log('[DEFAULTS] 已迁移：绕过私有路由 = 关 / 拥塞控制进覆写项');
      }
      if (prefs.getBool('lf_defaults_v4') != true) {
        // 0.9.5 新配置里 general-override-keys 可能是空数组，导致「内核」页
        // 的测速链接/统一延迟/TCP并发/IPv6/Geo低内存模式都不显示。
        final clash = ref.read(patchClashConfigProvider);
        if (clash.generalOverrideKeys.length !=
            GeneralOverrideKey.values.length) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  generalOverrideKeys: GeneralOverrideKey.values.toSet(),
                ),
              );
        }
        changed = true;
        await prefs.setBool('lf_defaults_v4', true);
        commonPrint.log('[DEFAULTS] 已迁移：内核覆写项全部展开');
      }
      if (prefs.getBool('lf_defaults_v5') != true) {
        // 0.9.5 上游把托盘「单色图标」默认改成 true，macOS 上表现为菜单栏
        // 一上来就是模板色。业主口径恢复旧默认：不勾选（彩色图标）。
        if (ref.read(appSettingProvider).monochromeTrayIcon) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(monochromeTrayIcon: false));
        }
        changed = true;
        await prefs.setBool('lf_defaults_v5', true);
        commonPrint.log('[DEFAULTS] 已迁移：托盘单色图标 = 关');
      }
      if (changed) {
        ref.read(storeActionProvider.notifier).savePreferencesDebounce();
      }
      if (kDebugMode) {
        final clash = ref.read(patchClashConfigProvider);
        final vpn = ref.read(vpnSettingProvider);
        try {
          final home = await appPath.homeDirPath;
          await File('$home/defaults-debug.log').writeAsString(
            '${DateTime.now().toIso8601String()} ipv6=${clash.ipv6} '
            'dnsIpv6=${clash.dns.ipv6} vpnIpv6=${vpn.ipv6} '
            'congestion=${clash.tun.congestionController} '
            'bypassPrivate=${ref.read(networkSettingProvider).bypassPrivateRoute} '
            'tunKeys=${clash.tunOverrideKeys.map((e) => e.name).join(',')}\n',
            mode: FileMode.append,
          );
        } catch (_) {}
      }
    } catch (error) {
      commonPrint.log('[DEFAULTS] 迁移失败：$error', logLevel: LogLevel.warning);
    }
  }

  /// 系统安全存储不可用、安装密钥只能回退 0600 明文文件时给一次可见提示。
  ///
  /// 以前这条路径只往 stderr 打一行，用户根本不知道数据目录里放着根密钥；
  /// Windows / Android 上尤其容易被忽略。每个安装提示一次：迁移成功后不再触发。
  Future<void> _warnPlaintextInstallKey() async {
    try {
      await getInstallDataKey();
      if (!installKeyStoredAsPlaintextFile) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      const noticeKey = 'lfexp_plaintext_key_notice_v1';
      if (prefs.getBool(noticeKey) == true) {
        return;
      }
      await prefs.setBool(noticeKey, true);
      final localizations = currentAppLocalizations;
      final title = localizations.plaintextKeyNoticeTitle;
      final body = localizations.plaintextKeyNoticeBody;
      if (globalState.navigatorKey.currentContext == null) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final context = globalState.navigatorKey.currentContext;
      if (context == null) {
        return;
      }
      await dialogs.showMessage(
        context: context,
        title: title,
        message: TextSpan(text: body),
      );
    } catch (_) {}
  }

  void _autoUpdateProfilesTask() {
    _autoUpdateProfilesTaskTimer = Timer(const Duration(hours: 24), () async {
      await ref.read(profilesActionProvider.notifier).autoUpdateProfiles();
      if (!mounted) {
        return;
      }
      ref.read(profilesActionProvider.notifier).repairPanelProfiles();
      _autoUpdateProfilesTask();
    });
  }

  /// 资源（geosite/geoip）与 MITM 模块仍按 20 分钟检查一次，它们有各自的
  /// 到期周期，与订阅刷新无关。
  void _autoUpdateResourcesTask() {
    _autoUpdateResourcesTaskTimer = Timer(
      const Duration(minutes: 20),
      () async {
        await ref.read(resourcesActionProvider.notifier).autoUpdate();
        await ref.read(mitmModulesActionProvider.notifier).autoUpdate();
        if (!mounted) {
          return;
        }
        _migrateProxiesDefaults();
        _autoUpdateResourcesTask();
      },
    );
  }

  Future<void> _handleConnectivityChanged(
    List<ConnectivityResult> results,
  ) async {
    commonPrint.log('connectivityChanged ${results.toString()}');
    unawaited(systemDnsCoordinator?.resync() ?? Future.value());
    unawaited(ref.read(systemActionProvider.notifier).updateLocalIp());
    final hasVpn = results.contains(ConnectivityResult.vpn);
    if (_preHasVpn == hasVpn) {
      ref.read(routeTrackerProvider.notifier).bumpHostEpoch();
      // Android's NetworkObserver tells the Core about a new network itself.
      if (system.isDesktop) {
        debouncer.call(
          FunctionTag.networkChange,
          ref.read(coreActionProvider.notifier).reportNetworkChange,
          duration: const Duration(milliseconds: 200),
        );
      }
    }
    _preHasVpn = hasVpn;
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        final textScale = themeProps.textScale;
        final prismApp = PrismApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          onNavigationNotification: (_) => true,
          localizationsDelegates: const [
            appLocalizationsDelegate,
            AppUiLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (context, child) {
            return buildManagerStack(
              isDesktop: system.isDesktop,
              onConnectivityChanged: _handleConnectivityChanged,
              terminateSignals: _terminateSignals,
              child: SidebarOverlayHost(child: child!),
            );
          },
          title: appName,
          locale: getLocaleForString(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: watchAppTheme(ref, Brightness.light),
          darkTheme: watchAppTheme(ref, Brightness.dark),
          textScale: textScale.enable ? textScale.scale : null,
          minTextScale: minTextScale,
          maxTextScale: maxTextScale,
          liquidGlass: switch (themeProps.liquidGlass) {
            LiquidGlassMode.none => null,
            LiquidGlassMode.ultra => LiquidGlassQuality.ultra,
            LiquidGlassMode.standard => LiquidGlassQuality.standard,
          },
          emojiFont: (family: FontFamily.twEmoji.value, pattern: emojiPattern),
          stackedBanners: !ref.watch(isMobileViewProvider),
          bannerTopInset: ref.watch(overlayTopOffsetProvider),
          remoteFocus: system.isTV,
          floatingKeyboard: app?.floatingKeyboard,
          onGenerateRoute: (settings) => HomeRoute(
            settings: settings,
            builder: (_) => KeyboardInsetHold(child: AuthGate(child: child!)),
          ),
        );
        final desktopWindow = window;
        return desktopWindow == null
            ? prismApp
            : HiddenWindowFocusGuard(
                shown: desktopWindow.shown,
                child: prismApp,
              );
      },
      child: const HomePage(),
    );
  }

  /// 一次性迁移：把旧默认（列表 / 标准布局 / 标准卡片）改成新默认
  /// （标签页 / 紧凑布局 / 紧凑卡片）。用户自己改过其它组合时不动。
  void _migrateProxiesDefaults() {
    final style = ref.read(proxiesStyleSettingProvider);
    final isOldDefault =
        style.type == ProxiesType.list &&
        style.layout == ProxiesLayout.standard &&
        style.cardType == ProxyCardType.standard;
    if (!isOldDefault) {
      return;
    }
    ref
        .read(proxiesStyleSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            type: ProxiesType.tab,
            layout: ProxiesLayout.tight,
            cardType: ProxyCardType.compact,
          ),
        );
  }

  @override
  void dispose() {
    linkManager.destroy();
    _autoUpdateProfilesTaskTimer?.cancel();
    _autoUpdateResourcesTaskTimer?.cancel();
    super.dispose();
  }
}
