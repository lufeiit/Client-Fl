import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/auth_service.dart';
import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/common/sensitive_cipher.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

/// 本机密钥对不上（重装、换签名包）时的可见提示。
///
/// 过去这种情况是静默的：订阅文件解不开、DB 加密列变成乱码，用户看到的是
/// “邮箱空白、订阅重复、节点为空”，客服无从判断。这里统一成一条可执行的提示：
/// 重新登录，由登录流程重建本机数据。
class SecureStorageGuard {
  SecureStorageGuard._();

  static bool _shown = false;
  static bool _pending = false;

  /// 由 profile 解密失败等处调用；UI 未就绪时等一帧再弹。
  static void reportFailure() {
    if (_shown) {
      return;
    }
    _pending = true;
    if (globalState.navigatorKey.currentContext != null) {
      unawaited(_show());
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_show());
    });
  }

  /// 启动时检查一次（DB 里若有解不开的密文，也会走到这里）。
  static Future<void> check() async {
    if (SensitiveCipher.hadDecryptFailure) {
      reportFailure();
    }
  }

  static Future<void> _show() async {
    if (_shown || !_pending) {
      return;
    }
    if (globalState.navigatorKey.currentContext == null) {
      return;
    }
    _shown = true;
    final appLocalizations = currentAppLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.secureStorageBrokenTitle,
      message: TextSpan(text: appLocalizations.secureStorageBrokenBody),
      confirmText: appLocalizations.logout,
    );
    if (res != true) {
      return;
    }
    await AuthService.logout();
    dialogs.showBanner(
      currentAppLocalizations.secureStorageBrokenRestart,
      level: BannerLevel.warning,
    );
  }
}
