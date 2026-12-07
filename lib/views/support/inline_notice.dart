import 'dart:async';

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

/// 业务页内联提示。
///
/// 面板业务页的反馈统一显示在页面顶部：全局 banner 走 rootNavigator 的
/// BannerHost，与页面里输入框的重建叠在同一帧时不稳定，不适合承载表单校验
/// 这类高频提示。
mixin InlineNoticeMixin<T extends StatefulWidget> on State<T> {
  String? notice;
  Timer? _noticeTimer;

  void showNotice(String text) {
    if (!mounted || text.isEmpty) {
      return;
    }
    setState(() => notice = text);
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() => notice = null);
      }
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  Widget buildNotice(BuildContext context) {
    final text = notice;
    if (text == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: context.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: context.colorScheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
