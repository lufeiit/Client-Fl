import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 可用优惠券列表：券码、折扣、剩余次数、适用套餐与周期。
Future<void> showCouponsPage(
  BuildContext context, {
  required List<Map<String, dynamic>> plans,
}) {
  return openSidePage<void>(context, _CouponsPage(plans: plans));
}

class _CouponsPage extends StatefulWidget {
  const _CouponsPage({required this.plans});

  final List<Map<String, dynamic>> plans;

  @override
  State<_CouponsPage> createState() => _CouponsPageState();
}

class _CouponsPageState extends State<_CouponsPage> {
  List<Map<String, dynamic>>? _coupons;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final coupons = await SiteApi.couponFetch();
    if (!mounted) return;
    setState(() => _coupons = coupons);
  }

  String _periodName(String period) {
    final l10n = context.appLocalizations;
    return switch (period) {
      'month_price' => l10n.monthPay,
      'quarter_price' => l10n.quarterPay,
      'half_year_price' => l10n.halfYearPay,
      'year_price' => l10n.yearPay,
      'two_year_price' => l10n.twoYearPay,
      'three_year_price' => l10n.threeYearPay,
      'onetime_price' => l10n.onetimePay,
      _ => period,
    };
  }

  String _planName(Object? planId) {
    if (planId == null) return '';
    final id = int.tryParse(planId.toString());
    if (id == null) return '';
    for (final plan in widget.plans) {
      if (((plan['id'] as num?)?.toInt()) == id) {
        return (plan['name'] as String?) ?? '';
      }
    }
    return '${context.appLocalizations.planIdPrefix}$id';
  }

  String _discount(Map<String, dynamic> coupon) {
    final type = (coupon['type'] as num?)?.toInt() ?? 1;
    final value = (coupon['value'] as num?) ?? 0;
    if (type == 1) {
      return context.appLocalizations.discountSuffix(
        (value / 100).toStringAsFixed(2),
      );
    }
    return context.appLocalizations.discountPercent(
      value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1),
    );
  }

  String _usage(Map<String, dynamic> coupon) {
    final l10n = context.appLocalizations;
    final remaining = (coupon['user_remaining'] as num?)?.toInt();
    if (remaining == null) return l10n.unlimitedTimes;
    if (remaining > 0) {
      final yearly = ((coupon['reset_yearly'] as num?) ?? 0) == 1;
      return yearly
          ? l10n.remainingThisYear(remaining)
          : l10n.remainingTotal(remaining);
    }
    return l10n.usedUp;
  }

  String _planScope(Map<String, dynamic> coupon) {
    final l10n = context.appLocalizations;
    final limit = coupon['limit_plan_ids'];
    if (limit is List && limit.isNotEmpty) {
      final names = limit
          .map(_planName)
          .where(
            (name) => name.isNotEmpty && !name.startsWith(l10n.planIdPrefix),
          )
          .toList();
      if (names.isNotEmpty) return names.join('/');
    }
    return l10n.allPlans;
  }

  String _periodScope(Map<String, dynamic> coupon) {
    final limit = coupon['limit_period'];
    if (limit is List && limit.isNotEmpty) {
      return limit.map((period) => _periodName(period.toString())).join('/');
    }
    return context.appLocalizations.allPeriods;
  }

  /// 限定套餐但套餐已下架/禁用的券不展示（与后端只列在售套餐一致）。
  List<Map<String, dynamic>> get _validCoupons {
    final coupons = _coupons ?? const <Map<String, dynamic>>[];
    if (widget.plans.isEmpty) return coupons;
    final planIds = widget.plans
        .map((plan) => (plan['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    if (planIds.isEmpty) return coupons;
    return coupons.where((coupon) {
      final limit = coupon['limit_plan_ids'];
      if (limit is! List || limit.isEmpty) return true;
      final ids = limit
          .map((id) => int.tryParse(id.toString()))
          .whereType<int>()
          .toSet();
      if (ids.isEmpty) return true;
      return ids.any(planIds.contains);
    }).toList();
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    dialogs.showBanner(context.appLocalizations.couponCopied(code));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final coupons = _validCoupons;
    return SidePageScaffold(
      title: l10n.availableCoupons,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_coupons == null)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (coupons.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  l10n.noCoupons,
                  style: AppTextStyle.callout.of(context),
                ),
              ),
            )
          else ...[
            PanelCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(
                l10n.couponCount(coupons.length),
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                itemCount: coupons.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, index) => _CouponCard(
                  coupon: coupons[index],
                  discount: _discount(coupons[index]),
                  usage: _usage(coupons[index]),
                  planScope: _planScope(coupons[index]),
                  periodScope: _periodScope(coupons[index]),
                  onCopy: (code) => unawaited(_copy(code)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CouponCard extends StatelessWidget {
  const _CouponCard({
    required this.coupon,
    required this.discount,
    required this.usage,
    required this.planScope,
    required this.periodScope,
    required this.onCopy,
  });

  final Map<String, dynamic> coupon;
  final String discount;
  final String usage;
  final String planScope;
  final String periodScope;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final code = coupon['code']?.toString() ?? l10n.coupon;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  code,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(
                        fontWeight: FontWeight.w600,
                        fontFamily: 'monospace',
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  discount,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: l10n.copyCoupon,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onCopy(code),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: GlyphIcon(
                      AppGlyphs.copy,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${l10n.usageCount}$usage',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.couponPlanScope}$planScope',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${l10n.couponPeriodScope}$periodScope',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
