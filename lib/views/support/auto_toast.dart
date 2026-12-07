import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// 业务结果提示：居中弹窗，没有按钮，点遮罩或返回即可关闭。
///
/// 与 [showAutoToast] 参数一致，只是换成需要用户看见并主动关掉的弹窗。
void showTipDialog(BuildContext context, String message, {String? title}) {
  unawaited(
    dialogs.showTip(
      context: context,
      title: title,
      message: TextSpan(text: message),
    ),
  );
}

/// 居中提示卡片：一次性反馈（签到、领取成功）用它，几秒后自动消失。
///
/// 用 OverlayEntry 而不是路由：不需要点确认，也不影响当前页面的返回栈。
void showAutoToast(
  BuildContext context,
  String message, {
  Duration duration = const Duration(milliseconds: 2200),
}) {
  final overlay = Navigator.of(context, rootNavigator: true).overlay;
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => IgnorePointer(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: ShapeDecoration(
                color: DashboardColors.of(context).card,
                shape: AppShape.all(18),
                shadows: DashboardShadows.e2(context),
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: AppTextStyle.callout.of(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Timer(duration, () {
    if (entry.mounted) {
      entry.remove();
    }
  });
}
