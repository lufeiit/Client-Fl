import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/shop/pay_order_page.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';

/// 订单记录：列表 + 详情，未支付订单可取消。
Future<void> showOrdersPage(BuildContext context) {
  return openSheetPage<void>(context, const _OrdersPage());
}

class _OrdersPage extends StatefulWidget {
  const _OrdersPage();

  @override
  State<_OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<_OrdersPage>
    with InlineNoticeMixin<_OrdersPage> {
  static const _periodLabels = <String, String>{
    'month_price': '月付',
    'quarter_price': '季付',
    'half_year_price': '半年付',
    'year_price': '年付',
    'two_year_price': '两年',
    'three_year_price': '三年',
    'onetime_price': '一次性',
    'reset_price': '流量重置',
  };

  List<Map<String, dynamic>> _orders = const [];
  bool _loading = true;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final orders = await SiteApi.orders();
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  Future<void> _openDetail(Map<String, dynamic> order) async {
    final tradeNo = order['trade_no']?.toString() ?? '';
    if (tradeNo.isEmpty) return;
    final detail = await SiteApi.orderDetail(tradeNo);
    if (!mounted) return;
    await _showOrderDetail(detail ?? order);
  }

  /// 订单详情：居中宽弹窗（宽 560），未支付可直接去支付。
  Future<void> _showOrderDetail(Map<String, dynamic> detail) {
    final l10n = context.appLocalizations;
    final status = _num(detail['status'], fallback: -1).toInt();
    final tradeNo = detail['trade_no']?.toString() ?? '';
    final period = detail['period']?.toString() ?? '';
    final plan = detail['plan'];
    final planName = plan is Map
        ? (plan['name']?.toString() ?? l10n.orderHistory)
        : l10n.orderHistory;
    final discount = _num(detail['discount_amount']);
    return dialogs.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      planName,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    if (period.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        _periodLabels[period] ?? period,
                        style: AppTextStyle.footnote
                            .of(dialogContext)
                            .copyWith(
                              color: dialogContext.colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _detailRow(dialogContext, l10n.status, _statusText(detail)),
                    _detailRow(
                      dialogContext,
                      l10n.orderAmount,
                      _price(detail['total_amount']),
                    ),
                    if (discount > 0)
                      _detailRow(
                        dialogContext,
                        l10n.coupon,
                        '-${_price(discount)}',
                      ),
                    _detailRow(dialogContext, l10n.orderNo, tradeNo),
                    _detailRow(
                      dialogContext,
                      l10n.orderTime,
                      _formatTime(detail['created_at']),
                    ),
                    const SizedBox(height: 18),
                    // 不论一个还是两个按钮，都排在同一行。
                    Row(
                      children: [
                        if (status == 0) ...[
                          Expanded(
                            child: SheetActionButton(
                              label: l10n.confirmPayment,
                              onPressed: () {
                                Navigator.of(dialogContext).pop();
                                unawaited(
                                  showPayOrderPage(
                                    context,
                                    tradeNo: tradeNo,
                                    title: l10n.confirmPayment,
                                  ).then((paid) {
                                    if (paid == true) {
                                      unawaited(_load());
                                    }
                                  }),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SheetActionButton(
                              label: l10n.cancelOrder,
                              filled: false,
                              onPressed: _cancelling
                                  ? null
                                  : () {
                                      Navigator.of(dialogContext).pop();
                                      unawaited(_cancel(tradeNo));
                                    },
                            ),
                          ),
                        ] else
                          Expanded(
                            child: SheetActionButton(
                              label: l10n.close,
                              filled: false,
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: AppTextStyle.callout
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value, style: AppTextStyle.callout.of(context))),
        ],
      ),
    );
  }

  Future<void> _cancel(String tradeNo) async {
    final l10n = context.appLocalizations;
    if (tradeNo.isEmpty) return;
    final confirmed = await dialogs.showMessage(
      message: TextSpan(text: l10n.confirmCancelOrder),
      title: l10n.cancelOrder,
      confirmText: l10n.confirm,
      destructive: true,
    );
    if (confirmed != true) return;
    setState(() => _cancelling = true);
    try {
      await SiteApi.cancelOrder(tradeNo);
      if (!mounted) return;
      setState(() => _cancelling = false);
      showNotice(l10n.cancelled);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  String _price(Object? raw) {
    final cents = _num(raw);
    if (cents <= 0) return '-';
    return '¥${(cents / 100).toStringAsFixed(2)}';
  }

  String _statusText(Map<String, dynamic> order) {
    final l10n = context.appLocalizations;
    return switch (_num(order['status'], fallback: -1).toInt()) {
      0 => l10n.pendingPayment,
      1 => l10n.inProgress,
      2 => l10n.cancelled,
      3 => l10n.completed,
      4 => l10n.refunded,
      _ => '-',
    };
  }

  Color _statusColor(Map<String, dynamic> order) {
    return switch (_num(order['status'], fallback: -1).toInt()) {
      0 || 1 => context.colorScheme.primary,
      3 => context.colorScheme.tertiary,
      _ => context.colorScheme.onSurfaceVariant,
    };
  }

  String _formatTime(Object? value) {
    if (value == null) return '-';
    if (value is num) {
      final millis = value > 100000000000
          ? value.toInt()
          : value.toInt() * 1000;
      final time = DateTime.fromMillisecondsSinceEpoch(millis);
      return '${time.year}-${_two(time.month)}-${_two(time.day)} '
          '${_two(time.hour)}:${_two(time.minute)}';
    }
    final text = value.toString();
    return text.length > 16 ? text.substring(0, 16) : text;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// 面板经 MySQL 返回的数值字段可能是字符串，统一解析。
  static num _num(Object? value, {num fallback = 0}) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value) ?? fallback;
    return fallback;
  }

  Widget _card({required Widget child}) {
    return PanelCard(padding: const EdgeInsets.all(16), child: child);
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value, style: AppTextStyle.callout.of(context))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    return SheetPageScaffold(
      title: l10n.orderHistory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildNotice(context),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_orders.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  l10n.noOrders,
                  style: AppTextStyle.callout.of(context),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: _orders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, index) {
                  final order = _orders[index];
                  final period = order['period']?.toString() ?? '';
                  final plan = order['plan'];
                  final planName = plan is Map
                      ? (plan['name']?.toString() ?? l10n.orderHistory)
                      : l10n.orderHistory;
                  return _card(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => unawaited(_openDetail(order)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      planName,
                                      style: AppTextStyle.callout.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    if (period.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        _periodLabels[period] ?? period,
                                        style: AppTextStyle.footnote
                                            .of(context)
                                            .copyWith(
                                              color: context
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _price(order['total_amount']),
                                style: AppTextStyle.callout.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _row(
                            l10n.orderNo,
                            order['trade_no']?.toString() ?? '-',
                          ),
                          _row(
                            l10n.orderTime,
                            _formatTime(order['created_at']),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                _statusText(order),
                                style: AppTextStyle.footnote
                                    .of(context)
                                    .copyWith(color: _statusColor(order)),
                              ),
                              const Spacer(),
                              GlyphIcon(
                                AppGlyphs.chevronForward,
                                size: 14,
                                color: context.colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
