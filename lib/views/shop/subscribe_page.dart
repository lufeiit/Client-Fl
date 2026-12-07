import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/shop/shop_notice.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 确认订阅面板：周期 + 优惠码 + 覆盖警告 + 支付方式 + 下单支付。
///
/// 视觉与旧二开一致（右侧滑出、底部常驻「确认支付」），但内容跑在独立路由里，
/// 见 [openSidePage]。
Future<bool?> showSubscribePage(
  BuildContext context, {
  required Map<String, dynamic> plan,
  required List<(String, String, num)> periods,
  required String Function(num?) fmtPrice,
  String? initialPeriod,
}) {
  return openSidePage<bool>(
    context,
    _SubscribePage(
      plan: plan,
      periods: periods,
      fmtPrice: fmtPrice,
      initialPeriod: initialPeriod,
    ),
  );
}

class _SubscribePage extends ConsumerStatefulWidget {
  const _SubscribePage({
    required this.plan,
    required this.periods,
    required this.fmtPrice,
    this.initialPeriod,
  });

  final Map<String, dynamic> plan;
  final List<(String, String, num)> periods;
  final String Function(num?) fmtPrice;
  final String? initialPeriod;

  @override
  ConsumerState<_SubscribePage> createState() => _SubscribePageState();
}

class _SubscribePageState extends ConsumerState<_SubscribePage> {
  final _coupon = TextEditingController();
  late String _period;
  List<Map<String, dynamic>>? _methods;
  int? _selectedMethod;
  bool _busy = false;
  bool _couponChecking = false;
  Map<String, dynamic>? _couponData;
  String? _couponError;
  bool _planDiffers = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPeriod;
    _period = (initial != null && widget.periods.any((p) => p.$1 == initial))
        ? initial
        : (widget.periods.isNotEmpty ? widget.periods.first.$1 : 'month_price');
    unawaited(_loadMethods());
    unawaited(_loadUserInfo());
  }

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  Future<void> _loadMethods() async {
    final methods = await SiteApi.paymentMethods();
    if (!mounted) return;
    setState(() {
      _methods = methods;
      if (methods.isNotEmpty) {
        _selectedMethod = (methods.first['id'] as num?)?.toInt();
      }
    });
  }

  /// 有未过期订阅且所选套餐不同 → 显示覆盖警告（与面板下单页一致）。
  Future<void> _loadUserInfo() async {
    try {
      final info = await SiteApi.userInfo();
      if (!mounted || info == null) return;
      final planId = (info['plan_id'] as num?)?.toInt();
      final expiredAt = (info['expired_at'] as num?)?.toInt();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final active = planId != null && expiredAt != null && expiredAt > now;
      setState(() {
        _planDiffers =
            active && planId != ((widget.plan['id'] as num?)?.toInt() ?? -1);
      });
    } catch (_) {}
  }

  num? get _originalPrice => (widget.plan[_period] as num?);

  /// 折扣后实付（分）：type=1 立减固定分，type=2 按百分比。
  num? get _finalPrice {
    final original = _originalPrice;
    if (original == null) return null;
    final coupon = _couponData;
    if (coupon == null) return original;
    final type = (coupon['type'] as num?)?.toInt() ?? 1;
    final value = (coupon['value'] as num?) ?? 0;
    final discount = type == 1
        ? value
        : type == 2
        ? original * value / 100
        : 0;
    final result = original - discount;
    return result < 0 ? 0 : result;
  }

  String _couponDesc(Map<String, dynamic> coupon) {
    final l10n = context.appLocalizations;
    final name = (coupon['name'] as String?) ?? '';
    final type = (coupon['type'] as num?)?.toInt() ?? 1;
    final value = (coupon['value'] as num?) ?? 0;
    final desc = type == 1
        ? l10n.discountSuffix((value / 100).toStringAsFixed(2))
        : l10n.discountPercent(
            value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1),
          );
    return name.isEmpty ? desc : '$name（$desc）';
  }

  Future<void> _confirmCoupon() async {
    final code = _coupon.text.trim();
    if (code.isEmpty) {
      setState(() {
        _couponData = null;
        _couponError = null;
      });
      return;
    }
    setState(() {
      _couponChecking = true;
      _couponError = null;
    });
    try {
      final coupon = await SiteApi.checkCoupon(
        code: code,
        planId: (widget.plan['id'] as num?)?.toInt() ?? 0,
        period: _period,
      );
      if (!mounted) return;
      setState(() {
        _couponData = coupon;
        _couponChecking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _couponData = null;
        _couponChecking = false;
        _couponError = userFacingErrorMessage(e, context.appLocalizations);
      });
    }
  }

  Future<void> _handlePay() async {
    final l10n = context.appLocalizations;
    final method = _selectedMethod;
    if (method == null) {
      dialogs.showBanner(
        PromptTexts.text('order.selectPayment', l10n.pleaseSelectPayment),
      );
      return;
    }
    final noticeOk = await showPaymentNotice(context);
    if (!noticeOk || !mounted) return;
    setState(() => _busy = true);
    try {
      final order = await SiteApi.createOrder(
        planId: (widget.plan['id'] as num?)?.toInt() ?? 0,
        period: _period,
        couponCode: _coupon.text.trim().isEmpty ? null : _coupon.text.trim(),
      );
      final tradeNo = order['trade_no']?.toString() ?? '';
      if (tradeNo.isEmpty) {
        throw Exception(l10n.orderCreateFailed);
      }
      final result = await SiteApi.checkoutOrder(
        tradeNo: tradeNo,
        method: method,
      );
      if (!mounted) return;
      if (!context.mounted) return;
      final rootContext = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop(true);
      await _afterCheckout(result, tradeNo, rootContext);
    } catch (e) {
      commonPrint.log('[SHOP] 下单失败：$e', logLevel: LogLevel.error);
      if (!mounted) return;
      final msg = userFacingErrorMessage(e, l10n);
      final pending =
          msg.contains('未付款') || msg.contains('未完成') || msg.contains('开通中');
      await dialogs.showAlert(
        title: l10n.paymentFailed,
        message: TextSpan(
          text: pending ? '$msg\n${l10n.pendingOrderHint}' : msg,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _afterCheckout(
    Map<String, dynamic> result,
    String tradeNo,
    BuildContext rootContext,
  ) async {
    final l10n = currentAppLocalizations;
    final type = (result['type'] as num?)?.toInt();
    final data = result['data'];
    if (type == -1 || data == true) {
      unawaited(
        ref
            .read(profilesActionProvider.notifier)
            .updateProfiles()
            .catchError((_) {}),
      );
      await dialogs.showAlert(
        title: l10n.paymentSuccess,
        message: TextSpan(text: l10n.orderCompleted),
      );
      return;
    }
    final payUrl =
        result['pay_url'] ?? result['url'] ?? (data is String ? data : null);
    if (payUrl is String && payUrl.isNotEmpty) {
      await openPaymentLink(rootContext, payUrl);
      return;
    }
    await dialogs.showAlert(
      title: l10n.confirmPayment,
      message: TextSpan(text: l10n.orderCreatedPayment(tradeNo)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final name = (widget.plan['name'] as String?) ?? l10n.planDefault;
    return SidePageScaffold(
      title: l10n.confirmSubscription,
      footer: SheetActionButton(
        label: l10n.confirmPayment,
        expand: true,
        onPressed: _busy ? null : () => unawaited(_handlePay()),
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTextStyle.title2.of(context, emphasized: true),
                ),
              ),
              Text(
                widget.fmtPrice(_finalPrice),
                style: AppTextStyle.title2
                    .of(context, emphasized: true)
                    .copyWith(color: colorScheme.primary),
              ),
            ],
          ),
          if (_planDiffers) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DashboardColors.of(context).tone,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      GlyphIcon(
                        AppGlyphs.warning,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          PromptTexts.text(
                            'shop.existingPlan.title',
                            l10n.existingSubTitle,
                          ),
                          style: AppTextStyle.callout
                              .of(context)
                              .copyWith(
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onSurface,
                              ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    PromptTexts.text(
                      'shop.existingPlan.override',
                      l10n.overrideWarn,
                    ),
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.error,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    PromptTexts.text(
                      'shop.existingPlan.offset',
                      l10n.offsetLogic,
                    ),
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onErrorContainer),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, label, price) in widget.periods)
                SheetChoiceChip(
                  label: '$label ${widget.fmtPrice(price)}',
                  selected: _period == key,
                  onTap: () => setState(() {
                    _period = key;
                    _couponData = null;
                    _couponError = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: _coupon,
                  decoration: InputDecoration(
                    hintText: l10n.couponInputHint,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SheetActionButton(
                label: l10n.confirm,
                filled: false,
                onPressed: _couponChecking
                    ? null
                    : () => unawaited(_confirmCoupon()),
              ),
            ],
          ),
          if (_couponData != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                GlyphIcon(
                  AppGlyphs.checkCircle,
                  size: 16,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _couponDesc(_couponData!),
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.primary),
                  ),
                ),
                Text(
                  '${l10n.originalPrice}${widget.fmtPrice(_originalPrice)} → ${widget.fmtPrice(_finalPrice)}',
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ] else if (_couponError != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                GlyphIcon(AppGlyphs.error, size: 16, color: colorScheme.error),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _couponError!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.error),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Text(
            l10n.paymentMethod,
            style: AppTextStyle.callout
                .of(context)
                .copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 6),
          if (_methods == null)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_methods!.isEmpty)
            Text(
              l10n.noPaymentMethod,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            )
          else
            for (final method in _methods!)
              _MethodRow(
                label: (method['name'] as String?) ?? l10n.paymentMethod,
                selected: _selectedMethod == (method['id'] as num?)?.toInt(),
                onTap: () => setState(
                  () => _selectedMethod = (method['id'] as num?)?.toInt(),
                ),
              ),
        ],
      ),
    );
  }
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
                  width: selected ? 5 : 1.5,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: AppTextStyle.callout.of(context)),
            ),
          ],
        ),
      ),
    );
  }
}
