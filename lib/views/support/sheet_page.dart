import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// 打开一个铺满窗口的业务页（工单、账户安全）。
///
/// 这些页面里有表单、按钮和频繁的 setState。放进 prism 的 sheet 时，sheet 内部
/// 的 LayoutBuilder 会与按钮的按压动画抢同一帧的重建，触发
/// `'!_dirty': is not true` 并渲染成溢出屏。作为独立路由打开就稳定了。
Future<T?> openSheetPage<T>(BuildContext context, Widget page) {
  // 跟随 prism_ui 的页面转场：移动端是 iOS 27 的卡片转场
  // (CardPageRoute)，桌面端是淡入 (FadePageRoute)。
  return BaseNavigator.push<T>(context, _MaterialPage(child: page));
}

/// 独立路由里没有 Scaffold / Material 祖先时，Text 会落到 WidgetsApp 的
/// 兜底样式（黄黑双下划线）。这里补一层透明 Material，让自定义业务页在
/// 独立路由里也能拿到正常文字样式。
class _MaterialPage extends StatelessWidget {
  const _MaterialPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(type: MaterialType.transparency, child: child);
  }
}

/// 业务页外壳：左上角返回 + 铺满的内容区。
class SheetPageScaffold extends StatelessWidget {
  const SheetPageScaffold({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.onBack,
  });

  final Widget child;

  /// 顶部标题，居中显示（返回按钮在左，右侧可放一个操作）。
  final String? title;

  /// 标题行右侧的操作（如刷新）。
  final Widget? trailing;

  /// 自定义返回行为（多级页面回上一级）；为空时退出当前路由。
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      // 与主题页一致的页面底色（仪表盘/设置页都是这个）。
      color: SurfaceLevel.page.colorOf(context.colorScheme),
      child: SafeArea(
        child: Column(
          children: [
            // 与独立页同一套 bar：左侧圆形返回按钮，标题页面居中。
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: SizedBox(
                height: 56,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (title != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 80),
                        child: Text(
                          title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTextStyle.pageTitle.of(context),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AppBarActionButton(
                        data: IconButtonData(
                          glyph: Glyphs.backFor(Theme.of(context).platform),
                          tooltip: UiLocalizations.of(context).back,
                          onPressed:
                              onBack ?? () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
                    if (trailing != null)
                      Align(alignment: Alignment.centerRight, child: trailing!),
                  ],
                ),
              ),
            ),
            // 与「工具箱 → 主题」等官方页一致：内容贴 bar 之下，左右留边、
            // 不限制最大宽度（主题页的 section 自己负责宽度）。
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 打开一个自右侧滑入的浮动面板（宽 [maxWidth]，桌面保留背景遮罩）。
///
/// 商店的确认订阅页走这里：视觉上与旧版的 side sheet 一致，但内容跑在独立路由里，
/// 不会踩 prism sheet 内部 LayoutBuilder 与输入框重建互相抢占的坑。
Future<T?> openSidePage<T>(
  BuildContext context,
  Widget page, {
  double maxWidth = 520,
}) {
  final width = math.min(maxWidth, MediaQuery.sizeOf(context).width);
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      // 二开的抽屉遮罩更浅，深色下 38% 会把后面内容压得看不见。
      barrierColor: const Color(0x33000000),
      barrierDismissible: true,
      barrierLabel: '',
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (routeContext, _, _) {
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: ColoredBox(
              color: routeContext.colorScheme.surface,
              child: _MaterialPage(child: page),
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
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    ),
  );
}

/// 浮动面板外壳：标题 + 右上角关闭，底部可放一个常驻操作区。
class SidePageScaffold extends StatelessWidget {
  const SidePageScaffold({
    super.key,
    required this.title,
    required this.child,
    this.footer,
  });

  final String title;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTextStyle.title3.of(context, emphasized: true),
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: GlyphIcon(
                      AppGlyphs.close,
                      size: 20,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: child,
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: footer,
            ),
        ],
      ),
    );
  }
}
