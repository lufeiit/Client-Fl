import 'package:fl_clash/common/auth_service.dart';
import 'package:fl_clash/common/navigation_reset.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/app_sidebar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

/// 侧栏叠在 Navigator 之上：任何页面/侧滑页/弹窗都无法遮住它，
/// 点侧栏一定能切回目标页面。
///
/// 只负责桌面；移动端（底部导航）保持原样。
class SidebarOverlayHost extends ConsumerWidget {
  const SidebarOverlayHost({super.key, required this.child});

  final Widget child;

  static const width = 84.0;

  /// 与 prism_ui 的 `AnimatedVisibility.sidebar` 同一节奏（0.9.4）。
  static const _motion = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMobile = ref.watch(isMobileViewProvider);
    // 登录页不能带侧栏：侧栏在 Navigator 之上（本类），未登录时会把菜单栏
    // 一起画到登录界面上。
    //
    // 关键：`child`（Navigator）在树里的位置必须始终不变 —— 登录前后、
    // 桌面/移动切换都不能换父节点，否则 Flutter 会报 `_elements.contains`
    // 断言。所以 Stack 与 Padding 常驻，只让侧栏的可见性变化。
    return ValueListenableBuilder<bool>(
      valueListenable: AuthService.loggedIn,
      child: child,
      builder: (context, loggedIn, child) {
        final visible = loggedIn && !isMobile;
        return Stack(
          children: [
            AnimatedPadding(
              duration: _motion,
              curve: Easing.standardDecelerate,
              padding: EdgeInsetsDirectional.only(start: visible ? width : 0),
              child: child,
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: AnimatedVisibility.sidebar(
                visible: visible,
                child: const SizedBox(
                  width: width,
                  height: double.infinity,
                  child: SidebarOverlay(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class SidebarOverlay extends ConsumerWidget {
  const SidebarOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigationState = ref.watch(navigationStateProvider);
    final items = navigationState.navigationItems;
    final currentIndex = navigationState.currentIndex;
    final chrome = SurfaceLevel.card.colorOf(context.colorScheme);
    return Row(
      children: [
        Expanded(
          child: Surface(
            color: chrome,
            shape: BorderDirectional(end: Divider.createBorderSide(context)),
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: Directionality.of(context) == TextDirection.ltr,
              removeRight: Directionality.of(context) != TextDirection.ltr,
              child: AppSidebar(
                items: items,
                currentIndex: currentIndex,
                onSelected: (index) {
                  if (index < 0 || index >= items.length) {
                    return;
                  }
                  // 先把压在页面上的侧页/详情页关掉（回到该菜单的初始页）。
                  // 个别页面在 pop 期间可能已被销毁，异常不能挡住后面的切页。
                  try {
                    final nav = Navigator.of(context, rootNavigator: true);
                    if (nav.canPop()) {
                      nav.popUntil((route) => route.isFirst);
                    }
                  } catch (_) {}
                  // 让目标菜单页重建（连同它的子页面），回到菜单初始页。
                  resetNavigationPage();
                  ref
                      .read(currentPageLabelProvider.notifier)
                      .toPage(items[index].label);
                },
              ),
            ),
          ),
        ),
        // 侧栏与内容之间没有间隙；这里的占位仅用于消除 Row 的空闲宽度。
        const SizedBox.shrink(),
      ],
    );
  }
}
