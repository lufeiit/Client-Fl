import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/knowledge.dart';
import 'package:fl_clash/views/shop/pay_order_page.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:fl_clash/views/shop/subscribe_page.dart';
import 'package:fl_clash/views/support/auto_toast.dart';
import 'package:fl_clash/views/support/bottom_panel.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/tickets_view.dart';
import 'package:fl_clash/views/unlock.dart';
import 'package:fl_clash/views/user/account_security.dart';
import 'package:fl_clash/views/user/invite.dart';
import 'package:fl_clash/views/user/orders.dart';
import 'package:fl_clash/views/user/traffic.dart';
import 'package:fl_clash/views/user/wallet.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart'
    hide
        TextButton,
        Colors,
        SelectableText,
        Scaffold,
        TextField,
        InputDecoration,
        LinearProgressIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 用户中心（对齐旧二开）：账户卡（签到/退出、流量条、设备与账户安全）
/// + 卡片式菜单网格（流量、订单、工单、邀请、文档、解锁、商店、工具箱）。
class UserCenterView extends ConsumerStatefulWidget {
  const UserCenterView({super.key});

  @override
  ConsumerState<UserCenterView> createState() => _UserCenterViewState();
}

class _UserCenterViewState extends ConsumerState<UserCenterView> {
  Map<String, dynamic>? _subscribe;
  Map<String, dynamic>? _info;
  bool _loading = true;

  String _locale(BuildContext context) =>
      Localizations.localeOf(context).toLanguageTag();

  /// 签到请求在途：按钮立刻转圈，避免点下去半天没有任何反馈。
  bool _checkinBusy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() => _loading = true);
    }
    try {
      final sub = await SiteApi.getSubscribe();
      final info = await SiteApi.userInfo();
      if (!mounted) return;
      setState(() {
        _subscribe = sub;
        _info = info;
        _loading = false;
      });
      // 用户页刷新（含 30 秒轮询）时顺手查一次版本：面板抬了版本就提示。
      unawaited(
        ref.read(commonActionProvider.notifier).checkUpdateAfterRefresh(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      commonPrint.log('[USER] 加载用户信息失败：$e', logLevel: LogLevel.warning);
    }
  }

  num get _usedTraffic {
    final sub = _subscribe;
    if (sub == null) return 0;
    return ((sub['u'] as num?) ?? 0) + ((sub['d'] as num?) ?? 0);
  }

  num get _totalTraffic => (_subscribe?['transfer_enable'] as num?) ?? 0;

  int get _remainingDays {
    final expired = _subscribe?['expired_at'] as num?;
    if (expired == null || expired <= 0) return -1;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return ((expired - nowSec) / 86400).ceil();
  }

  String get _expireDate {
    final expired = (_subscribe?['expired_at'] as num?)?.toInt() ?? 0;
    if (expired <= 0) return '--';
    return DateTime.fromMillisecondsSinceEpoch(
      expired * 1000,
    ).toString().substring(0, 10);
  }

  String get _planName {
    final plan = _subscribe?['plan'];
    if (plan is Map && plan['name'] is String) return plan['name'] as String;
    return context.appLocalizations.planName;
  }

  String get _email =>
      AuthService.email ?? (_subscribe?['email'] as String?) ?? '--';

  // ============ 流量重置 / 提前开启周期（对齐二开的条件） ============

  num get _remainingTraffic => (_totalTraffic - _usedTraffic).clamp(0, 1 << 62);

  /// 订阅是否已过期（永久订阅 expired_at ≤ 0，不算过期）。
  bool get _isExpired {
    final expired = (_subscribe?['expired_at'] as num?)?.toInt() ?? 0;
    if (expired <= 0) return false;
    return expired * 1000 <= DateTime.now().millisecondsSinceEpoch;
  }

  /// 剩余流量 ≤10% 或已耗尽时显示「流量重置」；订阅已过期不显示。
  bool get _showReset {
    if (_isExpired) return false;
    final total = _totalTraffic;
    if (total <= 0) return false;
    final remaining = _remainingTraffic;
    if (remaining <= 0) return true;
    return remaining / total * 100 <= 10;
  }

  bool get _allowNewPeriod {
    final raw = _info?['allow_new_period'] ?? _info?['allowNewPeriod'];
    if (raw == null) return true;
    final value = raw.toString().toLowerCase();
    return value != '0' && value != 'false';
  }

  bool get _hasPlan => (_subscribe?['plan'] is Map) || _totalTraffic > 0;

  /// 提前开启周期：只要还在订阅期内就显示入口，是否可用在点击时按
  /// 面板开关与剩余自然月校验（面板没开时给出明确提示，而不是把入口藏起来）。
  /// 提前开启周期：与用户前端一致（EZ 的
  /// `allowNewPeriod === '1' && showResetTrafficButton`），
  /// 只有「流量重置」入口出现时（剩余≤10% 或耗尽）才显示。
  bool get _showNewPeriod =>
      _hasPlan && _allowNewPeriod && _showReset && !_isExpired;

  /// 续费套餐：与二开一致，到期前 7 天内出现。
  bool get _showRenew {
    final expired = _subscribe?['expired_at'] as num?;
    if (expired == null || expired <= 0) return false;
    final days = _remainingDays;
    return days > 0 && days <= 7;
  }

  int? get _planId {
    final plan = _subscribe?['plan'];
    if (plan is Map) return (plan['id'] as num?)?.toInt();
    return (_subscribe?['plan_id'] as num?)?.toInt();
  }

  int get _resetRemainingDays {
    final raw = _info?['reset_day'];
    if (raw is num) return raw.toInt();
    return _remainingDays;
  }

  int get _minResetDays {
    final raw = _info?['reset_traffic_min_remaining_days'];
    return raw is num && raw > 0 ? raw.toInt() : 5;
  }

  int get _remainingPeriodMonths {
    final raw = _info?['new_period_remaining_months'];
    if (raw is num && raw > 0) return raw.toInt();
    final expired = _subscribe?['expired_at'] as num?;
    if (expired == null || expired <= 0) return 0;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return ((expired - nowSec) / 86400 / 30).floor();
  }

  int get _minPeriodMonths {
    final raw = _info?['new_period_min_remaining_months'];
    return raw is num && raw > 0 ? raw.toInt() : 2;
  }

  /// 流量重置：确认（3 秒冷却）→ 创建重置包订单 → 支付面板。
  Future<void> _resetTraffic() async {
    final l10n = context.appLocalizations;
    final plan = _subscribe?['plan'];
    final price = plan is Map ? plan['reset_price'] : null;
    final planId = _planId;
    if (price is! num || price <= 0) {
      showTipDialog(context, l10n.trafficResetUnsupported);
      return;
    }
    if (planId == null) {
      showTipDialog(context, l10n.noResettablePlan);
      return;
    }
    final ok = await dialogs.showCommonDialog<bool>(
      context: context,
      child: _ResetTrafficDialog(
        subscriptionDays: _remainingDays,
        resetDays: _resetRemainingDays,
        minDays: _minResetDays,
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final order = await SiteApi.createOrder(
        planId: planId,
        period: 'reset_price',
      );
      final tradeNo = order['trade_no']?.toString() ?? '';
      if (tradeNo.isEmpty) {
        throw Exception(l10n.orderCreateFailed);
      }
      if (!mounted) return;
      final paid = await showPayOrderPage(
        context,
        tradeNo: tradeNo,
        title: l10n.trafficReset,
      );
      if (paid == true && mounted) {
        await _load();
      }
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  /// 提前开启周期：确认后扣除一个自然月并重置流量。
  Future<void> _startNewPeriod() async {
    final l10n = context.appLocalizations;
    if (!_allowNewPeriod) {
      await dialogs.showAlert(
        title: PromptTexts.text(
          'traffic.extendTitle',
          l10n.activatePeriodAhead,
          locale: _locale(context),
        ),
        message: TextSpan(
          text: PromptTexts.text(
            'traffic.extendNotAllowed',
            l10n.earlyRenewErrNotAllow,
            locale: _locale(context),
          ),
        ),
      );
      return;
    }
    final months = _remainingPeriodMonths;
    final minMonths = _minPeriodMonths;
    final ok = await _showNewPeriodDialog(
      months: months,
      minMonths: minMonths,
      canUse: months >= minMonths,
    );
    if (ok != true || !mounted) return;
    try {
      await SiteApi.newPeriod();
      if (!mounted) return;
      showTipDialog(
        context,
        PromptTexts.text(
          'traffic.extendDone',
          l10n.earlyRenewSuccess,
          locale: _locale(context),
        ),
      );
      unawaited(
        ref
            .read(profilesActionProvider.notifier)
            .updateProfiles()
            .catchError((_) {}),
      );
      await _load();
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    }
  }

  /// 提前开启周期确认：宽弹窗（与订单详情同一宽度），文案分两段。
  Future<bool?> _showNewPeriodDialog({
    required int months,
    required int minMonths,
    required bool canUse,
  }) {
    final l10n = context.appLocalizations;
    return dialogs.showCommonDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialogContext) {
          final colorScheme = dialogContext.colorScheme;
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: PanelCard(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        PromptTexts.text(
                          'traffic.extendTitle',
                          l10n.activatePeriodAhead,
                        ),
                        style: AppTextStyle.title3.of(
                          dialogContext,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: PromptTexts.text(
                                'traffic.extendIntro',
                                l10n.earlyRenewDescNewPart1,
                                locale: _locale(context),
                              ),
                            ),
                            TextSpan(
                              text: PromptTexts.text(
                                'traffic.extendNotice',
                                l10n.earlyRenewDescNewPart2,
                                locale: _locale(context),
                              ),
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(
                              text: PromptTexts.text(
                                'traffic.extendItem1',
                                l10n.earlyRenewDescNewPart3,
                                locale: _locale(context),
                              ),
                            ),
                          ],
                        ),
                        style: AppTextStyle.callout
                            .of(dialogContext)
                            .copyWith(
                              color: colorScheme.onSurface,
                              height: 1.7,
                            ),
                      ),
                      const SizedBox(height: 14),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (canUse) ...[
                              TextSpan(
                                text: PromptTexts.text(
                                  'traffic.extendHint',
                                  l10n.earlyRenewHintNew(months),
                                  locale: _locale(context),
                                  args: {'months': '$months'},
                                ),
                              ),
                              TextSpan(
                                text: PromptTexts.text(
                                  'traffic.extendAction',
                                  l10n.earlyRenewActionAllow,
                                  locale: _locale(context),
                                ),
                                style: TextStyle(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ] else
                              TextSpan(
                                text: l10n.earlyRenewBlocked(minMonths),
                                style: TextStyle(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        style: AppTextStyle.callout
                            .of(dialogContext)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _PillButton(
                            label: l10n.noticeCancel,
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(false),
                          ),
                          const SizedBox(width: 10),
                          if (canUse)
                            _PillButton(
                              label: l10n.earlyRenewConfirm,
                              filled: true,
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(true),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _price(num? cents) {
    if (cents == null || cents <= 0) {
      return context.appLocalizations.planFree;
    }
    final price = cents / 100;
    final digits = price == price.roundToDouble() ? 0 : 2;
    return '¥${price.toStringAsFixed(digits)}';
  }

  List<(String, String, num)> _planPeriods(Map plan) {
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

  Future<void> _renewPlan() async {
    final plan = _subscribe?['plan'];
    if (plan is! Map) return;
    final periods = _planPeriods(plan);
    if (periods.isEmpty) {
      showTipDialog(context, context.appLocalizations.notOpen);
      return;
    }
    await showSubscribePage(
      context,
      plan: Map<String, dynamic>.from(plan),
      periods: periods,
      fmtPrice: _price,
      initialPeriod: periods.first.$1,
    );
  }

  /// 操作按钮：宽屏一行排开，窄屏两列；条件不满足的按钮不出现。
  Widget _actionButtons(BuildContext context) {
    final l10n = context.appLocalizations;
    final buttons = <Widget>[
      _PillButton(
        label: l10n.deviceManagement,
        glyph: AppGlyphs.devices,
        expand: true,
        onPressed: () => unawaited(_showDevices()),
      ),
      _PillButton(
        label: l10n.accountSecurity,
        glyph: AppGlyphs.lock,
        expand: true,
        onPressed: () => unawaited(showAccountSecurityPanel(context)),
      ),
      if (_showRenew)
        _PillButton(
          label: l10n.renewPackage,
          glyph: AppGlyphs.clock,
          expand: true,
          onPressed: () => unawaited(_renewPlan()),
        ),
      if (_showReset)
        _PillButton(
          label: l10n.trafficReset,
          glyph: AppGlyphs.reset,
          filled: true,
          expand: true,
          onPressed: () => unawaited(_resetTraffic()),
        ),
      if (_showNewPeriod)
        _PillButton(
          label: PromptTexts.text(
            'traffic.extendTitle',
            l10n.activatePeriodAhead,
          ),
          glyph: AppGlyphs.sync,
          expand: true,
          onPressed: () => unawaited(_startNewPeriod()),
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final oneRow = constraints.maxWidth >= 560 || buttons.length <= 2;
        if (oneRow) {
          return Row(
            children: [
              for (final (index, button) in buttons.indexed) ...[
                if (index > 0) const SizedBox(width: 10),
                Expanded(child: button),
              ],
            ],
          );
        }
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final button in buttons) SizedBox(width: width, child: button),
          ],
        );
      },
    );
  }

  Future<void> _checkinStandard() async {
    await _checkin(type: 1);
  }

  Future<void> _checkinLucky() async {
    final raw = await dialogs.showCommonDialog<String>(
      context: context,
      child: const _LuckyCheckinDialog(),
    );
    if (raw == null || raw.isEmpty || !mounted) return;
    await _checkin(type: 2, input: raw);
  }

  Future<void> _checkin({required int type, String? input}) async {
    if (_checkinBusy) return;
    setState(() => _checkinBusy = true);
    try {
      final res = await SiteApi.checkin(type: type, input: input);
      if (!mounted) return;
      final message =
          (res['message'] as String?) ??
          context.appLocalizations.checkinSuccess;
      final traffic = res['traffic'];
      // 普通签到用站点下发的模板（含 `{traffic}` 占位符）并填入实际恢复量；
      // 幸运签到有「扣除」语义，模板的「恢复」不适用，直接用面板返回的文案。
      final text = type == 1 && traffic is num
          ? PromptTexts.text(
              'checkin.success',
              message,
              args: {'traffic': _fmtTrafficBytes(traffic)},
            )
          : message;
      showTipDialog(context, text);
      // 提示一出现就并行刷新数字，不再等整页接口跑完才收起转圈。
      unawaited(_load());
    } catch (e) {
      if (!mounted) return;
      showTipDialog(
        context,
        userFacingErrorMessage(e, context.appLocalizations),
      );
    } finally {
      if (mounted) {
        setState(() => _checkinBusy = false);
      }
    }
  }

  Future<void> _logout() async {
    final confirmed = await dialogs.showMessage(
      message: TextSpan(text: context.appLocalizations.logoutDeleteConfig),
      title: context.appLocalizations.logoutAccount,
      confirmText: context.appLocalizations.logout,
    );
    if (confirmed != true) return;
    for (final profile in ref.read(profilesProvider)) {
      if (profile.panelEmail.isNotEmpty) {
        await ref
            .read(profilesActionProvider.notifier)
            .deleteProfile(profile.id);
      }
    }
    await AuthService.logout();
  }

  Future<void> _showDevices() async {
    final data = await SiteApi.deviceBindings();
    if (!mounted || data == null) return;
    final devices =
        (data['devices'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];
    final remaining = (data['remaining_unbind'] as num?)?.toInt() ?? 0;
    final limit = (data['device_limit'] as num?)?.toInt() ?? 0;
    if (!mounted) return;
    await showBottomPanel<void>(
      context,
      _DeviceManageSheet(
        devices: devices,
        limit: limit,
        remainingUnbind: remaining,
      ),
      maxWidth: 640,
    );
  }

  String _bytes(num value) {
    if (value <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = value.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return '${size.toStringAsFixed(size >= 100 ? 0 : 1)} ${units[unit]}';
  }

  void _toPage(PageLabel label) {
    ref.read(currentPageLabelProvider.notifier).toPage(label);
  }

  /// 顺序与旧二开一致：订单 → 流量 → 工单 → 官网 → 群组 → 钱包 → 邀请 →
  /// 文档 → 解锁 → 商城 → 工具箱 → 检查更新。
  List<_MenuEntry> get _menuItems {
    final l10n = context.appLocalizations;
    return [
      _MenuEntry(
        AppGlyphs.logs,
        l10n.orderRecords,
        l10n.orderRecordsDesc,
        () => unawaited(showOrdersPage(context)),
      ),
      _MenuEntry(
        AppGlyphs.dataUsage,
        l10n.trafficDetails,
        l10n.trafficDetailsDesc,
        () => unawaited(showTrafficPage(context)),
      ),
      _MenuEntry(
        AppGlyphs.compose,
        l10n.myTickets,
        l10n.myTicketsDesc,
        () => unawaited(showTicketsPage(context)),
      ),
      _MenuEntry(
        AppGlyphs.language,
        l10n.officialWebsite,
        l10n.officialWebsiteDesc,
        _openWebsite,
      ),
      _MenuEntry(
        AppGlyphs.compose,
        l10n.joinGroup,
        l10n.joinGroupDesc,
        () => unawaited(_openJoinGroup()),
      ),
      _MenuEntry(
        AppGlyphs.resources,
        l10n.myWallet,
        l10n.myWalletDesc,
        () => unawaited(showWalletPage(context)),
      ),
      _MenuEntry(
        AppGlyphs.star,
        l10n.inviteManage,
        l10n.inviteManageDesc,
        () => unawaited(showInvitePage(context)),
      ),
      _MenuEntry(
        AppGlyphs.rules,
        l10n.userKnowledge,
        l10n.knowledgeDesc,
        () => unawaited(showKnowledgePage(context)),
      ),
      _MenuEntry(
        AppGlyphs.verified,
        l10n.userUnlock,
        l10n.unlockDesc,
        () => unawaited(showUnlockPage(context)),
      ),
      _MenuEntry(
        AppGlyphs.wrench,
        l10n.toolbox,
        l10n.toolboxDesc,
        () => _toPage(PageLabel.tools),
      ),
      _MenuEntry(
        AppGlyphs.sync,
        l10n.checkUpdate,
        l10n.checkUpdateDesc,
        () => unawaited(_checkUpdate()),
      ),
    ];
  }

  /// 官网：优先面板 guest/comm/config 的 app_url，其次远程配置 website，
  /// 再按 API 地址推导站点根；打开时换成一次性快速登录链接。
  Future<void> _openWebsite() async {
    final l10n = context.appLocalizations;
    String? url;
    try {
      final config = await SiteApi.guestConfig();
      final appUrl = config?['app_url']?.toString() ?? '';
      if (appUrl.isNotEmpty) url = appUrl;
    } catch (_) {}
    if (url == null || url.isEmpty) {
      final remote = currentSite.website;
      if (remote != null && remote.isNotEmpty) url = remote;
    }
    if (url == null || url.isEmpty) {
      for (final base in currentSite.effectiveApiSites) {
        var root = base.trim();
        if (root.endsWith('/')) {
          root = root.substring(0, root.length - 1);
        }
        final idx = root.lastIndexOf('/');
        if (idx > root.indexOf('://') + 2) {
          root = root.substring(0, idx);
        }
        if (root.isNotEmpty) {
          url = root;
          break;
        }
      }
    }
    if (url == null || url.isEmpty) {
      if (mounted) {
        await dialogs.showAlert(
          title: l10n.officialWebsite,
          message: TextSpan(text: l10n.websiteFromNotice),
        );
      }
      return;
    }
    var openUrl = url;
    try {
      final quick = await SiteApi.quickLoginUrl();
      if (quick != null && quick.isNotEmpty) openUrl = quick;
    } catch (_) {}
    if (!mounted) return;
    unawaited(launchUrl(Uri.parse(openUrl)));
  }

  /// 加入群组（对齐二开）：已绑定 Telegram 可解绑；未绑定则给出绑定步骤、
  /// `/bind 邮箱 验证码` 指令与「绑定机器人 / 加入群组」两个入口。
  Future<void> _openJoinGroup() async {
    final l10n = context.appLocalizations;
    final tgId = (_info?['telegram_id'] as num?)?.toInt() ?? 0;
    if (tgId > 0) {
      final unbind = await dialogs.showMessage(
        title: l10n.tgBoundTitle,
        message: TextSpan(text: l10n.tgBoundBody(tgId)),
        confirmText: l10n.tgUnbind,
      );
      if (unbind != true || !mounted) return;
      try {
        await SiteApi.unbindTelegram();
        if (!mounted) return;
        showTipDialog(context, l10n.tgUnbindSuccess);
        await _load();
      } catch (e) {
        if (mounted) {
          showTipDialog(context, userFacingErrorMessage(e, l10n));
        }
      }
      return;
    }

    String? botUsername;
    String? groupLink;
    try {
      final results = await Future.wait<Object?>([
        SiteApi.getBotInfo().catchError((_) => null),
        SiteApi.commConfig().catchError((_) => <String, dynamic>{}),
      ]);
      botUsername = results[0] as String?;
      final config = results[1] as Map<String, dynamic>?;
      groupLink = (config?['telegram_discuss_link'] as String?)?.trim();
    } catch (_) {}
    if (!mounted) return;

    final hasBot = botUsername != null && botUsername.isNotEmpty;
    final hasGroup = groupLink != null && groupLink.isNotEmpty;
    final email = (_info?['email'] as String?)?.trim() ?? '';
    final bindCommand = hasBot
        ? '/bind ${email.isEmpty ? '<邮箱>' : email} <验证码>'
        : null;

    final action = await dialogs.showCommonDialog<String>(
      context: context,
      child: Builder(
        builder: (dialogContext) {
          final colorScheme = dialogContext.colorScheme;
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: PanelCard(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.tgJoinGroup,
                        style: AppTextStyle.title3.of(
                          dialogContext,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        hasBot
                            ? l10n.tgBindSteps(botUsername!)
                            : l10n.tgNotBound,
                        style: AppTextStyle.callout
                            .of(dialogContext)
                            .copyWith(
                              color: colorScheme.onSurfaceVariant,
                              height: 1.6,
                            ),
                      ),
                      if (bindCommand != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  bindCommand,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    // 这个弹窗里没有 Material 祖先，不显式关掉会画出
                                    // 黄色双下划线（Flutter 的 fallback 提示）。
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () async {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text: bindCommand.replaceAll(
                                        ' <验证码>',
                                        ' ',
                                      ),
                                    ),
                                  );
                                  if (dialogContext.mounted) {
                                    showTipDialog(
                                      dialogContext,
                                      l10n.tgCopyCmdDone,
                                    );
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: GlyphIcon(
                                    AppGlyphs.copy,
                                    size: 16,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SheetActionButton(
                            label: l10n.tgBindGetVerify,
                            filled: false,
                            onPressed: () async {
                              try {
                                await SiteApi.applyBindVerify();
                                if (dialogContext.mounted) {
                                  showTipDialog(
                                    dialogContext,
                                    l10n.tgBindVerifySent,
                                  );
                                }
                              } catch (e) {
                                if (dialogContext.mounted) {
                                  showTipDialog(
                                    dialogContext,
                                    userFacingErrorMessage(e, l10n),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                      ],
                      if (hasBot || hasGroup) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            if (hasBot)
                              Expanded(
                                child: _JoinGroupButton(
                                  label: l10n.tgBindBot(botUsername!),
                                  glyph: AppGlyphs.sparkle,
                                  filled: false,
                                  onTap: () =>
                                      Navigator.of(dialogContext).pop('bot'),
                                ),
                              ),
                            if (hasBot && hasGroup) const SizedBox(width: 10),
                            if (hasGroup)
                              Expanded(
                                child: _JoinGroupButton(
                                  label: l10n.tgJoinGroupBtn,
                                  glyph: AppGlyphs.compose,
                                  onTap: () =>
                                      Navigator.of(dialogContext).pop('group'),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: SheetActionButton(
                          label: l10n.commonClose,
                          filled: false,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'bot' && hasBot) {
      unawaited(launchUrl(Uri.parse('https://t.me/$botUsername')));
    } else if (action == 'group' && hasGroup) {
      unawaited(launchUrl(Uri.parse(groupLink)));
    }
  }

  Future<void> _checkUpdate() async {
    try {
      final res = await request.checkForUpdate();
      if (!mounted) return;
      await ref
          .read(commonActionProvider.notifier)
          .checkUpdateResultHandle(data: res, isUser: true);
    } catch (e) {
      if (!mounted) return;
      showTipDialog(
        context,
        userFacingErrorMessage(e, context.appLocalizations),
      );
    }
  }

  Widget _accountCard(BuildContext context, {required bool narrow}) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final total = _totalTraffic;
    final used = _usedTraffic;
    final percent = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
    final days = _remainingDays;

    final account = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _email,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.callout
              .of(context)
              .copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          days < 0 ? _planName : '$_planName · ${l10n.remainingDays} $days',
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.primary),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _PillButton(
          label: l10n.dashboardCheckin,
          busy: _checkinBusy,
          onPressed: () => unawaited(_checkinStandard()),
        ),
        _PillButton(
          label: l10n.luckyCheckin,
          busy: _checkinBusy,
          onPressed: () => unawaited(_checkinLucky()),
        ),
        _PillButton(
          label: l10n.logout,
          foreground: colorScheme.error,
          borderColor: colorScheme.error.withValues(alpha: 0.5),
          onPressed: () => unawaited(_logout()),
        ),
      ],
    );

    return PanelCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (narrow) ...[
            account,
            const SizedBox(height: 10),
            actions,
          ] else
            Row(
              children: [
                Expanded(child: account),
                actions,
              ],
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                '${_bytes(used)} / ${_bytes(total)}',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              Text(
                l10n.expiresOn(_expireDate),
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 6,
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
          ),
          const SizedBox(height: 12),
          _actionButtons(context),
        ],
      ),
    );
  }

  Widget _menuGrid(BuildContext context) {
    final items = _menuItems;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 900
            ? 6
            : width >= 700
            ? 5
            : width >= 600
            ? 4
            : width >= 300
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: columns == 1 ? 64 : 96,
          ),
          itemCount: items.length,
          itemBuilder: (_, index) => _MenuTile(entry: items[index]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    if (_loading && _subscribe == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      title: l10n.userCenter,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sync,
          tooltip: l10n.update,
          isLoading: _loading,
          onPressed: () => unawaited(_load()),
        ),
      ],
      body: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 560;
          return SingleChildScrollView(
            // 与「工具箱 → 主题」等全屏页一致：内容贴 bar 下、左右 20、不限宽。
            padding: EdgeInsets.fromLTRB(
              20,
              context.appBarInset,
              20,
              32 + context.bottomInset,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _accountCard(context, narrow: narrow),
                    const SizedBox(height: 16),
                    _menuGrid(context),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 面板签到接口返回的字节数（正数=恢复，负数=扣除），格式化成人读文本。
String _fmtTrafficBytes(num bytes) {
  if (bytes == 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = bytes.abs().toDouble();
  var index = 0;
  while (size >= 1024 && index < units.length - 1) {
    size /= 1024;
    index++;
  }
  final text = '${size.toStringAsFixed(size >= 100 ? 0 : 1)} ${units[index]}';
  return bytes < 0 ? '-$text' : text;
}

class _MenuEntry {
  const _MenuEntry(this.glyph, this.title, this.description, this.onTap);

  final Glyph glyph;
  final String title;
  final String description;
  final VoidCallback onTap;
}

/// 菜单卡片：图标 + 标题 + 描述（对齐旧二开的 _MenuTile）。
class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.entry});

  final _MenuEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: entry.onTap,
      child: PanelCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(entry.glyph, size: 24, color: colorScheme.primary),
            const SizedBox(height: 6),
            Text(
              entry.title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
            ),
            if (entry.description.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                entry.description,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 描边胶囊按钮（账户卡的签到/退出与设备/账户安全入口）。
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.onPressed,
    this.glyph,
    this.foreground,
    this.borderColor,
    this.filled = false,
    this.expand = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback onPressed;
  final Glyph? glyph;
  final Color? foreground;
  final Color? borderColor;
  final bool filled;
  final bool expand;

  /// 请求在途：显示小转圈并暂时不可点。
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final color =
        foreground ?? (filled ? colorScheme.onPrimary : colorScheme.onSurface);
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
          const SizedBox(width: 6),
        ] else if (glyph != null) ...[
          GlyphIcon(glyph!, size: 16, color: color),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(fontSize: 12.5, color: color),
          ),
        ),
      ],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : onPressed,
      child: Container(
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: filled ? colorScheme.primary : null,
          borderRadius: BorderRadius.circular(22),
          border: filled
              ? null
              : Border.all(color: borderColor ?? colorScheme.outlineVariant),
        ),
        child: content,
      ),
    );
  }
}

/// 运气签到：输入数值 + MB/GB，校验格式后提交。
class _LuckyCheckinDialog extends StatefulWidget {
  const _LuckyCheckinDialog();

  @override
  State<_LuckyCheckinDialog> createState() => _LuckyCheckinDialogState();
}

class _LuckyCheckinDialogState extends State<_LuckyCheckinDialog> {
  final _controller = TextEditingController(text: '100');
  String _unit = 'MB';
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.appLocalizations;
    final value = _controller.text.trim();
    final amount = double.tryParse(value);
    if (amount == null || amount <= 0) {
      setState(() => _error = l10n.inputFormatError);
      return;
    }
    Navigator.of(context).pop('$value$_unit');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: PanelCard(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.luckyCheckinTitle,
                  style: AppTextStyle.title3.of(context, emphasized: true),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.luckyCheckinDesc,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: '100',
                          isDense: true,
                          errorText: _error,
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    for (final unit in const ['MB', 'GB']) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _unit = unit),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _unit == unit ? colorScheme.primary : null,
                            borderRadius: BorderRadius.circular(20),
                            border: _unit == unit
                                ? null
                                : Border.all(color: colorScheme.outlineVariant),
                          ),
                          child: Text(
                            unit,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _unit == unit
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _PillButton(
                      label: l10n.noticeCancel,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 10),
                    _PillButton(
                      label: l10n.commonStart,
                      filled: true,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 流量重置确认：与网站一致，确认按钮 3 秒冷却；距下次重置太近时不允许。
class _ResetTrafficDialog extends StatefulWidget {
  const _ResetTrafficDialog({
    required this.subscriptionDays,
    required this.resetDays,
    required this.minDays,
  });

  /// 订阅剩余天数：决定是否禁止购买（订阅临期）。
  final int subscriptionDays;

  /// 距下次自动重置天数：仅用于提示，不参与禁用判断。
  final int resetDays;

  final int minDays;

  @override
  State<_ResetTrafficDialog> createState() => _ResetTrafficDialogState();
}

class _ResetTrafficDialogState extends State<_ResetTrafficDialog> {
  String _locale(BuildContext context) =>
      Localizations.localeOf(context).toLanguageTag();

  int _cooldown = 3;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_cooldown > 0) {
        setState(() => _cooldown--);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final tooNear = widget.minDays > 0 &&
        widget.subscriptionDays > 0 &&
        widget.subscriptionDays <= widget.minDays;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 470),
          child: PanelCard(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  PromptTexts.text(
                    'traffic.resetTitle',
                    l10n.resetTrafficTitle,
                  ),
                  style: AppTextStyle.title3.of(context, emphasized: true),
                ),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: PromptTexts.text(
                          'traffic.resetIntro',
                          l10n.resetTrafficDescNewPart1,
                          locale: _locale(context),
                        ),
                        style: TextStyle(color: colorScheme.onSurface),
                      ),
                      TextSpan(
                        text: PromptTexts.text(
                          'traffic.resetNotice',
                          l10n.resetTrafficDescNewPart2,
                          locale: _locale(context),
                        ),
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  style: AppTextStyle.callout.of(context).copyWith(height: 1.7),
                ),
                const SizedBox(height: 12),
                Text.rich(
                  TextSpan(
                    children: [
                      if (tooNear)
                        TextSpan(
                          text: PromptTexts.text(
                            'traffic.resetBlockedExpiry',
                            l10n.resetTrafficTooNear(
                              widget.subscriptionDays,
                              widget.minDays,
                            ),
                            locale: _locale(context),
                            args: {
                              'days': '${widget.subscriptionDays}',
                              'minDays': '${widget.minDays}',
                            },
                          ),
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else
                        TextSpan(
                          text: PromptTexts.text(
                            'traffic.resetAdvice',
                            '${l10n.resetTrafficHintNewPart1}${l10n.resetTrafficHintNewDays(widget.resetDays)}${l10n.resetTrafficHintNewPart2}',
                            locale: _locale(context),
                            args: {'days': '${widget.resetDays}'},
                          ),
                        ),
                    ],
                  ),
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _PillButton(
                      label: l10n.noticeCancel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    const SizedBox(width: 10),
                    if (!tooNear)
                      _PillButton(
                        label: _cooldown > 0
                            ? l10n.resetTrafficCooldown(_cooldown)
                            : PromptTexts.text(
                                'traffic.resetConfirm',
                                l10n.confirm,
                                locale: _locale(context),
                              ),
                        filled: true,
                        onPressed: _cooldown > 0
                            ? () {}
                            : () => Navigator.of(context).pop(true),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 设备管理：底部面板，设备列表 + 解绑，解绑后原地刷新。
class _DeviceManageSheet extends StatefulWidget {
  const _DeviceManageSheet({
    required this.devices,
    required this.limit,
    required this.remainingUnbind,
  });

  final List<Map<String, dynamic>> devices;
  final int limit;
  final int remainingUnbind;

  @override
  State<_DeviceManageSheet> createState() => _DeviceManageSheetState();
}

class _DeviceManageSheetState extends State<_DeviceManageSheet> {
  late List<Map<String, dynamic>> _devices = List.of(widget.devices);
  late int _remaining = widget.remainingUnbind;
  String _unbindingId = '';

  Future<void> _unbind(String deviceId) async {
    if (_unbindingId.isNotEmpty) return;
    final l10n = context.appLocalizations;
    setState(() => _unbindingId = deviceId);
    try {
      await SiteApi.unbindDevice(deviceId);
      if (!mounted) return;
      setState(() {
        _devices.removeWhere(
          (device) => (device['id'] as num?)?.toString() == deviceId,
        );
        if (_remaining > 0) _remaining--;
      });
      showTipDialog(context, l10n.deviceUnbind);
    } catch (e) {
      if (mounted) {
        showTipDialog(context, userFacingErrorMessage(e, l10n));
      }
    } finally {
      if (mounted) setState(() => _unbindingId = '');
    }
  }

  String _fmtTime(Object? ts) {
    final value = ts is num ? ts : num.tryParse(ts?.toString() ?? '');
    if (value == null || value <= 0) return '--';
    final time = DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')}';
  }

  String _deviceTitle(Map<String, dynamic> device) {
    final l10n = context.appLocalizations;
    final name = (device['device_name'] as String?)?.trim() ?? '';
    final os = (device['os_version'] as String?)?.trim() ?? '';
    final model = (device['device_model'] as String?)?.trim() ?? '';
    if (name.isEmpty && os.isEmpty && model.isEmpty) {
      return l10n.unknownDevice;
    }
    final parts = <String>[
      if (name.isNotEmpty) name,
      if (os.isNotEmpty && os != name) os,
      if (model.isNotEmpty && model != name && !os.contains(model)) model,
    ];
    return parts.join(' · ');
  }

  String _deviceMeta(Map<String, dynamic> device) {
    final l10n = context.appLocalizations;
    final bound = l10n.boundAt(_fmtTime(device['bound_at']));
    final version = (device['app_version'] as String?)?.trim() ?? '';
    return version.isEmpty ? bound : '$bound · ${l10n.clientVersion(version)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return BottomPanelScaffold(
      title: l10n.deviceManageTitle,
      showClose: false,
      trailing: Text(
        l10n.deviceBoundCount(_devices.length, widget.limit, _remaining),
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(color: colorScheme.onSurfaceVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  l10n.noBoundDevice,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            )
          else
            for (final device in _devices)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    GlyphIcon(
                      AppGlyphs.devices,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _deviceTitle(device),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.callout.of(context),
                          ),
                          Text(
                            _deviceMeta(device),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _unbindingId.isNotEmpty || _remaining <= 0
                          ? null
                          : () => unawaited(
                              _unbind((device['id'] as num?)?.toString() ?? ''),
                            ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Text(
                          _unbindingId == (device['id'] as num?)?.toString()
                              ? l10n.unbinding
                              : l10n.unbind,
                          style: AppTextStyle.callout
                              .of(context)
                              .copyWith(
                                color: _remaining > 0
                                    ? colorScheme.error
                                    : colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 10),
          Text(
            l10n.deviceLimitHint,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 加入群组弹窗里的操作按钮：图标 + 单行文字，等宽并排不换行。
class _JoinGroupButton extends StatelessWidget {
  const _JoinGroupButton({
    required this.label,
    required this.glyph,
    required this.onTap,
    this.filled = true,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = filled ? colorScheme.onPrimary : colorScheme.onSurface;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: filled ? colorScheme.primary : null,
          borderRadius: BorderRadius.circular(22),
          border: filled ? null : Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(glyph, size: 18, color: foreground),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: AppTextStyle.callout
                    .of(context)
                    .copyWith(color: foreground, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
