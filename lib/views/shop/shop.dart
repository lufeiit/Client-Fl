import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/shop/coupons_page.dart';
import 'package:fl_clash/views/shop/shop_notice.dart';
import 'package:fl_clash/views/shop/subscribe_page.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 套餐商城：套餐网格 + 权益 + 立即订阅（购买须知 → 确认订阅 → 支付须知）。
///
/// 显示与流程对齐旧二开：[`_planCard`] 展示权益清单与起步周期价格，
/// 下单走 [showSubscribePage]（右侧面板），优惠券单独成页。
class ShopView extends ConsumerStatefulWidget {
  const ShopView({super.key});

  @override
  ConsumerState<ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends ConsumerState<ShopView> {
  List<Map<String, dynamic>>? _plans;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plans = await SiteApi.plans();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _loading = false;
      });
    } catch (e) {
      commonPrint.log('[SHOP] 加载套餐失败：$e', logLevel: LogLevel.warning);
      if (!mounted) return;
      setState(() {
        _error = userFacingErrorMessage(e, context.appLocalizations);
        _loading = false;
      });
    }
  }

  /// 面板价格单位为分（1999 = ¥19.99），整数价不带小数。
  String _price(num? cents) {
    if (cents == null || cents <= 0) {
      return context.appLocalizations.planFree;
    }
    final price = cents / 100;
    final digits = price == price.roundToDouble() ? 0 : 2;
    return '¥${price.toStringAsFixed(digits)}';
  }

  /// `/user/plan/fetch` 的 transfer_enable 单位是 GB（用户流量才是字节）。
  String _transfer(num? gb) {
    if (gb == null || gb <= 0) {
      return context.appLocalizations.unlimitedTraffic;
    }
    final digits = gb == gb.roundToDouble() ? 0 : 1;
    return '${gb.toStringAsFixed(digits)} GB';
  }

  List<(String, String, num)> _periods(Map<String, dynamic> plan) {
    final l10n = context.appLocalizations;
    final known = <(String, String)>[
      ('month_price', l10n.monthPay),
      ('quarter_price', l10n.quarterPay),
      ('half_year_price', l10n.halfYearPay),
      ('year_price', l10n.yearPay),
      ('two_year_price', l10n.twoYearPay),
      ('three_year_price', l10n.threeYearPay),
      ('onetime_price', l10n.onetimePay),
    ];
    final result = <(String, String, num)>[];
    for (final (key, label) in known) {
      final value = plan[key] as num?;
      if (value != null && value > 0) {
        result.add((key, label, value));
      }
    }
    return result;
  }

  /// 网站 plan.content 是权益 JSON：[{"feature":"...","support":true/false}]。
  List<(String, bool)> _benefits(Map<String, dynamic> plan) {
    final content = plan['content'];
    if (content is! String || content.isEmpty) return const [];
    try {
      final list = jsonDecode(content);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map(
            (item) =>
                (item['feature']?.toString() ?? '', item['support'] == true),
          )
          .where((item) => item.$1.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _showCoupons() {
    return showCouponsPage(context, plans: _plans ?? const []);
  }

  /// 点「立即订阅」：先弹购买须知，确认后打开确认订阅面板。
  Future<void> _buy(Map<String, dynamic> plan) async {
    final periods = _periods(plan);
    if (periods.isEmpty) {
      dialogs.showBanner(context.appLocalizations.notOpen);
      return;
    }
    await showShopNotice(context);
    if (!mounted) return;
    await showSubscribePage(
      context,
      plan: plan,
      periods: periods,
      fmtPrice: _price,
    );
  }

  Widget _planCard(Map<String, dynamic> plan) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final name = (plan['name'] as String?) ?? l10n.planDefault;
    final transfer = _transfer(plan['transfer_enable'] as num?);
    final deviceLimit = (plan['device_limit'] as num?)?.toInt() ?? 0;
    final benefits = _benefits(plan);
    final periods = _periods(plan);
    final start = periods.isNotEmpty ? periods.first : null;
    return PanelCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                start == null
                    ? l10n.notOpen
                    : '${start.$2} ${_price(start.$3)}',
                style: AppTextStyle.callout
                    .of(context)
                    .copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$transfer${deviceLimit > 0 ? ' · $deviceLimit ${l10n.deviceSuffix}' : ''}',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          if (benefits.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final benefit in benefits)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    GlyphIcon(
                      benefit.$2 ? AppGlyphs.checkCircle : AppGlyphs.block,
                      size: 14,
                      color: benefit.$2
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        benefit.$1,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: benefit.$2
                                  ? colorScheme.onSurface
                                  : colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 14),
          SheetActionButton(
            label: l10n.subscribeNow,
            expand: true,
            onPressed: () => unawaited(_buy(plan)),
          ),
        ],
      ),
    );
  }

  Widget _planGrid(List<Map<String, dynamic>> plans) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = constraints.maxWidth.clamp(0.0, 1400.0);
        final columns = contentWidth >= 1180
            ? 4
            : contentWidth >= 880
            ? 3
            : contentWidth >= 620
            ? 2
            : 1;
        const gap = 14.0;
        final cardWidth = (contentWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final plan in plans)
              SizedBox(width: cardWidth, child: _planCard(plan)),
          ],
        );
      },
    );
  }

  Widget _errorView() {
    final l10n = context.appLocalizations;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.error),
          ),
          const SizedBox(height: 12),
          SheetActionButton(
            label: l10n.retry,
            filled: false,
            onPressed: () => unawaited(_load()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final plans = _plans ?? const <Map<String, dynamic>>[];
    return Scaffold(
      title: l10n.planShop,
      isLoading: _loading,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sparkle,
          tooltip: l10n.coupon,
          onPressed: () => unawaited(_showCoupons()),
        ),
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: l10n.update,
          isLoading: _loading,
          onPressed: () => unawaited(_load()),
        ),
      ],
      body: _error != null
          ? _errorView()
          : _loading && plans.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : plans.isEmpty
          ? Center(
              child: Text(
                l10n.notOpen,
                style: AppTextStyle.callout.of(context),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                context.appBarInset,
                20,
                32 + context.bottomInset,
              ),
              children: [
                PanelCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Text(
                    l10n.choosePlanTitle,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: context.colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 14),
                _planGrid(plans),
              ],
            ),
    );
  }
}
