import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

/// 从底部滑上来的面板（宽 520，顶部圆角），对齐旧二开的底部弹窗。
Future<T?> showBottomPanel<T>(
  BuildContext context,
  Widget child, {
  double maxWidth = 520,
}) {
  final width = math.min(maxWidth, MediaQuery.sizeOf(context).width);
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierColor: const Color(0x61000000),
      barrierDismissible: true,
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (routeContext, _, _) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(routeContext).height * 0.88,
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: ColoredBox(
                  color: DashboardColors.of(routeContext).card,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    ),
  );
}

/// 底部面板外壳：标题 + 关闭按钮 + 可滚动内容 + 可选底部操作区。
class BottomPanelScaffold extends StatelessWidget {
  const BottomPanelScaffold({
    super.key,
    required this.title,
    required this.child,
    this.footer,
    this.trailing,
    this.showClose = true,
  });

  final String title;
  final Widget child;
  final Widget? footer;

  /// 标题右侧的内容（如「已绑定 8/300 · 剩余解绑 15 次」）。
  final Widget? trailing;
  final bool showClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTextStyle.title3.of(context, emphasized: true),
                  ),
                ),
                if (trailing != null) trailing!,
                if (showClose)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: GlyphIcon(
                        AppGlyphs.close,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: child,
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: footer,
            ),
        ],
      ),
    );
  }
}
