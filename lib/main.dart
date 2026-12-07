import 'dart:async';
import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rust_api/rust_api.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'application.dart';
import 'bootstrap.dart';
import 'common/app_data.dart';
import 'common/common.dart';
import 'common/legacy_data.dart';
import 'common/lf_ca.dart';
import 'custom/http/lf_http_overrides.dart';
import 'common/preferences_store.dart';
import 'common/sensitive_cipher.dart';
import 'common/window.dart';

/// 本应用是图形客户端：没有 DISPLAY / WAYLAND_DISPLAY 时 Flutter 引擎起不来，
/// 错误页也画不出来。在终端里直接说明原因并退出，比挂在那里没有输出有用。
bool _hasDisplay() {
  final env = Platform.environment;
  return (env['DISPLAY']?.isNotEmpty ?? false) ||
      (env['WAYLAND_DISPLAY']?.isNotEmpty ?? false);
}

void main(List<String> args) {
  if (Platform.isLinux && !_hasDisplay()) {
    stderr.writeln(
      '$appName 是图形客户端：当前环境没有 DISPLAY / WAYLAND_DISPLAY，无法启动。'
      '无界面的服务器请使用路由客户端。',
    );
    exit(1);
  }
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // 2026-11-20：四个平台统一走加密文件 store。macOS（NSUserDefaults）和
      // Android（SharedPreferences.xml）此前是明文；旧数据在 SensitiveCipher
      // 就绪后由 migrateLegacyPreferences 搬一次。
      final legacyPreferencesStore = SharedPreferencesStorePlatform.instance;
      final filePreferencesStore = AtomicFilePreferencesStore(
        appPath.sharedPreferencesPath,
      );
      SharedPreferencesStorePlatform.instance = filePreferencesStore;
      if (Platform.isLinux) {
        linkManager.seedInitialLink(args);
      }
      FlutterError.onError = (details) {
        Future.microtask(() {
          commonPrint.logAlways(
            'exception: ${details.exception} stack: ${details.stack}',
            logLevel: LogLevel.warning,
          );
        });
      };
      try {
        await RustLib.init();
        final version = await system.init();
        // 2.0.0（main 分支）的库结构与本版不兼容：启动前清掉旧数据，
        // 让 drift 从空库开始；debug 数据目录本来就独立，不碰。提示在首帧后弹。
        if (!kDebugMode) {
          await LegacyDataCleanup.cleanIfNeeded();
        }
        // 2026-11-20：新仓此前从未初始化 SensitiveCipher —— 数据库敏感列、prefs 里的
        // 邮箱/密码、remote_site 缓存全都按明文写入（encrypt 在未初始化时原样返回）。
        // 必须在 bootstrap.init（开库 + 迁移 rekey）之前完成。
        // 先把 debug 日志落到数据目录：SensitiveCipher 初始化期间的
        // [install-key] 诊断（安全存储写失败/回读不一致）要靠它才能看到。
        if (kDebugMode) {
          final homeDir = await appPath.homeDirPath;
          CommonPrint.setupFileLog('$homeDir/app.log');
          CommonPrint.applyRemoteDebugLog(true);
        }
        await SensitiveCipher.init();
        final migratedPreferences = await migrateLegacyPreferences(
          legacy: legacyPreferencesStore,
          target: filePreferencesStore,
        );
        if (migratedPreferences) {
          await cleanupLegacyPreferenceStores();
        }
        await filePreferencesStore.encryptPlaintextFile();
        // 站点配置里的 OSS/API 地址在订阅拉取前就会进日志，先注册进打码池。
        SensitiveDomains.registerFixedUrls(currentSite.remoteConfigUrls);
        final container = await bootstrap.init(version);
        // 旧版本残留的明文内核配置：现在配置走内存（content）传给内核，这个文件
        // 不再被读写；留着等于把节点/密码摊在数据目录里。
        try {
          final home = await appPath.homeDirPath;
          final legacy = File('$home/config.yaml');
          if (await legacy.exists()) {
            await legacy.delete();
            commonPrint.log('[STORAGE] 已删除旧版明文 config.yaml');
          }
        } catch (_) {}
        await AppHttpOverrides.trustCoreRoots();
        // LFEXP: 先落盘双根 LF.PEM，再挂带锚的 HttpOverrides。
        await LfCa.install();
        HttpOverrides.global = LfHttpOverrides(container);
        request.attach(container.read);
        runApp(
          UncontrolledProviderScope(
            container: container,
            child: const Application(),
          ),
        );
      } catch (e, s) {
        runApp(
          InitErrorApp(
            error: e,
            stack: s,
            // 密钥不可用不是数据坏了：清理数据只会把能救回来的东西删掉，
            // 而且清完仍然起不来。这个场景只给「退出」。
            onClearData: e is InstallKeyUnavailable ? null : clearAppData,
            onExit: _exitAfterInitFailure,
          ),
        );
        unawaited(window?.showInitFailure(onExit: _exitAfterInitFailure));
      }
    },
    (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    },
  );
}

Future<void> _exitAfterInitFailure() async {
  await system.exit();
  window?.forceExit();
}
