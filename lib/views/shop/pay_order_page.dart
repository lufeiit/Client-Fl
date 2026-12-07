import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/shop/shop_notice.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 已创建订单的支付面板：从右侧滑出，选支付方式 → 确认支付。
///
/// 商店订阅页是在下单选完套餐后直接支付；流量重置这类「先建单、后付款」的
/// 场景用它。
Future<bool?> showPayOrderPage(
  BuildContext context, {
  required String tradeNo,
  required String title,
}) {
  return openSidePage<bool>(
    context,
    _PayOrderPage(tradeNo: tradeNo, title: title),
  );
}

class _PayOrderPage extends ConsumerStatefulWidget {
  const _PayOrderPage({required this.tradeNo, required this.title});

  final String tradeNo;
  final String title;

  @override
  ConsumerState<_PayOrderPage> createState() => _PayOrderPageState();
}

class _PayOrderPageState extends ConsumerState<_PayOrderPage> {
  List<Map<String, dynamic>>? _methods;
  int? _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final methods = await SiteApi.paymentMethods();
    if (!mounted) return;
    setState(() {
      _methods = methods;
      _selected = (methods.first['id'] as num?)?.toInt();
    });
  }

  Future<void> _pay() async {
    final l10n = context.appLocalizations;
    final method = _selected;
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
      final result = await SiteApi.checkoutOrder(
        tradeNo: widget.tradeNo,
        method: method,
      );
      if (!mounted) return;
      final rootContext = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop(true);
      await _afterCheckout(result, widget.tradeNo, rootContext);
    } catch (e) {
      if (!mounted) return;
      await dialogs.showAlert(
        title: l10n.paymentFailed,
        message: TextSpan(text: userFacingErrorMessage(e, l10n)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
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
    final methods = _methods;
    return SidePageScaffold(
      title: widget.title,
      footer: SheetActionButton(
        label: l10n.confirmPayment,
        expand: true,
        onPressed: _busy ? null : () => unawaited(_pay()),
      ),
      child: methods == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                Text(
                  l10n.paymentMethod,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                for (final method in methods)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(
                      () => _selected = (method['id'] as num?)?.toInt(),
                    ),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: _selected == (method['id'] as num?)?.toInt()
                            ? colorScheme.secondaryContainer
                            : null,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              method['name']?.toString() ?? '',
                              style: AppTextStyle.callout.of(context),
                            ),
                          ),
                          if (_selected == (method['id'] as num?)?.toInt())
                            GlyphIcon(
                              AppGlyphs.check,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
