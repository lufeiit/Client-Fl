import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:url_launcher/url_launcher.dart';

import 'app_localizations.dart';
import 'package:fl_clash/enum/enum.dart' show LogLevel;
import 'auth_service.dart';
import 'print.dart';
import 'site_api.dart';

/// 桌面端 OAuth 授权登录（Google）：
/// 本地起 HTTP 回调服务 → 打开系统浏览器到 Google 授权页 →
/// 面板授权完成后 302 跳回本地回调地址（携带 token / auth_data）→ 捕获并完成登录。
///
/// P2-16 回调校验（客户端尽力）：客户端生成随机 state 拼进 redirect query，
/// 回调携带 state 时必须一致才接受（防回调污染/CSRF）；面板若重建 redirect
/// 丢失 query ⇒ 回调缺 state ⇒ 记日志降级为现状行为（登录不被弄坏；
/// auth_data 随后仍会经 user/info 即时校验）。完整防伪需后端透传 redirect
/// 的自定义 query 参数。
class OAuthService {
  OAuthService._();

  static HttpServer? _server;

  /// 生成 OAuth state（Random.secure 16 字节 hex）
  static String _generateState() {
    final rand = Random.secure();
    return List<int>.generate(
      16,
      (_) => rand.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Google 授权登录。成功返回 (email, authData)，取消/失败抛异常。
  static Future<(String, String)> loginWithGoogle() async {
    // 1. 启动本地回调服务（随机端口，仅回环）
    await _server?.close(force: true);
    _server = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    // state 拼进 redirect query：面板 302 原样跳回时回调可校验一致性
    final state = _generateState();
    final callbackUrl =
        'http://127.0.0.1:${server.port}/oauth/callback?state=$state';
    final completer = Completer<Uri?>();

    server.listen((request) async {
      if (request.uri.path == '/oauth/callback') {
        final returnedState = request.uri.queryParameters['state'];
        if (returnedState != null && returnedState != state) {
          // state 不一致：非本次授权会话的回调（回调污染/CSRF），拒绝且
          // 不完成 completer，继续等待真正的回调
          commonPrint.log(
            'oauth callback state mismatch',
            logLevel: LogLevel.warning,
          );
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close();
          return;
        }
        if (returnedState == null) {
          // 面板未透传 redirect 的自定义 query（state 丢失）⇒ 客户端无法
          // 校验，降级为现状行为（需后端支持：302 时保留 redirect query）
          commonPrint.log(
            'oauth callback missing state '
            '(backend does not forward redirect query)',
            logLevel: LogLevel.warning,
          );
        }
        if (!completer.isCompleted) {
          completer.complete(request.uri);
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..write(
            '<!DOCTYPE html><html lang="zh"><head><meta charset="utf-8">'
            '<title>Authorization Successful</title></head>'
            '<body style="font-family:sans-serif;text-align:center;padding-top:80px;">'
            '<h2>✅ 授权成功 / Authorization Successful</h2>'
            '<p>请返回应用继续使用。Please return to the app to continue.</p>'
            '</body></html>',
          );
        await request.response.close();
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });

    // 2. 向面板请求 Google 授权 URL，并打开系统浏览器
    try {
      final authUrl = await SiteApi.oauthGoogleUrl(redirect: callbackUrl);
      final launched = await launchUrl(
        Uri.parse(authUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw Exception(currentAppLocalizations.oauthOpenFailed);
      }
    } catch (_) {
      await server.close(force: true);
      _server = null;
      rethrow;
    }

    // 3. 等待回调（15 分钟超时）
    Uri? uri;
    try {
      uri = await completer.future.timeout(const Duration(minutes: 15));
    } on TimeoutException {
      uri = null;
    } finally {
      await server.close(force: true);
      _server = null;
    }
    if (uri == null) {
      throw Exception(currentAppLocalizations.oauthTimeout);
    }

    // 4. 解析回调参数
    final error = uri.queryParameters['error'];
    if (error != null && error.isNotEmpty) {
      throw Exception(Uri.decodeComponent(error));
    }
    final authData = uri.queryParameters['auth_data'];
    if (authData == null || authData.isEmpty) {
      throw Exception(currentAppLocalizations.oauthCallbackMissing);
    }

    // 5. 用 auth_data 获取用户邮箱并完成登录态写入
    // （即向面板 user/info 即时校验 auth_data：无效凭证在此被拒绝，
    // 这一步同时是 P2-16 的凭证有效性验证，无需额外请求）
    final email = await _fetchEmail(authData);
    if (email == null || email.isEmpty) {
      throw Exception(currentAppLocalizations.oauthFetchEmailFailed);
    }
    return (email, authData);
  }

  /// 用 auth_data 调 user/info 拿邮箱（临时写入登录态以携带认证头，用完恢复）
  static Future<String?> _fetchEmail(String authData) async {
    final oldAuth = AuthService.authData;
    final oldEmail = AuthService.email;
    await AuthService.save(email: oldEmail ?? '', authData: authData);
    try {
      final info = await SiteApi.userInfo();
      final email = info?['email'];
      return email is String && email.isNotEmpty ? email : null;
    } finally {
      if (oldAuth != null && oldAuth.isNotEmpty) {
        await AuthService.save(email: oldEmail ?? '', authData: oldAuth);
      } else {
        await AuthService.logout();
      }
    }
  }
}
