import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'edit.dart';
import 'layout.dart';
import 'style.dart';
import 'widget_registry.dart';
import 'widgets/panel_actions.dart';
import 'widgets/update_status.dart';
import 'widgets/widgets.dart';

const _maxColumnWidth = 440.0;

class DashboardView extends ConsumerStatefulWidget {
  const DashboardView({super.key, this.platform});

  /// The host's platform when null.
  final SupportPlatform? platform;

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  var _editing = false;
  final _cardKeys = <DashboardWidget, GlobalKey>{};
  late final ScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setEditing(bool editing) {
    setState(() => _editing = editing);
  }

  GlobalKey _cardKeyOf(DashboardWidget widget) =>
      _cardKeys.putIfAbsent(widget, GlobalKey.new);

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform ?? SupportPlatform.currentPlatform;
    final viewSize = ref.watch(viewSizeProvider);
    final sideWidth = ref.watch(sideWidthProvider);
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final size = Size(viewSize.width - sideWidth, viewSize.height) / scale;
    final editable = !DashboardDensity.of(size).isDesktop;
    if (!editable) {
      _editing = false;
    }
    final editing = _editing;
    final gap = cardSpacingOf(context, ref.watch(viewModeProvider));
    final appLocalizations = context.appLocalizations;
    // 不用 Scaffold：它的标题栏是带渐变 scrim 的浮层，仪表盘的内容会顶到
    // 栏下，怎么调间距都会被那层 scrim 蒙住。这里自绘一行顶栏 + 内容。
    return ColoredBox(
      color: DashboardColors.of(context).page,
      child: Column(
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top + 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  // 公告吃剩余宽度，按钮按内容宽度排在右边。之前按钮区固定
                  // 占 1/4，手机窄屏放不下 4 个圆形按钮，会报 OVERFLOWED。
                  const Expanded(child: PanelNoticeBanner()),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      const _PanelIconSlot(child: PanelLocaleButton()),
                      const _PanelIconSlot(child: PanelThemeButton()),
                      const _PanelIconSlot(child: PanelRefreshButton()),
                      // 手机端不占这个槽位：0.9.5 的 LiveStatusButton 在内嵌内核
                      // 的手机上通常没有可显示的状态（渲染成空），却仍占 36 + 8
                      // 的宽度，把公告标题挤到只剩十来个像素、看起来像是空白。
                      // 桌面端保留（内核独立进程时有状态可显示）。
                      if (!editable && !editing)
                        const _PanelIconSlot(child: LiveStatusButton()),
                      if (editable && !editing)
                        _PanelIconSlot(
                          child: IconButton(
                            onPressed: () => _setEditing(true),
                            tooltip: appLocalizations.editDashboard,
                            icon: const GlyphIcon(AppGlyphs.edit, size: 18),
                          ),
                        ),
                      if (editing)
                        _PanelIconSlot(
                          child: IconButton(
                            onPressed: () => _setEditing(false),
                            tooltip: appLocalizations.done,
                            icon: const GlyphIcon(AppGlyphs.check, size: 18),
                          ),
                        ),
                      if (!editable) const UpdateStatusButton(),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TopInsetScope(
              inset: 8,
              child: LayoutBuilder(
                // The providers learn a resize a frame late, too late for the cards.
                builder: (context, constraints) {
                  final room = constraints.biggest / scale;
                  final layout = DashboardDensity.of(room);
                  return DashboardDensityScope(
                    density: layout,
                    scale: scale,
                    child: layout.isDesktop
                        ? _DesktopDashboard(
                            platform: platform,
                            columns: dashboardColumnsOf(room.width),
                            gap: gap,
                          )
                        : _MobileDashboard(
                            controller: _controller,
                            platform: platform,
                            gap: gap,
                            editing: editing,
                            cardKeyOf: _cardKeyOf,
                            onDone: () => _setEditing(false),
                          ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelIconSlot extends StatelessWidget {
  const _PanelIconSlot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 36,
      child: FittedBox(fit: BoxFit.contain, child: child),
    );
  }
}

/// Four columns fill the window, the tables taking what the rows above them
/// leave. A window too short for the tables, and every two column one, gets
/// the summary cards instead, so no list scrolls inside a page that scrolls.
class _DesktopDashboard extends StatelessWidget {
  const _DesktopDashboard({
    required this.platform,
    required this.columns,
    required this.gap,
  });

  final SupportPlatform platform;
  final int columns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final compact = density.isCompact;
    final scale = DashboardDensityScope.scaleOf(context);
    final base = EdgeInsetsDirectional.fromSTEB(
      16,
      context.contentTopPadding,
      24,
      24 + MediaQuery.paddingOf(context).bottom,
    );
    final topHeight = (compact ? 176 : 208) * scale;
    final controlHeight = (compact ? 56 : 64) * scale;
    final middleHeight = (compact ? 152 : 176) * scale;
    final tablesHeight = connectionsTableMinHeight(density, scale);
    final summaryHeight = (compact ? 112 : 120) * scale;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room =
            constraints.maxWidth - base.horizontal - gap * (columns - 1);
        final column = math.min(room / columns, _maxColumnWidth * scale);
        final inset = (room - column * columns) / 2;
        final padding = base.copyWith(
          start: base.start + inset,
          end: base.end + inset,
        );
        double span(int columns) => column * columns + gap * (columns - 1);
        Widget row(List<(int, Widget)> cards) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final (columns, card) in cards)
              SizedBox(
                width: span(columns),
                child: RepaintBoundary(child: card),
              ),
          ],
        );
        Widget sized(double height, Widget child) =>
            SizedBox(height: height, child: child);
        final switches =
            DashboardWidget.networkTakeover.platforms.contains(platform)
            ? const [
                (1, NetworkTakeoverTile(TakeoverSwitch.systemProxy)),
                (1, NetworkTakeoverTile(TakeoverSwitch.tun)),
              ]
            : const [(2, VpnTile())];
        final half = columns ~/ 2;
        final summaries = row([
          (half, const ConnectionStatsCard()),
          (half, const ProxyGroupsSummaryCard()),
        ]);
        if (columns == 2) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: padding,
            child: Column(
              spacing: gap,
              children: [
                sized(
                  topHeight,
                  const RepaintBoundary(child: CurrentOutboundCard()),
                ),
                sized(
                  topHeight,
                  row(const [
                    (1, SpeedCard(direction: TrafficDirection.upload)),
                    (1, SpeedCard(direction: TrafficDirection.download)),
                  ]),
                ),
                sized(
                  controlHeight,
                  const RepaintBoundary(child: PanelOutboundModeBar()),
                ),
                sized(controlHeight, row(switches)),
                sized(
                  middleHeight,
                  row(const [(1, IntranetIpCard()), (1, ProfilesCard())]),
                ),
                sized(middleHeight, row(const [(2, ServiceStatusCard())])),
                sized(summaryHeight, summaries),
              ],
            ),
          );
        }
        final rows = [
          sized(
            topHeight,
            row(const [
              (2, CurrentOutboundCard()),
              (1, SpeedCard(direction: TrafficDirection.upload)),
              (1, SpeedCard(direction: TrafficDirection.download)),
            ]),
          ),
          sized(
            controlHeight,
            row([(2, const PanelOutboundModeBar()), ...switches]),
          ),
          sized(
            middleHeight,
            row([
              const (1, IntranetIpCard()),
              const (1, ProfilesCard()),
              // 2 格宽：卡内列数按「半格」自适应，默认排 4 个。
              (2, ServiceStatusCard(columnWidth: column)),
            ]),
          ),
        ];
        final rowsHeight =
            padding.vertical +
            topHeight +
            controlHeight +
            middleHeight +
            gap * 3;
        final tablesFit = constraints.maxHeight >= rowsHeight + tablesHeight;
        final fills = constraints.maxHeight >= rowsHeight + summaryHeight;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: fills ? constraints.maxHeight : null,
            child: Padding(
              padding: padding,
              child: Column(
                spacing: gap,
                children: [
                  ...rows,
                  if (tablesFit)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: gap,
                        children: const [
                          Expanded(
                            flex: 3,
                            child: RepaintBoundary(
                              child: ConnectionsTableCard(),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: RepaintBoundary(child: ProxyGroupsCard()),
                          ),
                        ],
                      ),
                    )
                  else if (fills)
                    Expanded(child: summaries)
                  else
                    sized(summaryHeight, summaries),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MobileDashboard extends ConsumerWidget {
  const _MobileDashboard({
    required this.controller,
    required this.platform,
    required this.gap,
    required this.editing,
    required this.cardKeyOf,
    required this.onDone,
  });

  final ScrollController controller;
  final SupportPlatform platform;
  final double gap;
  final bool editing;
  final GlobalKey Function(DashboardWidget widget) cardKeyOf;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(
      dashboardStateProvider.select((state) => state.dashboardWidgets),
    );
    final top = context.contentTopPadding;
    final bottom = 16 + context.bottomInset;
    return CustomScrollView(
      controller: controller,
      // A viewport per card lays them all out and holds the scroll end still.
      scrollCacheExtent: editing
          ? ScrollCacheExtent.viewport(DashboardWidget.values.length.toDouble())
          : null,
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final side = dashboardMobileSideOf(constraints.crossAxisExtent);
            final widgets = [
              for (final widget in saved)
                if (widget.platforms.contains(platform)) widget,
            ];
            if (editing) {
              return DashboardEditor(
                platform: platform,
                widgets: widgets,
                cardKeyOf: cardKeyOf,
                padding: EdgeInsets.fromLTRB(side, top, side, bottom),
                gap: gap,
                onDone: onDone,
              );
            }
            return SliverPadding(
              padding: EdgeInsets.fromLTRB(side, top, side, bottom),
              // A lazy list estimates the cards it has not laid out from the
              // ones it has; cards this uneven move the scroll end as it goes.
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    for (final widget in widgets)
                      _OnScreen(
                        child: RepaintBoundary(
                          key: cardKeyOf(widget),
                          child: widget.card,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Stops a card's tickers, polls and provider updates out of view, where an
/// update still costs Impeller a frame of the whole screen.
class _OnScreen extends StatefulWidget {
  const _OnScreen({required this.child});

  final Widget child;

  @override
  State<_OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<_OnScreen> {
  ScrollPosition? _position;
  var _shown = true;
  var _checkPending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_checkAfterLayout);
      _position = position?..addListener(_checkAfterLayout);
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_checkAfterLayout);
    super.dispose();
  }

  // Only layout places the card, and a card above can move it unscrolled.
  void _checkAfterLayout() {
    if (_checkPending) {
      return;
    }
    _checkPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      _check();
    });
  }

  void _check() {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) {
      return;
    }
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox) {
      return;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      Offset.zero & box.size,
    );
    final shown = rect.overlaps(Offset.zero & viewport.size);
    if (shown != _shown) {
      setState(() => _shown = shown);
    }
  }

  @override
  Widget build(BuildContext context) {
    _checkAfterLayout();
    return TickerMode(enabled: _shown, child: widget.child);
  }
}
