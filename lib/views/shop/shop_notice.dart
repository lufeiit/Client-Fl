import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// 购买须知：点「立即订阅」时先弹，和网站用户面板的下单前提示一致。
Future<void> showShopNotice(BuildContext context) async {
  final l10n = context.appLocalizations;
  final locale = Localizations.localeOf(context).toLanguageTag();
  await _showNotice(
    context,
    title: PromptTexts.text(
      'notices.shop.title',
      l10n.noticePurchaseTitle,
      locale: locale,
    ),
    items: [
      for (var i = 1; i <= 6; i++)
        PromptTexts.text(
          'notices.shop.item$i',
          _shopItem(l10n, i),
          locale: locale,
        ),
    ],
  );
}

/// 支付须知：创建订单前确认，返回 true 表示继续支付。
Future<bool> showPaymentNotice(BuildContext context) async {
  final l10n = context.appLocalizations;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final res = await _showNotice(
    context,
    title: PromptTexts.text(
      'notices.payment.title',
      l10n.noticePaymentTitle,
      locale: locale,
    ),
    confirmText: PromptTexts.text(
      'notices.payment.confirm',
      l10n.noticePaymentConfirm,
      locale: locale,
    ),
    showCancel: true,
    items: [
      for (var i = 1; i <= 4; i++)
        PromptTexts.text(
          'notices.payment.item$i',
          _paymentItem(l10n, i),
          locale: locale,
        ),
    ],
  );
  return res == true;
}

String _shopItem(dynamic l10n, int index) => switch (index) {
  1 => l10n.noticePurchaseItem1,
  2 => l10n.noticePurchaseItem2,
  3 => l10n.noticePurchaseItem3,
  4 => l10n.noticePurchaseItem4,
  5 => l10n.noticePurchaseItem5,
  _ => l10n.noticePurchaseItem6,
};

String _paymentItem(dynamic l10n, int index) => switch (index) {
  1 => l10n.noticePaymentItem1,
  2 => l10n.noticePaymentItem2,
  3 => l10n.noticePaymentItem3,
  _ => l10n.noticePaymentItem4,
};

/// 工单须知：第一次打开工单页时弹一次，文案来自站点 prompts。
Future<void> showTicketNotice(BuildContext context) async {
  final l10n = context.appLocalizations;
  const defaults = [
    '为节约沟通时间，请按以下要求提交工单。',
    '请先收集错误信息，并详细说明操作系统、客户端、截图和联网方式。',
    '请将问题转换为具体、清晰的文字描述和截图，以便尽快定位问题。',
    '对于因描述不清而无法定位的问题，本站有权拒绝处理。',
  ];
  final locale = Localizations.localeOf(context).toLanguageTag();
  await _showNotice(
    context,
    title: PromptTexts.text('notices.ticket.title', '工单须知', locale: locale),
    confirmText: PromptTexts.text(
      'notices.ticket.confirm',
      l10n.confirm,
      locale: locale,
    ),
    items: [
      for (var i = 0; i < defaults.length; i++)
        PromptTexts.text(
          'notices.ticket.item${i + 1}',
          defaults[i],
          locale: locale,
        ),
    ],
  );
}

/// 打开支付链接：`weixin://` 在应用内出二维码（微信只能扫码），
/// 其他（支付宝/信用卡/加密货币等 https 链接）交给系统浏览器。
Future<void> openPaymentLink(BuildContext context, String url) async {
  final link = url.trim();
  if (link.isEmpty) return;
  if (link.startsWith('weixin://') || link.startsWith('wechat')) {
    await dialogs.showQrCode(
      title: context.appLocalizations.paymentWechatTitle,
      data: link,
      message: context.appLocalizations.paymentWechatScan,
    );
    return;
  }
  final uri = Uri.tryParse(link);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<bool?> _showNotice(
  BuildContext context, {
  required String title,
  required List<String> items,
  String? confirmText,
  bool showCancel = false,
}) {
  final l10n = context.appLocalizations;
  return dialogs.showCommonDialog<bool>(
    context: context,
    dismissible: !showCancel,
    child: Builder(
      builder: (dialogContext) {
        final colorScheme = dialogContext.colorScheme;
        final maxHeight = MediaQuery.sizeOf(dialogContext).height * 0.78;
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: PanelCard(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 600,
                  maxHeight: maxHeight,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.title3.of(
                        dialogContext,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final item in items)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Text.rich(
                                  _strongSpan(
                                    item,
                                    AppTextStyle.callout
                                        .of(dialogContext)
                                        .copyWith(
                                          color: colorScheme.onSurface,
                                          height: 1.7,
                                        ),
                                    colorScheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (showCancel)
                          _NoticeButton(
                            label: l10n.noticeCancel,
                            filled: false,
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(false),
                          ),
                        if (showCancel) const SizedBox(width: 10),
                        _NoticeButton(
                          label: confirmText ?? l10n.noticeConfirm,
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

/// 面板文案里用 `<strong>` 标记重点；这里转成加粗片段，不显示标签本身。
InlineSpan _strongSpan(String raw, TextStyle base, Color strongColor) {
  final source = raw.replaceAll(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    '\n',
  );
  final spans = <TextSpan>[];
  final pattern = RegExp(r'<strong[^>]*>(.*?)</strong>', dotAll: true);
  var index = 0;
  for (final match in pattern.allMatches(source)) {
    if (match.start > index) {
      spans.add(TextSpan(text: source.substring(index, match.start)));
    }
    spans.add(
      TextSpan(
        text: match.group(1),
        style: TextStyle(fontWeight: FontWeight.w600, color: strongColor),
      ),
    );
    index = match.end;
  }
  if (index < source.length) {
    spans.add(TextSpan(text: source.substring(index)));
  }
  return TextSpan(style: base, children: spans);
}

class _NoticeButton extends StatelessWidget {
  const _NoticeButton({
    required this.label,
    required this.filled,
    required this.onPressed,
  });

  final String label;
  final bool filled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: filled
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: AppTextStyle.callout
              .of(context)
              .copyWith(
                color: filled
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}
