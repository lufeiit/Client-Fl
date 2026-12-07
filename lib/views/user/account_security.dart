import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';

import 'package:fl_clash/views/support/bottom_panel.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/views/support/sheet_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

enum SecuritySection { password, email, reset, telegram }

/// 账户安全：底部面板先列出三个选项（改密码 / 改邮箱 / 重置安全），
/// 选中后再打开对应表单，不再把全部表单一次铺开。Telegram 绑定放在最后。
Future<void> showAccountSecurityPanel(BuildContext context) async {
  final l10n = context.appLocalizations;
  final section = await showBottomPanel<SecuritySection>(
    context,
    Builder(
      builder: (panelContext) => BottomPanelScaffold(
        title: l10n.accountSecurityTitle,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SecurityActionTile(
              glyph: AppGlyphs.lock,
              title: l10n.changePassword,
              desc: l10n.changePasswordDesc,
              onTap: () =>
                  Navigator.of(panelContext).pop(SecuritySection.password),
            ),
            _SecurityActionTile(
              glyph: AppGlyphs.send,
              title: l10n.changeEmail,
              desc: l10n.changeEmailDesc,
              onTap: () =>
                  Navigator.of(panelContext).pop(SecuritySection.email),
            ),
            _SecurityActionTile(
              glyph: AppGlyphs.key,
              title: l10n.resetSecurity,
              desc: l10n.resetSecurityMenuDesc,
              onTap: () =>
                  Navigator.of(panelContext).pop(SecuritySection.reset),
            ),
          ],
        ),
      ),
    ),
  );
  if (section == null || !context.mounted) return;
  await showBottomPanel<void>(
    context,
    _AccountSecurityPage(section: section),
    maxWidth: 560,
  );
}

class _SecurityActionTile extends StatelessWidget {
  const _SecurityActionTile({
    required this.glyph,
    required this.title,
    required this.desc,
    required this.onTap,
  });

  final Glyph glyph;
  final String title;
  final String desc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: SurfaceLevel.block.colorOf(colorScheme),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              GlyphIcon(glyph, size: 22, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyle.callout
                          .of(context)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      desc,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GlyphIcon(
                AppGlyphs.chevronForward,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountSecurityPage extends ConsumerStatefulWidget {
  const _AccountSecurityPage({required this.section});

  final SecuritySection section;

  @override
  ConsumerState<_AccountSecurityPage> createState() =>
      _AccountSecurityPageState();
}

class _AccountSecurityPageState extends ConsumerState<_AccountSecurityPage>
    with InlineNoticeMixin<_AccountSecurityPage> {
  final _oldPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _newEmail = TextEditingController();
  final _emailCode = TextEditingController();
  final _resetPassword = TextEditingController();

  bool _savingPassword = false;
  bool _savingEmail = false;
  bool _resetting = false;
  bool _sendingCode = false;
  bool _loadingTelegram = true;
  bool _telegramBusy = false;
  String? _botUsername;
  String? _newSubscribeUrl;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTelegram());
  }

  @override
  void dispose() {
    _oldPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    _newEmail.dispose();
    _emailCode.dispose();
    _resetPassword.dispose();
    super.dispose();
  }

  Future<void> _loadTelegram() async {
    final username = await SiteApi.getBotInfo();
    if (!mounted) return;
    setState(() {
      _botUsername = username;
      _loadingTelegram = false;
    });
  }

  Future<void> _logoutWithNotice(String message) async {
    showNotice(message);
    // 面板在改密码/改邮箱/重置后会让所有会话失效，本地必须同步退出，
    // 否则后续请求会连续 401。
    for (final profile in ref.read(profilesProvider)) {
      if (profile.panelEmail.isNotEmpty) {
        await ref
            .read(profilesActionProvider.notifier)
            .deleteProfile(profile.id);
      }
    }
    await AuthService.logout();
  }

  Future<void> _changePassword() async {
    final l10n = context.appLocalizations;
    final oldPassword = _oldPassword.text;
    final newPassword = _newPassword.text;
    if (oldPassword.isEmpty || newPassword.isEmpty) {
      showNotice(l10n.enterPassword);
      return;
    }
    if (newPassword.length < 8) {
      showNotice(l10n.newPasswordLabel);
      return;
    }
    if (newPassword != _confirmPassword.text) {
      showNotice(l10n.passwordMismatch);
      return;
    }
    setState(() => _savingPassword = true);
    try {
      await SiteApi.changePassword(
        oldPassword: oldPassword,
        newPassword: newPassword,
      );
      if (!mounted) return;
      await _logoutWithNotice(l10n.changePasswordDesc);
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingPassword = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _sendCode() async {
    final l10n = context.appLocalizations;
    final email = _newEmail.text.trim();
    if (!email.contains('@')) {
      showNotice(l10n.invalidEmail);
      return;
    }
    setState(() => _sendingCode = true);
    try {
      await SiteApi.sendEmailCode(email);
      if (!mounted) return;
      setState(() => _sendingCode = false);
      showNotice(l10n.tgBindVerifySent);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sendingCode = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _changeEmail() async {
    final l10n = context.appLocalizations;
    final email = _newEmail.text.trim();
    final code = _emailCode.text.trim();
    if (!email.contains('@')) {
      showNotice(l10n.invalidEmail);
      return;
    }
    if (code.isEmpty) {
      showNotice(l10n.emailCodeRequired);
      return;
    }
    setState(() => _savingEmail = true);
    try {
      await SiteApi.changeEmail(newEmail: email, emailCode: code);
      if (!mounted) return;
      await _logoutWithNotice(l10n.emailChangedRelogin);
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingEmail = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _resetSecurity() async {
    final l10n = context.appLocalizations;
    final password = _resetPassword.text;
    if (password.length < 8) {
      showNotice(l10n.newPasswordLabel);
      return;
    }
    final confirmed = await dialogs.showMessage(
      message: TextSpan(
        text: [
          l10n.resetSecurityDesc1,
          l10n.resetSecurityDesc2,
          l10n.resetSecurityDesc3,
          l10n.resetSecurityDesc4,
        ].join('\n'),
      ),
      title: l10n.resetSecurityConfirm,
      confirmText: l10n.resetSecurityConfirm,
      destructive: true,
    );
    if (confirmed != true) return;
    setState(() => _resetting = true);
    try {
      final url = await SiteApi.resetSecurity(newPassword: password);
      if (!mounted) return;
      setState(() {
        _resetting = false;
        _newSubscribeUrl = url;
      });
      showNotice(l10n.resetSecuritySuccess);
      await Clipboard.setData(ClipboardData(text: url));
      for (final profile in ref.read(profilesProvider)) {
        if (profile.panelEmail.isNotEmpty) {
          await ref
              .read(profilesActionProvider.notifier)
              .deleteProfile(profile.id);
        }
      }
      await AuthService.logout();
    } catch (e) {
      if (!mounted) return;
      setState(() => _resetting = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _getBindCode() async {
    final l10n = context.appLocalizations;
    setState(() => _telegramBusy = true);
    try {
      await SiteApi.applyBindVerify();
      if (!mounted) return;
      setState(() => _telegramBusy = false);
      showNotice(l10n.tgBindVerifySent);
    } catch (e) {
      if (!mounted) return;
      setState(() => _telegramBusy = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _unbindTelegram() async {
    final l10n = context.appLocalizations;
    setState(() => _telegramBusy = true);
    try {
      await SiteApi.unbindTelegram();
      if (!mounted) return;
      setState(() => _telegramBusy = false);
      showNotice(l10n.tgUnbindSuccess);
    } catch (e) {
      if (!mounted) return;
      setState(() => _telegramBusy = false);
      showNotice(userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> _openBot() async {
    final username = _botUsername;
    if (username == null || username.isEmpty) return;
    final uri = Uri.tryParse('https://t.me/$username');
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _section({
    required Glyph glyph,
    required String title,
    required String desc,
    required List<Widget> children,
  }) {
    return PanelCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlyphIcon(glyph, size: 20, color: context.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyle.callout.of(context, emphasized: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            desc,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboardType,
        decoration: InputDecoration(hintText: label, isDense: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final section = switch (widget.section) {
      SecuritySection.password => _section(
        glyph: AppGlyphs.lock,
        title: l10n.changePasswordTitle,
        desc: l10n.changePasswordDesc,
        children: [
          _field(_oldPassword, l10n.oldPasswordLabel, obscure: true),
          _field(_newPassword, l10n.newPasswordLabel, obscure: true),
          _field(_confirmPassword, l10n.confirmPasswordLabel, obscure: true),
          SheetActionButton(
            label: l10n.changePassword,
            expand: true,
            onPressed: _savingPassword
                ? null
                : () => unawaited(_changePassword()),
          ),
        ],
      ),
      SecuritySection.email => _section(
        glyph: AppGlyphs.send,
        title: l10n.changeEmailTitle,
        desc: l10n.changeEmailDesc,
        children: [
          _field(
            _newEmail,
            l10n.newEmailLabel,
            keyboardType: TextInputType.emailAddress,
          ),
          Row(
            children: [
              Expanded(
                child: _field(
                  _emailCode,
                  l10n.emailCodeLabel,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              SheetActionButton(
                label: l10n.sendCode,
                filled: false,
                onPressed: _sendingCode ? null : () => unawaited(_sendCode()),
              ),
            ],
          ),
          SheetActionButton(
            label: l10n.changeEmail,
            expand: true,
            onPressed: _savingEmail ? null : () => unawaited(_changeEmail()),
          ),
        ],
      ),
      SecuritySection.reset => _section(
        glyph: AppGlyphs.key,
        title: l10n.resetSecurity,
        desc: l10n.resetSecurityMenuDesc,
        children: [
          _field(_resetPassword, l10n.newPasswordLabel, obscure: true),
          SheetActionButton(
            label: l10n.resetSecurityConfirm,
            expand: true,
            onPressed: _resetting ? null : () => unawaited(_resetSecurity()),
          ),
          if (_newSubscribeUrl != null) ...[
            const SizedBox(height: 10),
            SelectableText(
              _newSubscribeUrl!,
              style: AppTextStyle.footnote.of(context),
            ),
            const SizedBox(height: 6),
            SheetActionButton(
              label: l10n.copy,
              filled: false,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _newSubscribeUrl!));
                showNotice(l10n.copied);
              },
            ),
          ],
        ],
      ),
      SecuritySection.telegram => _section(
        glyph: AppGlyphs.compose,
        title: l10n.bind,
        desc: _loadingTelegram
            ? ''
            : (_botUsername == null
                  ? l10n.cannotConnectServer
                  : l10n.tgBindSteps(_botUsername!)),
        children: [
          if (_botUsername != null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SheetActionButton(
                  label: l10n.tgBindBot(_botUsername!),
                  onPressed: () => unawaited(_openBot()),
                ),
                SheetActionButton(
                  label: l10n.tgBindGetVerify,
                  onPressed: _telegramBusy
                      ? null
                      : () => unawaited(_getBindCode()),
                ),
                SheetActionButton(
                  label: l10n.tgUnbind,
                  filled: false,
                  onPressed: _telegramBusy
                      ? null
                      : () => unawaited(_unbindTelegram()),
                ),
              ],
            ),
        ],
      ),
    };
    return BottomPanelScaffold(
      title: switch (widget.section) {
        SecuritySection.password => l10n.changePasswordTitle,
        SecuritySection.email => l10n.changeEmailTitle,
        SecuritySection.reset => l10n.resetSecurity,
        SecuritySection.telegram => l10n.bind,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [buildNotice(context), section],
      ),
    );
  }
}
