import 'package:fl_clash/common/common.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 站点公告：仪表盘横幅与布局高度都读这一份，避免各自请求一次。
///
/// 未登录时 [SiteApi.notices] 返回空列表而不是抛错，provider 会把「空」缓存下来，
/// 用户随后登录也不会重取 —— 表现就是「有几率公告不出现」。这里在未登录时做
/// 短间隔重试（覆盖登录那几十秒），登录成功处再显式 invalidate 一次兜底。
final panelNoticesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  for (var attempt = 0; attempt < 6; attempt++) {
    final notices = await SiteApi.notices();
    if (notices.isNotEmpty || AuthService.isLoggedIn) {
      return notices;
    }
    await Future<void>.delayed(const Duration(seconds: 5));
  }
  return const [];
});
