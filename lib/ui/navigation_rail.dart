import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

const _railWidth = 84.0;
const _itemHeight = 58.0;
const _itemGap = 4.0;
const _iconSize = 24.0;
const _labelSize = 12.0;
const _headerTopGap = 18.0;
const _headerBottomGap = 20.0;

/// 选中指示条：贴着侧栏左边缘的一条竖线。
const _indicatorWidth = 3.0;
const _indicatorHeight = 24.0;

class AppRailDestination {
  const AppRailDestination({required this.glyph, required this.label});

  final Glyph glyph;
  final String label;
}

/// 桌面侧栏：图标在上、文字在下的窄栏，顶部放品牌区。
///
/// 对齐旧二开的 NavigationRail；没有展开/收起两种形态，宽度固定。
/// [windowControls] 是原生窗口按钮占用的区域（macOS 红黄绿），顶部会让开。
class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.header,
    this.footer,
    this.windowControls = Size.zero,
  });

  final List<AppRailDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// 品牌区：图标、站点中文名与英文名。
  final Widget? header;
  final Size windowControls;

  /// 贴在侧栏底部的内容（如在线客服）。
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final width = math.max(_railWidth, windowControls.width);
    final header = this.header;
    return ColoredBox(
      color: context.colorScheme.surfaceContainer,
      child: SafeArea(
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height:
                    windowControls.height +
                    _headerTopGap +
                    MediaQuery.sizeOf(context).height * 0.01,
              ),
              if (header != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: header,
                ),
              SizedBox(
                height:
                    _headerBottomGap + MediaQuery.sizeOf(context).height * 0.03,
              ),
              Expanded(
                child: ScrollConfiguration(
                  behavior: const HiddenBarScrollBehavior(),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final (index, destination)
                            in destinations.indexed) ...[
                          if (index > 0) const SizedBox(height: _itemGap),
                          _RailItem(
                            destination: destination,
                            selected: index == selectedIndex,
                            onTap: () => onSelected(index),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: footer,
                ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppRailDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    // 选中只改背景与左侧竖线，图标和文字颜色始终保持一致，和官方原版一样。
    final foreground = colorScheme.onSurfaceVariant;
    // 选中态用一层极淡的遮罩铺满整行，左侧再加一条主色竖线；
    // 不画圆角，和顶栏、内容区一样左右贴边。
    final fill = selected
        ? colorScheme.onSurface.withValues(alpha: 0.07)
        : Colors.transparent;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: FocusRing(
        shape: AppShape.none,
        child: PressRegion(
          onTap: onTap,
          shape: AppShape.none,
          fill: fill,
          overlay: WidgetStateProperty.fromMap({
            WidgetState.pressed: colorScheme.onSurface.withValues(alpha: 0.06),
            WidgetState.focused: colorScheme.onSurface.withValues(alpha: 0.1),
            WidgetState.hovered: colorScheme.onSurface.withValues(alpha: 0.04),
            WidgetState.any: Colors.transparent,
          }),
          mouseCursor: SystemMouseCursors.basic,
          child: Tooltip(
            message: destination.label,
            child: SizedBox(
              height: _itemHeight,
              child: Stack(
                children: [
                  if (selected)
                    Positioned(
                      left: 0,
                      top: (_itemHeight - _indicatorHeight) / 2,
                      child: Container(
                        width: _indicatorWidth,
                        height: _indicatorHeight,
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(_indicatorWidth),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconTheme.merge(
                          data: IconThemeData(
                            size: _iconSize,
                            color: foreground,
                          ),
                          child: AnimatedGlyph(
                            glyph: destination.glyph,
                            filled: selected,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Text(
                            destination.label,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(
                                  fontSize: _labelSize,
                                  height: 1.2,
                                  color: foreground,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
