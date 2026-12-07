import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 邀请与佣金：邀请码、邀请记录、佣金划转/提现、礼品卡兑换。
Future<void> showInvitePage(BuildContext context) {
  return openSheetPage<void>(context, const _InvitePage());
}

class _InvitePage extends ConsumerStatefulWidget {
  const _InvitePage();

  @override
  ConsumerState<_InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends ConsumerState<_InvitePage>
    with InlineNoticeMixin<_InvitePage> {
  final _transferAmount = TextEditingController();
  final _withdrawAccount = TextEditingController();
  final _withdrawAmount = TextEditingController();
  final _giftCode = TextEditingController();

  Map<String, dynamic>? _invite;
  Map<String, dynamic>? _config;
  List<Map<String, dynamic>> _records = const [];
  String? _withdrawMethod;
  bool _loading = true;
  bool _generating = false;
  bool _transferring = false;
  bool _withdrawing = false;
  bool _redeeming = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _transferAmount.dispose();
    _withdrawAccount.dispose();
    _withdrawAmount.dispose();
    _giftCode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        SiteApi.invite(),
        SiteApi.commConfig(),
        SiteApi.inviteDetails(),
      ]);
      if (!mounted) return;
      final config = results[1] as Map<String, dynamic>;
      final methods = _methods(config);
      setState(() {
        _invite = results[0] as Map<String, dynamic>?;
        _config = config;
        _records = results[2] as List<Map<String, dynamic>>;
        _withdrawMethod ??= methods.isNotEmpty ? methods.first : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  static List<String> _methods(Map<String, dynamic>? config) {
    final raw = config?['withdraw_methods'];
    if (raw is Map) {
      return raw.values.map((item) => item.toString()).toList(growable: false);
    }
    if (raw is List) {
      return raw.map((item) => item.toString()).toList(growable: false);
    }
    return const [];
  }

  List<Map<String, dynamic>> get _codes {
    final raw = _invite?['codes'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  /// stat: [注册人数, 有效佣金, 确认中佣金, 佣金比例, 可用佣金]（金额单位为分）
  num _stat(int index) {
    final raw = _invite?['stat'];
    if (raw is List && raw.length > index) {
      return (raw[index] as num?) ?? 0;
    }
    return 0;
  }

  num get _balance => _stat(4);

  num get _minWithdraw =>
      ((_config?['min_withdraw_amount'] as num?) ?? 0).toDouble();

  String get _symbol => (_config?['currency_symbol'] as String?) ?? '¥';

  String _money(num fen) => (fen / 100).toStringAsFixed(2);

  Future<void> _generate() async {
    final l10n = context.appLocalizations;
    if (_generating) return;
    setState(() => _generating = true);
    try {
      final code = await SiteApi.generateInvite();
      if (!mounted) return;
      setState(() => _generating = false);
      showNotice(
        code != null && code.isNotEmpty
            ? l10n.inviteCodeGenerated(code)
            : l10n.inviteCodeGeneratedSimple,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _deleteCode(String code) async {
    final l10n = context.appLocalizations;
    try {
      await SiteApi.deleteInvite(code);
      if (!mounted) return;
      showNotice(l10n.inviteCodeDeleted);
      await _load();
    } catch (e) {
      if (!mounted) return;
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _copy(String text, String notice) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showNotice(notice);
  }

  Future<void> _transfer() async {
    final l10n = context.appLocalizations;
    final amount = double.tryParse(_transferAmount.text.trim());
    if (amount == null || amount <= 0) {
      showNotice(l10n.transferAmountInvalid);
      return;
    }
    if (amount * 100 > _balance) {
      showNotice(l10n.transferAmountInvalid);
      return;
    }
    setState(() => _transferring = true);
    try {
      await SiteApi.transferCommission(amount);
      if (!mounted) return;
      _transferAmount.clear();
      setState(() => _transferring = false);
      showNotice(l10n.transferCommissionSuccess);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _transferring = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _withdraw() async {
    final l10n = context.appLocalizations;
    final method = _withdrawMethod;
    final account = _withdrawAccount.text.trim();
    final amount = double.tryParse(_withdrawAmount.text.trim());
    if (method == null || method.isEmpty) {
      showNotice(l10n.withdrawMethod);
      return;
    }
    if (account.isEmpty) {
      showNotice(l10n.withdrawAccountRequired);
      return;
    }
    if (amount == null || amount <= 0) {
      showNotice(l10n.transferAmountInvalid);
      return;
    }
    if (_minWithdraw > 0 && amount < _minWithdraw) {
      showNotice(
        '${l10n.withdrawCommission}: ${_symbol}${_minWithdraw.toStringAsFixed(0)}',
      );
      return;
    }
    if (amount * 100 > _balance) {
      showNotice(l10n.transferAmountInvalid);
      return;
    }
    setState(() => _withdrawing = true);
    try {
      await SiteApi.withdrawCommission(
        method: method,
        account: account,
        amountYuan: amount,
      );
      if (!mounted) return;
      _withdrawAmount.clear();
      setState(() => _withdrawing = false);
      showNotice(l10n.withdrawSubmitted);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _withdrawing = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _redeem() async {
    final l10n = context.appLocalizations;
    final code = _giftCode.text.trim();
    if (code.isEmpty) {
      showNotice(l10n.enterGiftCardCode);
      return;
    }
    setState(() => _redeeming = true);
    try {
      await SiteApi.redeemGiftcard(code);
      if (!mounted) return;
      _giftCode.clear();
      setState(() => _redeeming = false);
      showNotice(l10n.redeemSuccess);
    } catch (e) {
      if (!mounted) return;
      setState(() => _redeeming = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Widget _card({required Widget child}) {
    return PanelCard(padding: const EdgeInsets.all(16), child: child);
  }

  Widget _sectionTitle(String text, {String? desc}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: AppTextStyle.callout.of(context, emphasized: true)),
        if (desc != null && desc.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            desc,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  Widget _statItem(String label, String value) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTextStyle.callout.of(context, emphasized: true),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(hintText: hint, isDense: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    if (_loading) {
      return const SheetPageScaffold(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final methods = _methods(_config);
    final withdrawClosed = (_config?['withdraw_close'] as num?)?.toInt() == 1;
    return SheetPageScaffold(
      title: l10n.inviteManage,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PanelCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              l10n.inviteManageDesc,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
          buildNotice(context),
          _card(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _statItem(l10n.registeredUsers, '${_stat(0)}'),
                _statItem(l10n.commissionRate, '${_stat(3).toInt()}%'),
                _statItem(l10n.validCommission, '$_symbol${_money(_stat(1))}'),
                _statItem(
                  l10n.pendingCommission,
                  '$_symbol${_money(_stat(2))}',
                ),
                _statItem(
                  l10n.withdrawableCommission,
                  '$_symbol${_money(_balance)}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: _sectionTitle(l10n.myInviteCode)),
                    SheetActionButton(
                      label: l10n.generate,
                      filled: false,
                      onPressed: _generating
                          ? null
                          : () => unawaited(_generate()),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_codes.isEmpty)
                  Text(
                    l10n.noInviteCodes,
                    style: AppTextStyle.footnote.of(context),
                  )
                else
                  for (final item in _codes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item['code']?.toString() ?? '-',
                              style: AppTextStyle.callout.of(context),
                            ),
                          ),
                          SheetActionButton(
                            label: l10n.copy,
                            filled: false,
                            onPressed: () => unawaited(
                              _copy(
                                item['code']?.toString() ?? '',
                                l10n.inviteCopied,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SheetActionButton(
                            label: l10n.delete,
                            filled: false,
                            onPressed: () => unawaited(
                              _deleteCode(item['code']?.toString() ?? ''),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(l10n.inviteRecords),
                const SizedBox(height: 8),
                if (_records.isEmpty)
                  Text(
                    l10n.noInviteRecords,
                    style: AppTextStyle.footnote.of(context),
                  )
                else
                  for (final record in _records.take(10))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              record['email']?.toString() ?? '-',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.footnote.of(context),
                            ),
                          ),
                          Text(
                            '$_symbol${_money((record['get_amount'] as num?) ?? 0)}',
                            style: AppTextStyle.footnote.of(context),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
