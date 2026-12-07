import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/panel_notices.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/support/panel_update_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 公告的排序键：优先 id，其次创建/更新时间（面板字段可能是数字或字符串）。
int _noticeSortKey(Map<String, dynamic> notice) {
  for (final key in const ['id', 'created_at', 'updated_at']) {
    final value = notice[key];
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
  }
  return 0;
}

/// 站点可能同时挂着「重要公告」「网站及群组信息」等多条公告，它们是不同的
/// 公告 id，不该在横幅和弹层里同时出现；取 id/时间最大的一条。
Map<String, dynamic>? latestNotice(List<Map<String, dynamic>> notices) {
  if (notices.isEmpty) {
    return null;
  }
  var latest = notices.first;
  for (final notice in notices.skip(1)) {
    if (_noticeSortKey(notice) >= _noticeSortKey(latest)) {
      latest = notice;
    }
  }
  return latest;
}

/// 仪表盘公告：与下面卡片同一种卡片样式，点开看正文（链接可点）。
class PanelNoticeBanner extends ConsumerWidget {
  const PanelNoticeBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(panelNoticesProvider).value ?? const [];
    final notice = latestNotice(notices);
    if (notice == null) {
      return const SizedBox.shrink();
    }
    final colorScheme = context.colorScheme;
    final cardColor = DashboardColors.of(context).card;
    final title = (notice['title'] as String?)?.trim() ?? '';
    return PressRegion(
      onTap: () => showPanelNotices(context, notices),
      shape: AppShape.all(18),
      child: Container(
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(color: cardColor, shape: AppShape.all(18)),
        child: Row(
          children: [
            GlyphIcon(AppGlyphs.info, size: 18, color: colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title.isEmpty ? context.appLocalizations.notice : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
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
    );
  }
}

/// 标题栏里的公告：左边公告、右边按钮，同一行。
class PanelNoticeInline extends ConsumerWidget {
  const PanelNoticeInline({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(panelNoticesProvider).value ?? const [];
    final notice = latestNotice(notices);
    if (notice == null) {
      return const SizedBox.shrink();
    }
    final colorScheme = context.colorScheme;
    final cardColor = DashboardColors.of(context).card;
    final title = (notice['title'] as String?)?.trim() ?? '';
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: PressRegion(
        onTap: () => showPanelNotices(context, notices),
        shape: AppShape.all(14),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: ShapeDecoration(
            color: cardColor,
            shape: AppShape.all(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlyphIcon(AppGlyphs.info, size: 16, color: colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title.isEmpty ? context.appLocalizations.notice : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GlyphIcon(
                AppGlyphs.chevronForward,
                size: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 语言：系统 → 中文 → English → 其他，点一次换一个。
class PanelLocaleButton extends ConsumerWidget {
  const PanelLocaleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localeString = ref.watch(
      appSettingProvider.select((state) => state.locale),
    );
    final current = getLocaleForString(localeString);
    final locales = AppLocalizations.supportedLocales;
    final index = current == null ? -1 : locales.indexOf(current);
    final next = index + 1 >= locales.length ? null : locales[index + 1];
    void toggle() => ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(locale: next?.toString()));
    return _PanelIconButton(
      onPressed: toggle,
      tooltip: current == null
          ? context.appLocalizations.language
          : current.languageCode.toUpperCase(),
      icon: const GlyphIcon(AppGlyphs.language, size: 18),
    );
  }
}

/// 主题：浅色 ↔ 深色。
class PanelThemeButton extends ConsumerWidget {
  const PanelThemeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      themeSettingProvider.select((state) => state.themeMode),
    );
    final dark = themeMode == ThemeMode.dark;
    void toggle() => ref
        .read(themeSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            themeMode: dark ? ThemeMode.light : ThemeMode.dark,
          ),
        );
    return _PanelIconButton(
      onPressed: toggle,
      tooltip: context.appLocalizations.theme,
      icon: GlyphIcon(AppGlyphs.sun, size: 18, fill: dark ? 1 : 0),
    );
  }
}

/// 刷新订阅：只刷当前面板订阅，结果用横幅告知。
class PanelRefreshButton extends ConsumerWidget {
  const PanelRefreshButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _PanelIconButton(
      tooltip: context.appLocalizations.refreshSubscribe,
      icon: const GlyphIcon(AppGlyphs.refresh, size: 18),
      onPressed: () => refreshProfileWithProgress(context, ref),
    );
  }
}

/// 公告弹窗：按 id/created_at 倒序列出全部公告，正文可滚动。
void showPanelNotices(
  BuildContext context,
  List<Map<String, dynamic>> notices,
) {
  if (notices.isEmpty) {
    return;
  }
  // 站点可能同时挂多条公告（重要公告、网站及群组信息），它们是不同的公告 id，
  // 弹窗只展示最新那一条，和横幅保持一致。
  final notice = latestNotice(notices);
  if (notice == null) {
    return;
  }
  final appLocalizations = currentAppLocalizations;
  unawaited(
    dialogs.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialogContext) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: 640,
                  maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.78,
                ),
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                decoration: BoxDecoration(
                  color: DashboardColors.of(dialogContext).card,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      appLocalizations.notice,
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
                            if ((notice['title'] as String?)?.trim()
                                case final title? when title.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(
                                  title,
                                  style: AppTextStyle.headline.of(
                                    dialogContext,
                                    emphasized: true,
                                  ),
                                ),
                              ),
                            Text.rich(
                              TextSpan(
                                children: _noticeSpans(
                                  dialogContext,
                                  notice['content'],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FilledButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: Text(appLocalizations.confirm),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// 公告正文：`<a href>` 与裸 URL 都渲染成可点链接，其余按纯文本。
List<InlineSpan> _noticeSpans(BuildContext context, Object? content) {
  final text = content is String ? content : '';
  if (text.isEmpty) {
    return const [];
  }
  final base = AppTextStyle.callout
      .of(context)
      .copyWith(
        color: context.colorScheme.onSurfaceVariant,
        // 二开口径：公告正文行高 1.6，面板里用 <p>/<br> 换行时不至于挤在一起。
        height: 1.6,
      );
  // 只靠主色区分链接：下划线的 decorationColor 在部分主题里会跟品牌色撞成
  // 一条突兀的黄线（安卓真机反馈），去掉后更像正文里的可点链接。
  final linkStyle = base.copyWith(color: context.colorScheme.primary);
  final spans = <InlineSpan>[];
  final anchorReg = RegExp(
    r'''<a\s[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  var index = 0;
  for (final match in anchorReg.allMatches(text)) {
    if (match.start > index) {
      _appendWithLinks(
        spans,
        _toPlainText(text.substring(index, match.start)),
        base,
        linkStyle,
      );
    }
    final url = match.group(1) ?? '';
    final plain = _toPlainText(match.group(2));
    final label = plain.isEmpty ? url : plain;
    if (url.isNotEmpty) {
      _appendLink(spans, label, url, linkStyle);
    } else {
      spans.add(TextSpan(text: label, style: base));
    }
    index = match.end;
  }
  if (index < text.length) {
    _appendWithLinks(
      spans,
      _toPlainText(text.substring(index)),
      base,
      linkStyle,
    );
  }
  return spans;
}

/// 裸 URL 也算链接（面板公告里链接常常是直接贴出来的地址）。
final _urlReg = RegExp(
  r'https?://[^\s<>"\u4e00-\u9fa5，。；、！？）】》]+',
  caseSensitive: false,
);

void _appendWithLinks(
  List<InlineSpan> spans,
  String text,
  TextStyle base,
  TextStyle linkStyle,
) {
  if (text.isEmpty) {
    return;
  }
  var index = 0;
  for (final match in _urlReg.allMatches(text)) {
    if (match.start > index) {
      spans.add(
        TextSpan(text: text.substring(index, match.start), style: base),
      );
    }
    final url = match.group(0)!;
    _appendLink(spans, url, url, linkStyle);
    index = match.end;
  }
  if (index < text.length) {
    spans.add(TextSpan(text: text.substring(index), style: base));
  }
}

void _appendLink(
  List<InlineSpan> spans,
  String label,
  String url,
  TextStyle linkStyle,
) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    spans.add(TextSpan(text: label, style: linkStyle));
    return;
  }
  spans.add(
    WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: GestureDetector(
        onTap: () => unawaited(launchUrl(uri)),
        child: Text(label, style: linkStyle),
      ),
    ),
  );
}

String _toPlainText(Object? content) {
  if (content is! String || content.isEmpty) {
    return '';
  }
  return content
      .replaceAll(
        RegExp(r'</p>|<br\s*/?>|</li>|</h[1-6]>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// 顶栏按钮：卡片底色的圆形图标按钮。
class _PanelIconButton extends StatelessWidget {
  const _PanelIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PressRegion(
        onTap: onPressed,
        shape: AppShape.full,
        child: Container(
          width: 40,
          height: 40,
          decoration: ShapeDecoration(
            color: DashboardColors.of(context).card,
            shape: AppShape.full,
          ),
          child: Center(child: icon),
        ),
      ),
    );
  }
}
