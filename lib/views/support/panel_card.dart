import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// 与仪表盘同视觉的卡片：卡片底色 + 大圆角 + e1 阴影。
///
/// 用于用户中心、套餐商城等业务页，替代原来 `surfaceContainerHighest + 14`
/// 的旧卡片，让全站卡片与仪表盘一致。
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  /// 内容需要贴到卡片边缘时打开（如自绘表格）。
  final Clip clipBehavior;

  static double radiusOf(BuildContext context) {
    return ViewScope.isMobileOf(context)
        ? DashboardCorner.mobileBlock
        : DashboardCorner.block;
  }

  static ShapeBorder shapeOf(BuildContext context) =>
      AppShape.all(radiusOf(context));

  @override
  Widget build(BuildContext context) {
    final card = Container(
      clipBehavior: clipBehavior,
      decoration: ShapeDecoration(
        color: DashboardColors.of(context).card,
        shape: shapeOf(context),
        shadows: DashboardShadows.e1(context),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      ),
    );
    final onTap = this.onTap;
    if (onTap == null) {
      return card;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: card,
    );
  }
}
