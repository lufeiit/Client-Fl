import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/support/auto_toast.dart';
import 'package:fl_clash/views/support/html_doc_view.dart';
import 'package:fl_clash/views/support/markdown_tutorial.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// 使用文档：面板知识库，按分类列出文章，点开渲染正文。
///
/// 这一页是独立路由，路由里没有 Material/Theme 祖先（正文会落到 fallback 样式：
/// 黄色双下划线、图标和按钮变成默认紫色）。推送时把当前主题和一层 Material
/// 一起带过去，页面里的文字颜色、主色才跟其它页面一致。
Future<void> showKnowledgePage(BuildContext context) {
  final theme = Theme.of(context);
  return openSheetPage<void>(
    context,
    Theme(
      data: theme,
      child: const Material(
        type: MaterialType.transparency,
        child: _KnowledgePage(),
      ),
    ),
  );
}

class _KnowledgePage extends StatefulWidget {
  const _KnowledgePage();

  @override
  State<_KnowledgePage> createState() => _KnowledgePageState();
}

class _KnowledgePageState extends State<_KnowledgePage>
    with InlineNoticeMixin<_KnowledgePage> {
  static const _languageMap = <String, String>{
    'zh': 'zh-CN',
    'en': 'en-US',
    'ja': 'ja-JP',
    'ko': 'ko-KR',
    'ru': 'ru-RU',
    'fr': 'fr-FR',
    'es': 'es-ES',
  };

  Map<String, List<Map<String, dynamic>>> _groups = const {};
  Map<String, dynamic>? _article;
  bool _loading = true;
  bool _loadingArticle = false;

  /// 站点根地址：正文里的图片是 `/3000/xxx.png` 这类相对路径，需要拼前缀。
  String? _docBaseUrl;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  String get _language {
    final code = Intl.getCurrentLocale().split(RegExp(r'[-_]')).first;
    return _languageMap[code] ?? 'zh-CN';
  }

  Future<void> _load() async {
    try {
      final groups = await SiteApi.knowledgeList(_language);
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  /// 站点根地址：优先面板 guest/comm/config 的 app_url，其次按 API 地址推导。
  Future<String> _resolveDocBase() async {
    if (_docBaseUrl != null) return _docBaseUrl!;
    var base = '';
    try {
      final config = await SiteApi.guestConfig();
      final appUrl = config?['app_url']?.toString() ?? '';
      if (appUrl.isNotEmpty) {
        base = appUrl.replaceAll(RegExp(r'/+$'), '');
      }
    } catch (_) {}
    if (base.isEmpty) {
      for (final api in currentSite.effectiveApiSites) {
        var root = api.trim();
        if (root.endsWith('/')) {
          root = root.substring(0, root.length - 1);
        }
        final index = root.lastIndexOf('/');
        if (index > root.indexOf('://') + 2) {
          root = root.substring(0, index);
        }
        if (root.isNotEmpty) {
          base = root;
          break;
        }
      }
    }
    _docBaseUrl = base;
    return base;
  }

  Future<void> _openArticle(Map<String, dynamic> item) async {
    final id = (item['id'] as num?)?.toInt();
    if (id == null) return;
    setState(() => _loadingArticle = true);
    try {
      final results = await Future.wait<Object?>([
        SiteApi.knowledgeDetail(id, _language),
        _resolveDocBase(),
      ]);
      if (!mounted) return;
      setState(() {
        _loadingArticle = false;
        _article = results[0] as Map<String, dynamic>?;
        if (_article == null) {
          showTipDialog(context, context.appLocalizations.docLoadFailed);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingArticle = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  /// 只有门户教程模板那份 HTML 才走 HtmlDocView。
  ///
  /// 不能用「含不含 HTML 标签」判断：Markdown 教程正文里也有
  /// `<img>`、`<br>`、`<!--access start-->`，那样会被误判成 HTML，
  /// 整篇 Markdown 会被当纯文本倒出来。
  static bool _looksLikeHtml(String body) {
    return body.contains('tutorial-section') ||
        body.contains('aria-number=') ||
        body.contains('aria-status=') ||
        body.contains('aria-style=');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final article = _article;
    return SheetPageScaffold(
      title: l10n.userKnowledge,
      // 文章内返回回到分类列表；列表页返回关闭整页（默认行为）。
      onBack: article == null ? null : () => setState(() => _article = null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (article != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PanelCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Text(
                  article['title']?.toString() ?? '',
                  style: AppTextStyle.title3.of(context),
                ),
              ),
            ),
          buildNotice(context),
          if (_loading || _loadingArticle)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (article != null)
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  // 面板正文是 HTML（tutorial-section 那套标记），
                  // 用 Markdown 渲染会把标签直接吐出来，所以按 HTML 分支走。
                  Builder(
                    builder: (context) {
                      final body = article['body']?.toString() ?? '';
                      // 面板同时存在 HTML（tutorial-section 模板）和纯 Markdown
                      // 两种正文，两种都按 EZ 的卡片 + 排版呈现。
                      if (_looksLikeHtml(body)) {
                        return HtmlDocView(
                          html: body,
                          baseUrl: _docBaseUrl ?? '',
                        );
                      }
                      // Markdown 教程先转成和 HTML 教程同构的标记，再走同一个
                      // 渲染器：章节卡片、蓝色序号、提示条、按钮组、截图组
                      // 全部由 HtmlDocView 负责，两种格式视觉一致。
                      return HtmlDocView(
                        html: markdownToTutorialHtml(body),
                        baseUrl: _docBaseUrl ?? '',
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            )
          else if (_groups.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  l10n.noSearchResults,
                  style: AppTextStyle.callout.of(context),
                ),
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final entry in _groups.entries) ...[
                    if (entry.value.isNotEmpty)
                      PanelCard(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 10,
                                bottom: 2,
                              ),
                              child: Text(
                                entry.key,
                                style: AppTextStyle.callout.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                            ),
                            for (final item in entry.value)
                              _ArticleRow(
                                title: item['title']?.toString() ?? '-',
                                onTap: () => unawaited(_openArticle(item)),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 分类里的文章行：左侧标题、右侧箭头，行高与主题页列表一致。
class _ArticleRow extends StatelessWidget {
  const _ArticleRow({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.callout.of(context),
              ),
            ),
            const SizedBox(width: 8),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: context.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
