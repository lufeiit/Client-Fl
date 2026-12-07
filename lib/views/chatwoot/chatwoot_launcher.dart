import 'package:dio/dio.dart';
import 'package:fl_clash/common/auth_service.dart';
import 'package:fl_clash/common/site_api.dart';
import 'package:fl_clash/common/sites.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/common/common.dart';
import 'package:flutter/material.dart' show Icon, Icons;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// 底部导航等入口直接打开客服（未配置时静默返回，不进中间页）
Future<void> openSupportChat() async {
  // 闭源分发版：完全不带客服
  final raw = AuthService.chatwoot;
  if (raw == null) return;
  final host = (raw['host'] as String? ?? '').replaceAll(RegExp(r'/+$'), '');
  final websiteToken =
      (raw['website_token'] as String? ?? raw['websiteToken'] as String? ?? '')
          .toString();
  if (host.isEmpty || websiteToken.isEmpty) return;
  await openChatwootInBrowser(
    SiteChatwoot(host: host, websiteToken: websiteToken, label: ''),
  );
}

/// 外部浏览器打开 chatwoot 客服聊天窗（带用户信息）：
///
/// 流程（与网页前端 ChatwootEmbed 一致，纯 HTTP 无需 CEF）：
/// ① 匿名会话：GET {host}/widget?website_token=xxx → HTML 中 window.authToken（JWT）
/// ② 绑定用户：PATCH /api/v1/widget/contact/set_user（header `x-auth-token`，
///    body identifier=登录邮箱 + 用户属性）→ 联系人关联邮箱+属性
/// ③ 外部打开：{host}/widget?website_token=xxx&cw_conversation=<token>
///    → 系统浏览器显示已绑定邮箱身份的聊天窗（历史会话/用户属性完整）
Future<void> openChatwootInBrowser(SiteChatwoot chatwoot) async {
  final host = chatwoot.host.replaceAll(RegExp(r'/+$'), '');
  final token = chatwoot.websiteToken;
  if (host.isEmpty || token.isEmpty) return;

  // ① 匿名会话拿 authToken
  final authToken = await _fetchWidgetAuthToken(host, token);
  // ② 绑定用户信息（失败则降级为匿名打开）
  if (authToken != null && authToken.isNotEmpty) {
    try {
      await _setChatwootUser(host, token, authToken);
    } catch (_) {}
  }
  // ③ 外部浏览器打开（带 cw_conversation）
  final suffix = authToken != null && authToken.isNotEmpty
      ? '&cw_conversation=$authToken'
      : '';
  final url = '$host/widget?website_token=$token$suffix';
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// 匿名会话：GET /widget 抓 HTML 里的 window.authToken（JWT，有效期约 180 天）
Future<String?> _fetchWidgetAuthToken(String host, String token) async {
  try {
    final res = await Dio().get<dynamic>(
      '$host/widget?website_token=$token',
      options: Options(responseType: ResponseType.plain),
    );
    final html = res.data?.toString() ?? '';
    final m = RegExp(r"window\.authToken = '([^']*)'").firstMatch(html);
    return m?.group(1);
  } catch (_) {
    return null;
  }
}

/// set_user：绑定登录邮箱 + 用户属性到 chatwoot 联系人
Future<void> _setChatwootUser(
  String host,
  String token,
  String authToken,
) async {
  final (email, attrs) = await buildChatwootUserData();
  if (email.isEmpty) return;
  await Dio().patch<dynamic>(
    '$host/api/v1/widget/contact/set_user?website_token=$token',
    options: Options(headers: {'x-auth-token': authToken}),
    data: {
      'identifier': email,
      'email': email,
      'name': email.split('@').first,
      'custom_attributes': attrs,
    },
  );
}

/// 获取用户数据（email + 属性映射，与网页前端 chatwootAttributes 一致）
Future<(String, Map<String, String>)> buildChatwootUserData() async {
  final email = AuthService.email ?? '';
  if (email.isEmpty) return ('', const <String, String>{});
  Map<String, dynamic>? info;
  try {
    info = await SiteApi.userInfo();
  } catch (_) {}
  // 套餐名称（user/info 只有 plan_id，需从 plan/fetch 查）
  String planName = '';
  final planId = info?['plan_id'];
  if (planId != null) {
    try {
      final plans = await SiteApi.plans();
      for (final p in plans) {
        if ((p['id'] as num?)?.toInt() == (planId as num?)?.toInt()) {
          planName = (p['name'] as String?) ?? '';
          break;
        }
      }
    } catch (_) {}
  }
  // 已用流量：优先用订阅信息（upload+download）
  num used = 0;
  try {
    final sub = globalState.container
        .read(currentProfileProvider)
        ?.subscriptionInfo;
    used = (sub?.upload ?? 0) + (sub?.download ?? 0);
  } catch (_) {}
  final transfer = (info?['transfer_enable'] as num?) ?? 0;
  final balance = ((info?['balance'] as num?) ?? 0) / 100;
  final commission = ((info?['commission_balance'] as num?) ?? 0) / 100;
  final attrs = <String, String>{
    'plan': planName.isEmpty ? '无' : planName,
    'expires': _fmtChatwootDate(info?['expired_at'] as num?),
    'balance': balance.toStringAsFixed(2) + ' 元',
    'used_traffic': _fmtChatwootGb(used),
    'total_traffic': _fmtChatwootGb(transfer),
    'telegram_id': (info?['telegram_id'] as num?) != null
        ? '${info?['telegram_id']}'
        : '未绑定',
    'commission_balance': commission.toStringAsFixed(2) + ' 元',
    'device_limit': (info?['device_limit'] as num?) != null
        ? '${info?['device_limit']}'
        : '无',
    'created_at': _fmtChatwootDate(info?['created_at'] as num?),
  };
  return (email, attrs);
}

/// unix 秒 → yyyy-MM-dd
String _fmtChatwootDate(num? ts) {
  if (ts == null || ts <= 0) return '无';
  final t = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
  final mm = t.month.toString().padLeft(2, '0');
  final dd = t.day.toString().padLeft(2, '0');
  return '${t.year}-$mm-$dd';
}

/// 字节 → GB 文案
String _fmtChatwootGb(num? bytes) {
  final b = (bytes ?? 0).toDouble();
  if (b <= 0) return '0 GB';
  final gb = b / 1024 / 1024 / 1024;
  return gb.toStringAsFixed(gb >= 100 ? 0 : 1) + ' GB';
}

/// 左侧导航栏底部的 chatwoot 客服入口（点击用系统浏览器打开，带用户信息）
class ChatwootSidebarEntry extends ConsumerWidget {
  const ChatwootSidebarEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 闭源分发版：侧边栏也不出现客服入口
    final loggedIn = ref.watch(
      profilesProvider.select((profiles) => profiles.isNotEmpty),
    );
    final raw = AuthService.chatwoot;
    if (!loggedIn) {
      return const SizedBox.shrink();
    }
    // 入口文字跟随界面语言（l10n），避免英文模式下仍显示后端固定的中文 label
    final label = AppLocalizations.of(context).chatwootLabel;
    final host = (raw?['host'] as String? ?? '').replaceAll(RegExp(r'/+$'), '');
    final websiteToken =
        (raw?['website_token'] as String? ??
                raw?['websiteToken'] as String? ??
                '')
            .toString();
    final colorScheme = context.colorScheme;
    final idleColor = colorScheme.onSurface;
    // 与侧栏导航项同一套外观：无涟漪、图标 24、文字 12、次要文字色。
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressRegion(
        shape: AppShape.all(10),
        onTap: () {
          if (host.isEmpty || websiteToken.isEmpty) return;
          openChatwootInBrowser(
            SiteChatwoot(host: host, websiteToken: websiteToken, label: label),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.support_agent, size: 24, color: idleColor),
              const SizedBox(height: 3),
              Text(label, style: TextStyle(fontSize: 12, color: idleColor)),
            ],
          ),
        ),
      ),
    );
  }
}
