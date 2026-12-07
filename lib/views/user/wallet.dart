import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/views/shop/pay_order_page.dart';
import 'package:fl_clash/views/support/auto_toast.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 我的钱包（对齐二开）：余额、充值、佣金划转与提现。
Future<void> showWalletPage(BuildContext context) {
  return openSheetPage<void>(context, const WalletView());
}

class WalletView extends StatefulWidget {
  const WalletView({super.key});

  @override
  State<WalletView> createState() => _WalletViewState();
}

class _WalletViewState extends State<WalletView> {
  Map<String, dynamic>? _info;
  bool _busy = false;

  /// 充值档位，与网页前端 WALLET_CONFIG.presetAmounts 一致。
  static const _amounts = [50.0, 100.0, 200.0, 500.0, 1000.0];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final info = await SiteApi.userInfo();
    if (!mounted) return;
    setState(() => _info = info);
  }

  String _fmtYuan(Object? raw) {
    final cents = _num(raw);
    final yuan = cents / 100;
    return yuan.toStringAsFixed(yuan == yuan.roundToDouble() ? 0 : 2);
  }

  static num _num(Object? value) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value) ?? 0;
    return 0;
  }

  /// 充值：创建充值订单后走统一支付面板。
  Future<void> _recharge(double amount) async {
    final l10n = context.appLocalizations;
    var value = amount;
    if (value <= 0) {
      final custom = await _askAmount();
      if (custom == null) return;
      value = custom;
    }
    if (!mounted) return;
    final confirmed = await dialogs.showMessage(
      title: l10n.confirmRecharge,
      message: TextSpan(text: l10n.confirmRechargeAmount('$value')),
      confirmText: l10n.confirm,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final order = await SiteApi.createDepositOrder(value);
      final tradeNo = order['trade_no']?.toString() ?? '';
      if (tradeNo.isEmpty) {
        throw Exception(l10n.orderCreateFailed);
      }
      if (!mounted) return;
      final paid = await showPayOrderPage(
        context,
        tradeNo: tradeNo,
        title: l10n.recharge,
      );
      if (paid == true && mounted) {
        await _load();
      }
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<double?> _askAmount() async {
    final controller = TextEditingController();
    final l10n = context.appLocalizations;
    final res = await dialogs.showCommonDialog<double>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.customAmount,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: '50',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SheetActionButton(
                          label: l10n.noticeCancel,
                          filled: false,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: 10),
                        SheetActionButton(
                          label: l10n.confirm,
                          onPressed: () {
                            final value = double.tryParse(
                              controller.text.trim(),
                            );
                            Navigator.of(dialogContext).pop(value);
                          },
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
    controller.dispose();
    return res;
  }

  /// 佣金划转到余额。
  Future<void> _transfer() async {
    final l10n = context.appLocalizations;
    final commission = _num(_info?['commission_balance']) / 100;
    final controller = TextEditingController();
    final res = await dialogs.showCommonDialog<double>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.transferCommission,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${l10n.commissionBalance} ¥${commission.toStringAsFixed(2)}',
                      style: AppTextStyle.footnote
                          .of(dialogContext)
                          .copyWith(
                            color: dialogContext.colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: l10n.customAmount,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SheetActionButton(
                          label: l10n.noticeCancel,
                          filled: false,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: 10),
                        SheetActionButton(
                          label: l10n.confirm,
                          onPressed: () {
                            final value = double.tryParse(
                              controller.text.trim(),
                            );
                            Navigator.of(dialogContext).pop(value);
                          },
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
    controller.dispose();
    if (res == null || res <= 0 || !mounted) return;
    try {
      await SiteApi.transferCommission(res);
      if (!mounted) return;
      showTipDialog(context, l10n.transferCommissionSuccess);
      await _load();
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  /// 佣金提现：面板按工单处理，需要方式 + 账号 + 金额。
  Future<void> _withdraw() async {
    final l10n = context.appLocalizations;
    Map<String, dynamic> config;
    try {
      config = await SiteApi.commConfig();
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
      return;
    }
    if ((_num(config['withdraw_close'])).toInt() == 1) {
      if (!mounted) return;
      await dialogs.showAlert(
        title: l10n.withdrawCommission,
        message: TextSpan(text: l10n.withdrawNotOpen),
      );
      return;
    }
    if (!mounted) return;
    final methods = (config['withdraw_methods'] as List?)
        ?.map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    if (methods == null || methods.isEmpty) {
      await dialogs.showAlert(
        title: l10n.withdrawCommission,
        message: TextSpan(text: l10n.withdrawNotOpen),
      );
      return;
    }
    final method = await dialogs.showCommonDialog<String>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.withdrawApply,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final item in methods)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(dialogContext).pop(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            item,
                            style: AppTextStyle.callout.of(dialogContext),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (method == null || !mounted) return;

    final accountController = TextEditingController();
    final amountController = TextEditingController();
    final confirmed = await dialogs.showCommonDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.withdrawCommission,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: accountController,
                      decoration: InputDecoration(
                        hintText: l10n.withdrawAccountHint,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: l10n.withdrawAmount,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SheetActionButton(
                          label: l10n.noticeCancel,
                          filled: false,
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(false),
                        ),
                        const SizedBox(width: 10),
                        SheetActionButton(
                          label: l10n.confirm,
                          onPressed: () {
                            if (accountController.text.trim().isEmpty) {
                              showTipDialog(
                                dialogContext,
                                l10n.withdrawAccountRequired,
                              );
                              return;
                            }
                            Navigator.of(dialogContext).pop(true);
                          },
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
    final account = accountController.text.trim();
    final amount = double.tryParse(amountController.text.trim()) ?? 0;
    accountController.dispose();
    amountController.dispose();
    if (confirmed != true || account.isEmpty || amount <= 0 || !mounted) {
      return;
    }
    try {
      await SiteApi.withdrawCommission(
        method: method,
        account: account,
        amountYuan: amount,
      );
      if (!mounted) return;
      showTipDialog(context, l10n.withdrawSubmitted);
      await _load();
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  Future<void> _redeemGiftCard() async {
    final l10n = context.appLocalizations;
    final controller = TextEditingController();
    final code = await dialogs.showCommonDialog<String>(
      context: context,
      child: Builder(
        builder: (dialogContext) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: PanelCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.giftCardRedeem,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        hintText: l10n.giftCardDesc,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SheetActionButton(
                          label: l10n.noticeCancel,
                          filled: false,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: 10),
                        SheetActionButton(
                          label: l10n.redeem,
                          onPressed: () => Navigator.of(
                            dialogContext,
                          ).pop(controller.text.trim()),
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
    controller.dispose();
    if (code == null || code.isEmpty || !mounted) return;
    try {
      await SiteApi.redeemGiftcard(code);
      if (!mounted) return;
      showTipDialog(context, l10n.balanceRecharged);
      await _load();
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  Future<void> _toggleAutoRenew(bool value) async {
    final l10n = context.appLocalizations;
    try {
      await SiteApi.updateUserSetting(autoRenewal: value ? 1 : 0);
      if (!mounted) return;
      setState(() {
        _info = {...?_info, 'auto_renewal': value ? 1 : 0};
      });
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  Widget _infoTile({
    required Glyph glyph,
    required String title,
    required Widget child,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final colorScheme = context.colorScheme;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(glyph, size: 20, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final balance = _fmtYuan(_info?['balance']);
    final commission = _fmtYuan(_info?['commission_balance']);
    final autoRenewal = (_num(_info?['auto_renewal']) == 1);
    return SheetPageScaffold(
      title: l10n.myWallet,
      trailing: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_load()),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: GlyphIcon(
            AppGlyphs.sync,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final tiles = [
                _infoTile(
                  glyph: AppGlyphs.resources,
                  title: l10n.walletBalance,
                  child: Text(
                    '¥$balance',
                    style: AppTextStyle.title2.of(context, emphasized: true),
                  ),
                ),
                _infoTile(
                  glyph: AppGlyphs.sync,
                  title: l10n.autoRenew,
                  trailing: _MiniSwitch(
                    value: autoRenewal,
                    onChanged: (value) => unawaited(_toggleAutoRenew(value)),
                  ),
                  child: Text(
                    l10n.autoRenewDesc,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                _infoTile(
                  glyph: AppGlyphs.sparkle,
                  title: l10n.giftCard,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.redeem,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      GlyphIcon(
                        AppGlyphs.chevronForward,
                        size: 14,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  onTap: () => unawaited(_redeemGiftCard()),
                  child: Text(
                    l10n.giftCardDesc,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
              ];
              if (!wide) {
                return Column(
                  children: [
                    for (final (index, tile) in tiles.indexed) ...[
                      if (index > 0) const SizedBox(height: 10),
                      tile,
                    ],
                  ],
                );
              }
              // 三张卡等高：IntrinsicHeight 只量 tiles 这一行，不包含下面的
              // 钱包按钮区（那条 Row 已改成固定宽度按钮，不会再被无界回调）。
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, tile) in tiles.indexed) ...[
                      if (index > 0) const SizedBox(width: 10),
                      Expanded(child: tile),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final info = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GlyphIcon(
                          AppGlyphs.resources,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            l10n.commissionBalance,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.callout
                                .of(context)
                                .copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '¥$commission',
                      style: AppTextStyle.title2.of(context, emphasized: true),
                    ),
                  ],
                );
                final transfer = _WalletButton(
                  label: l10n.transferCommission,
                  glyph: AppGlyphs.sync,
                  filled: false,
                  onTap: () => unawaited(_transfer()),
                );
                final withdraw = _WalletButton(
                  label: l10n.withdrawCommission,
                  glyph: AppGlyphs.resources,
                  onTap: () => unawaited(_withdraw()),
                );
                // 手机窄屏：标题和按钮挤在一行会把「佣金余额」截成「佣金…」，
                // 改成上下两段，按钮各占一半宽度。
                if (constraints.maxWidth < 380) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      info,
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: transfer),
                          const SizedBox(width: 10),
                          Expanded(child: withdraw),
                        ],
                      ),
                    ],
                  );
                }
                // 桌面宽屏：信息在左，两个按钮在右。
                // 按钮必须给固定宽度：这个 Row 在宽屏布局里会以无界宽度回调
                // 子节点，而 _WalletButton 内部是带 Flexible 的 Row，收到无界
                // 宽度会直接断言——桌面打开「我的钱包」崩在这里。
                return Row(
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: 12),
                    SizedBox(width: 156, child: transfer),
                    const SizedBox(width: 10),
                    SizedBox(width: 156, child: withdraw),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.recharge,
                  style: AppTextStyle.callout.of(context, emphasized: true),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.rechargeDesc,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 720 ? 3 : 2;
                    const gap = 10.0;
                    final width =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    final entries = [
                      for (final amount in _amounts) (amount, false),
                      (0.0, true),
                    ];
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final (amount, custom) in entries)
                          SizedBox(
                            width: width,
                            child: _WalletButton(
                              label: custom
                                  ? l10n.customAmount
                                  : '¥${amount.toStringAsFixed(0)}',
                              glyph: custom ? AppGlyphs.edit : null,
                              filled: false,
                              onTap: _busy
                                  ? null
                                  : () => unawaited(_recharge(amount)),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 钱包页按钮：图标 + 文字（最多两行，窄屏自动换行）。
class _WalletButton extends StatelessWidget {
  const _WalletButton({
    required this.label,
    required this.onTap,
    this.glyph,
    this.filled = true,
  });

  final String label;
  final Glyph? glyph;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = filled ? colorScheme.onPrimary : colorScheme.onSurface;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        // 手机窄屏放不下「佣金划转」四个字，固定高 + 单行会被截成「佣金」。
        // 改成最小高度 + 允许两行，文字居中。
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: filled ? colorScheme.primary : null,
          borderRadius: BorderRadius.circular(22),
          border: filled ? null : Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (glyph != null) ...[
              GlyphIcon(glyph!, size: 18, color: foreground),
              const SizedBox(width: 6),
            ],
            Flexible(
              // 一行放不下时整体缩小，不要把「佣金划转」拆成「佣金划 / 转」。
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(color: foreground, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 迷你开关（自动续费）。
class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Container(
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: Color(0xFFFFFFFF),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
