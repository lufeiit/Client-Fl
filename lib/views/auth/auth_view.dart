import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/panel_notices.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/panel_actions.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart'
    hide
        TextField,
        InputDecoration,
        InputBorder,
        FilledButton,
        OutlinedButton,
        TextButton,
        IconButton,
        ButtonStyle,
        PopupMenuItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

/// 登录墙：登录 / 注册 / 忘记密码。
///
/// 业务与交互对齐旧二开（含访客配置：验证码开关、邀请码是否必填、邮箱后缀
/// 白名单、密码最小长度）；控件用 prism 自绘版本，因为这里不在 Material 树里。
class AuthView extends ConsumerStatefulWidget {
  const AuthView({super.key});

  @override
  ConsumerState<AuthView> createState() => _AuthViewState();
}

enum _AuthPage { login, register, forget }

class _AuthViewState extends ConsumerState<AuthView> {
  _AuthPage _page = _AuthPage.login;

  // 登录
  final _loginEmail = TextEditingController(text: AuthService.email ?? '');
  final _loginPassword = TextEditingController();
  final _loginPasswordFocus = FocusNode();
  bool _loginObscure = true;

  // 注册
  final _regUser = TextEditingController();
  final _regPassword = TextEditingController();
  final _regConfirm = TextEditingController();
  final _regInvite = TextEditingController();
  final _regCode = TextEditingController();
  bool _regObscure = true;
  bool _regConfirmObscure = true;
  String _regSuffix = 'qq.com';
  int _regCodeCountdown = 0;
  bool _regNeedCode = true;
  bool _regInviteForce = true;
  int _passwordMinLength = 8;
  List<String> _regSuffixes = [
    'qq.com',
    '163.com',
    'gmail.com',
    'outlook.com',
    'foxmail.com',
    'icloud.com',
  ];

  // 忘记密码
  final _fgEmail = TextEditingController();
  final _fgCode = TextEditingController();
  final _fgPassword = TextEditingController();
  final _fgConfirm = TextEditingController();
  bool _fgObscure = true;
  bool _fgConfirmObscure = true;
  int _codeCountdown = 0;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadGuestConfig();
  }

  @override
  void dispose() {
    _loginEmail.dispose();
    _loginPassword.dispose();
    _loginPasswordFocus.dispose();
    _regUser.dispose();
    _regPassword.dispose();
    _regConfirm.dispose();
    _regInvite.dispose();
    _regCode.dispose();
    _fgEmail.dispose();
    _fgCode.dispose();
    _fgPassword.dispose();
    _fgConfirm.dispose();
    super.dispose();
  }

  /// 拉取网站访客配置：是否需要邮箱验证码 / 邀请码是否必填 / 邮箱后缀白名单 /
  /// 密码最小长度。面板后台改规则后，重新进入页面即可生效。
  Future<void> _loadGuestConfig() async {
    Map<String, dynamic>? config;
    for (var i = 0; i < 5; i++) {
      config = await SiteApi.guestConfig();
      if (config != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (config == null || !mounted) return;
    final needCode = config['is_email_verify'] == 1;
    final inviteForce = config['is_invite_force'] == 1;
    final whitelist = config['email_whitelist_suffix'];
    final pwdMin = config['password_min_length'];
    final pwdMinLen = pwdMin is num && pwdMin > 0 ? pwdMin.toInt() : 8;
    setState(() {
      _regNeedCode = needCode;
      _regInviteForce = inviteForce;
      _passwordMinLength = pwdMinLen;
      if (whitelist is List && whitelist.isNotEmpty) {
        final list = whitelist.whereType<String>().toList();
        if (list.isNotEmpty) {
          _regSuffixes = list;
          if (!list.contains(_regSuffix)) {
            _regSuffix = list.first;
          }
        }
      }
    });
  }

  void _showTip(String message) {
    if (!mounted) return;
    dialogs.showBanner(message);
  }

  /// 验证码发送成功提示（提示检查垃圾邮件）。
  void _showCodeSentTip() {
    _showTip(context.appLocalizations.tipCodeSent);
  }

  static String _cleanError(Object error) {
    var text = error.toString();
    final idx = text.indexOf(': ');
    if (idx != -1 && idx < 30) {
      text = text.substring(idx + 2);
    }
    return text;
  }

  void _switchPage(_AuthPage page) {
    setState(() => _page = page);
    // 每次进注册/忘记密码页都重读访客规则，管理员改完后台无需重启。
    if (page == _AuthPage.register || page == _AuthPage.forget) {
      unawaited(_loadGuestConfig());
    }
  }

  void _startCountdown() {
    Future.doWhile(() async {
      if (!mounted) return false;
      if (_regCodeCountdown > 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted) return false;
        setState(() => _regCodeCountdown--);
        return _regCodeCountdown > 0;
      }
      if (_codeCountdown > 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted) return false;
        setState(() => _codeCountdown--);
        return _codeCountdown > 0;
      }
      return false;
    });
  }

  Future<void> _handleLogin() async {
    final email = _loginEmail.text.trim();
    final password = _loginPassword.text;
    if (email.isEmpty || password.isEmpty) {
      _showTip(context.appLocalizations.tipInputEmailPassword);
      return;
    }
    setState(() => _busy = true);
    try {
      final (authData, _, expiresAt) = await SiteApi.login(
        email: email,
        password: password,
      );
      // 先建订阅再落登录态：AuthService.save 会触发登录墙切页，
      // 切页后本 widget 已卸载，再用 ref 会抛「unmounted」。
      final label = currentSite.displayName(Localizations.localeOf(context));
      final siteConfigs = currentSite.effectiveApiSites;
      try {
        await ref
            .read(profilesActionProvider.notifier)
            .upsertPanelProfile(
              email: email,
              password: password,
              siteConfigs: siteConfigs,
              label: label,
            );
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
      } catch (e) {
        commonPrint.log(
          '[PROFILE] 登录后订阅初始化失败（不阻断登录）：$e',
          logLevel: LogLevel.warning,
        );
      }
      await AuthService.save(
        email: email,
        authData: authData,
        expiresAt: expiresAt,
      );
      // 登录前拉到的公告是空列表（未登录直接返回 const []），这里强制重取。
      ref.invalidate(panelNoticesProvider);
    } catch (e) {
      _showTip(_cleanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSendRegCode() async {
    final user = _regUser.text.trim();
    if (user.isEmpty) {
      _showTip(context.appLocalizations.tipEmailUsername);
      return;
    }
    setState(() => _busy = true);
    try {
      await SiteApi.sendEmailCode('$user@$_regSuffix', isForget: false);
      _showCodeSentTip();
      _regCodeCountdown = 60;
      _startCountdown();
    } catch (e) {
      _showTip(_cleanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleRegister() async {
    final user = _regUser.text.trim();
    final email = '$user@$_regSuffix';
    final password = _regPassword.text;
    if (user.isEmpty || password.isEmpty) {
      _showTip(context.appLocalizations.tipEmailUsername);
      return;
    }
    if (password.length < _passwordMinLength) {
      _showTip(context.appLocalizations.tipPasswordMin(_passwordMinLength));
      return;
    }
    if (password != _regConfirm.text) {
      _showTip(context.appLocalizations.tipPasswordMismatch);
      return;
    }
    if (_regNeedCode && _regCode.text.trim().isEmpty) {
      _showTip(context.appLocalizations.tipInputCode);
      return;
    }
    if (_regInviteForce && _regInvite.text.trim().isEmpty) {
      _showTip(context.appLocalizations.tipInputInvite);
      return;
    }
    setState(() => _busy = true);
    try {
      await SiteApi.register(
        email: email,
        password: password,
        inviteCode: _regInvite.text.trim().isEmpty
            ? null
            : _regInvite.text.trim(),
        emailCode: _regCode.text.trim().isEmpty ? null : _regCode.text.trim(),
      );
      _showTip(context.appLocalizations.tipRegisterSuccess);
      _switchPage(_AuthPage.login);
    } catch (e) {
      _showTip(_cleanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSendCode() async {
    final email = _fgEmail.text.trim();
    if (email.isEmpty) {
      _showTip(context.appLocalizations.tipRegEmail);
      return;
    }
    setState(() => _busy = true);
    try {
      await SiteApi.sendEmailCode(email, isForget: true);
      _showCodeSentTip();
      _codeCountdown = 60;
      _startCountdown();
    } catch (e) {
      _showTip(_cleanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleForget() async {
    final email = _fgEmail.text.trim();
    final code = _fgCode.text.trim();
    final password = _fgPassword.text;
    if (email.isEmpty || code.isEmpty || password.isEmpty) {
      _showTip(context.appLocalizations.tipFillComplete);
      return;
    }
    if (password.length < _passwordMinLength) {
      _showTip(context.appLocalizations.tipNewPasswordMin(_passwordMinLength));
      return;
    }
    if (password != _fgConfirm.text) {
      _showTip(context.appLocalizations.tipPasswordMismatch);
      return;
    }
    setState(() => _busy = true);
    try {
      await SiteApi.forget(email: email, emailCode: code, password: password);
      _showTip(context.appLocalizations.tipPasswordReset);
      _switchPage(_AuthPage.login);
    } catch (e) {
      _showTip(_cleanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ============ 视觉：对齐旧二开 ============

  Color get _mainText => context.colorScheme.onSurface;

  Color get _secondaryText => context.colorScheme.onSurfaceVariant;

  /// 输入框底色：在页面底色上叠一层前景色，浅色出中性灰、深色出中性深灰，
  /// 不会像主题容器色那样带一层暖褐调。
  Color get _inputBg => Color.alphaBlend(
    context.colorScheme.onSurface.withValues(alpha: 0.06),
    context.colorScheme.surface,
  );

  Color get _chipBg => Color.alphaBlend(
    context.colorScheme.onSurface.withValues(alpha: 0.05),
    context.colorScheme.surface,
  );

  Color get _borderColor => context.colorScheme.outlineVariant;

  Widget _logo() {
    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Image.asset(
          'assets/brand/logo.png',
          width: 72,
          height: 72,
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _title(String title, [String? subtitle]) {
    return Column(
      children: [
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _mainText,
            fontSize: 26,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(color: _secondaryText, fontSize: 14),
          ),
        ],
        const SizedBox(height: 28),
      ],
    );
  }

  /// 胶囊输入框：52 高、全圆角、中性底色、左侧图标（同二开）。
  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    bool showEye = false,
    VoidCallback? onEye,
    Widget? trailing,
    bool enabled = true,
    TextInputType? keyboardType,
    int? maxLength,
    TextInputAction? textInputAction,
    ValueChanged<String>? onSubmitted,
    FocusNode? focusNode,
    double marginBottom = 14,
  }) {
    return Container(
      height: 52,
      margin: EdgeInsets.only(bottom: marginBottom),
      padding: const EdgeInsets.only(left: 16, right: 8),
      decoration: BoxDecoration(
        color: _inputBg,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: _secondaryText),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              obscureText: obscure,
              keyboardType: keyboardType,
              maxLength: maxLength,
              textInputAction: textInputAction,
              onSubmitted: onSubmitted,
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(color: _mainText, fontSize: 15),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: _secondaryText, fontSize: 15),
                border: const NoInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (trailing != null) trailing,
          if (showEye)
            IconButton(
              onPressed: onEye,
              icon: Icon(
                obscure
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: _secondaryText,
              ),
            ),
        ],
      ),
    );
  }

  /// 验证码按钮：浅色 chip，倒计时期间显示秒数（同二开）。
  Widget _codeChip({required int countdown, required VoidCallback onTap}) {
    final counting = countdown > 0;
    return GestureDetector(
      onTap: counting ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _chipBg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          counting ? '${countdown}s' : context.appLocalizations.authGetCode,
          style: TextStyle(
            color: counting ? _secondaryText : _mainText,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  /// 验证码下方提示：收不到先看垃圾箱。
  Widget _codeSpamTip() {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
      child: Text(
        context.appLocalizations.authCodeSpamTip,
        style: TextStyle(color: _secondaryText, fontSize: 12),
      ),
    );
  }

  /// 注册页邮箱后缀选择（弹出 prism 菜单，不用 Material 下拉）。
  Widget _suffixPicker() {
    return PopupAnchor(
      targetBuilder: (open) => GestureDetector(
        onTap: open,
        child: Container(
          height: 52,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _inputBg,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '@$_regSuffix',
                style: TextStyle(color: _mainText, fontSize: 14),
              ),
              const SizedBox(width: 4),
              GlyphIcon(AppGlyphs.chevronDown, size: 14, color: _secondaryText),
            ],
          ),
        ),
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          for (final suffix in _regSuffixes)
            PopupMenuItem(
              label: suffix,
              checked: suffix == _regSuffix,
              onPressed: () => setState(() => _regSuffix = suffix),
            ),
        ],
      ),
    );
  }

  Widget _primaryButton(String label, Future<void> Function() onTap) {
    final colorScheme = context.colorScheme;
    return _PillButton(
      label: label,
      background: colorScheme.inverseSurface,
      foreground: colorScheme.onInverseSurface,
      loading: _busy,
      onTap: _busy ? null : () => unawaited(onTap()),
    );
  }

  Widget _ghostButton(String label, VoidCallback onTap) {
    return _PillButton(
      label: label,
      background: const Color(0x00000000),
      foreground: _mainText,
      border: _borderColor,
      onTap: _busy ? null : onTap,
    );
  }

  Widget _link(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: _busy ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(
          label,
          style: TextStyle(color: _secondaryText, fontSize: 14),
        ),
      ),
    );
  }

  Widget _buildLogin() {
    final l10n = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _logo(),
        _title(l10n.authWelcome, l10n.authWelcomeSubtitle),
        _field(
          controller: _loginEmail,
          hint: l10n.authEmailHint,
          icon: Icons.mail_outline,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) =>
              FocusScope.of(context).requestFocus(_loginPasswordFocus),
        ),
        _field(
          controller: _loginPassword,
          hint: l10n.authPasswordHint,
          icon: Icons.lock_outline,
          obscure: _loginObscure,
          showEye: true,
          onEye: () => setState(() => _loginObscure = !_loginObscure),
          focusNode: _loginPasswordFocus,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => unawaited(_handleLogin()),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: _link(
            l10n.authForgetPassword,
            () => _switchPage(_AuthPage.forget),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _primaryButton(l10n.authLoginButton, _handleLogin)),
            const SizedBox(width: 12),
            Expanded(
              child: _ghostButton(
                l10n.authCreateAccount,
                () => _switchPage(_AuthPage.register),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildRegister() {
    final l10n = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        _logo(),
        _title(l10n.authJoinUs),
        Row(
          children: [
            Expanded(
              child: _field(
                controller: _regUser,
                hint: l10n.authEmailUsernameHint,
                icon: Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                marginBottom: 14,
              ),
            ),
            const SizedBox(width: 10),
            _suffixPicker(),
          ],
        ),
        _field(
          controller: _regPassword,
          hint: l10n.authPasswordMinHint(_passwordMinLength),
          icon: Icons.lock_outline,
          obscure: _regObscure,
          showEye: true,
          onEye: () => setState(() => _regObscure = !_regObscure),
        ),
        _field(
          controller: _regConfirm,
          hint: l10n.authConfirmPasswordHint,
          icon: Icons.lock_outline,
          obscure: _regConfirmObscure,
          showEye: true,
          onEye: () => setState(() => _regConfirmObscure = !_regConfirmObscure),
        ),
        if (_regNeedCode) ...[
          _field(
            controller: _regCode,
            hint: l10n.authCodeHint,
            icon: Icons.shield_outlined,
            keyboardType: TextInputType.number,
            marginBottom: 6,
            trailing: _codeChip(
              countdown: _regCodeCountdown,
              onTap: () => unawaited(_handleSendRegCode()),
            ),
          ),
          _codeSpamTip(),
        ],
        _field(
          controller: _regInvite,
          hint: _regInviteForce
              ? l10n.authInviteRequired
              : l10n.authInviteOptional,
          icon: Icons.card_giftcard,
        ),
        _primaryButton(l10n.authRegisterButton, _handleRegister),
        const SizedBox(height: 12),
        _ghostButton(l10n.authBackToLogin, () => _switchPage(_AuthPage.login)),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildForget() {
    final l10n = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _logo(),
        _title(l10n.authRecoverTitle, l10n.authRecoverSubtitle),
        _field(
          controller: _fgEmail,
          hint: l10n.authRegEmailHint,
          icon: Icons.mail_outline,
          keyboardType: TextInputType.emailAddress,
        ),
        _field(
          controller: _fgCode,
          hint: l10n.authCodeHint,
          icon: Icons.shield_outlined,
          keyboardType: TextInputType.number,
          marginBottom: 6,
          trailing: _codeChip(
            countdown: _codeCountdown,
            onTap: () => unawaited(_handleSendCode()),
          ),
        ),
        _codeSpamTip(),
        _field(
          controller: _fgPassword,
          hint: l10n.authNewPasswordMinHint(_passwordMinLength),
          icon: Icons.lock_outline,
          obscure: _fgObscure,
          showEye: true,
          onEye: () => setState(() => _fgObscure = !_fgObscure),
        ),
        _field(
          controller: _fgConfirm,
          hint: l10n.authConfirmNewPasswordHint,
          icon: Icons.lock_outline,
          obscure: _fgConfirmObscure,
          showEye: true,
          onEye: () => setState(() => _fgConfirmObscure = !_fgConfirmObscure),
        ),
        _primaryButton(l10n.authResetButton, _handleForget),
        const SizedBox(height: 12),
        _ghostButton(l10n.authBackToLogin, () => _switchPage(_AuthPage.login)),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // 这个页面没有 Scaffold，键盘不会自动避让：把键盘高度从内容区里扣掉，
    // 否则输入框弹起后「立即登录」按钮会被键盘压住。
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // 右上角的语言/主题按钮要让开状态栏，否则贴着时间/信号图标。
    final statusTop = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: context.colorScheme.surface,
      // 这个树里没有 Material 祖先，Text 会落到 fallback 样式（黄色双下划线），
      // 显式给一层 DefaultTextStyle 关掉它。
      child: DefaultTextStyle(
        style: TextStyle(color: _mainText, fontSize: 14),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: keyboard),
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 24,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: switch (_page) {
                      _AuthPage.login => _buildLogin(),
                      _AuthPage.register => _buildRegister(),
                      _AuthPage.forget => _buildForget(),
                    },
                  ),
                ),
              ),
            ),
            // 右上角：语言 / 主题切换（对齐二开登录页），顶部让开状态栏。
            Positioned(
              top: statusTop + 16,
              right: 16,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [PanelLocaleButton(), PanelThemeButton()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 自绘胶囊按钮：不依赖 prism/Material 的按钮状态机，切页时不会留下动画。
class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.label,
    required this.background,
    required this.foreground,
    this.border,
    this.loading = false,
    this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color? border;
  final bool loading;
  final VoidCallback? onTap;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final border = widget.border;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover && enabled
                ? Color.alphaBlend(
                    widget.foreground.withValues(alpha: 0.06),
                    widget.background,
                  )
                : widget.background,
            borderRadius: BorderRadius.circular(26),
            border: border == null ? null : Border.all(color: border),
          ),
          child: widget.loading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: widget.foreground,
                  ),
                )
              : Text(
                  widget.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: widget.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}
