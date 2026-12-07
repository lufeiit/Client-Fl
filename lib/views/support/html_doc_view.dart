import 'dart:async';
import 'dart:math';

import 'package:fl_clash/views/support/auto_toast.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart'
    hide Colors, ColorScheme, Theme, ThemeData;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 面板知识库正文是 HTML，用 Markdown 渲染器会把标签原样吐出来。
///
/// 正文由用户前端的教程模板生成，标签集合很固定
/// （div.tutorial-section、aria-number/aria-status/aria-style、按钮组、截图组），
/// 这里按 EZ-THEME-R 的 doc-body 排版规则直接画一遍，不引第三方 HTML 依赖。
class HtmlDocView extends StatefulWidget {
  const HtmlDocView({super.key, required this.html, this.baseUrl = ''});

  final String html;

  /// 站点根地址，正文里的图片多为 `/3000/xxx.png` 这类相对路径。
  final String baseUrl;

  @override
  State<HtmlDocView> createState() => _HtmlDocViewState();
}

class _HtmlDocViewState extends State<HtmlDocView> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _parseHtml(widget.html);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _buildBlocks(context, nodes),
    );
  }

  // ---------------------------------------------------------------- 块级渲染

  List<Widget> _buildBlocks(BuildContext context, List<_Node> nodes) {
    final blocks = <Widget>[];
    for (final node in nodes) {
      final block = _buildBlock(context, node);
      if (block != null) {
        blocks.add(block);
      }
    }
    return blocks;
  }

  Widget? _buildBlock(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;

    if (node.isText) {
      final text = _collapse(node.text);
      if (text.isEmpty) {
        return null;
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: _bodyStyle(colorScheme)),
      );
    }

    switch (node.tag) {
      case 'br':
      case 'iframe':
      case 'video':
      case 'source':
      case 'script':
      case 'style':
        return null;
      case 'h1':
        return _buildHeading(
          context,
          node,
          size: 22,
          weight: FontWeight.w800,
          bars: true,
        );
      case 'h2':
        return _buildHeading(
          context,
          node,
          size: 17,
          weight: FontWeight.w800,
          underline: true,
        );
      case 'h3':
        return _buildHeading(
          context,
          node,
          size: 16.5,
          weight: FontWeight.w600,
          centered: true,
        );
      case 'h4':
      case 'h5':
      case 'h6':
        return _buildHeading(
          context,
          node,
          size: 15.5,
          weight: FontWeight.w700,
        );
      case 'p':
        return _buildParagraph(context, node);
      case 'img':
        return _buildImage(context, node.attrs['src'] ?? '');
      case 'a':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text.rich(
            TextSpan(
              children: _buildInline(context, [node], _bodyStyle(colorScheme)),
            ),
          ),
        );
      case 'details':
        return _buildDetails(context, node);
      case 'table':
        return _buildTable(context, node);
      case 'pre':
        return _buildCodeBlock(context, node);
      case 'blockquote':
        return _buildQuote(context, node);
      case 'ul':
      case 'ol':
        return _buildList(context, node);
      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(height: 1, color: colorScheme.outlineVariant),
        );
      case 'div':
        return _buildDiv(context, node);
      default:
        final children = _buildBlocks(context, node.children);
        if (children.isEmpty) {
          return null;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
    }
  }

  Widget? _buildDiv(BuildContext context, _Node node) {
    final ariaLabel = node.attrs['aria-label'] ?? '';
    final className = node.attrs['class'] ?? '';

    // 教程分区：对应 .tutorial-section，卡片样式跟主题页/仪表盘统一。
    if (className.contains('tutorial-section')) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: PanelCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buildBlocks(context, node.children),
          ),
        ),
      );
    }

    if (ariaLabel == 'buttonGroup') {
      final buttons = node.children
          .where((child) => !child.isText)
          .map((child) => _buildButton(context, child))
          .whereType<Widget>()
          .toList();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
      );
    }

    if (ariaLabel == 'img-pc' ||
        ariaLabel == 'img-scroll' ||
        ariaLabel == 'img') {
      final images = <Widget>[];
      void collect(_Node current) {
        for (final child in current.children) {
          if (child.isText) {
            continue;
          }
          if (child.tag == 'img') {
            images.add(_buildImage(context, child.attrs['src'] ?? ''));
          } else {
            collect(child);
          }
        }
      }

      collect(node);
      if (images.isEmpty) {
        return const SizedBox.shrink();
      }
      if (images.length == 1) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: FractionallySizedBox(widthFactor: 0.7, child: images.first),
          ),
        );
      }
      // 与 EZ 的截图组一致：两列并排，逐张可点开放大。
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final itemWidth = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final image in images)
                  SizedBox(width: itemWidth, child: image),
              ],
            );
          },
        ),
      );
    }

    if (ariaLabel == 'video') {
      return const SizedBox.shrink();
    }

    // div[aria-alert]：红框提示条。
    if (node.attrs.containsKey('aria-alert')) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFE53935).withValues(alpha: 0.08),
          border: Border.all(color: const Color(0xFFE53935)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _buildBlocks(context, node.children),
        ),
      );
    }

    final children = _buildBlocks(context, node.children);
    if (children.isEmpty) {
      return null;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildHeading(
    BuildContext context,
    _Node node, {
    required double size,
    required FontWeight weight,
    bool bars = false,
    bool underline = false,
    bool centered = false,
  }) {
    final colorScheme = context.colorScheme;
    final text = _plainText(node);
    final textWidget = Text(
      text,
      style: _bodyStyle(colorScheme).copyWith(
        fontSize: size,
        height: 1.4,
        fontWeight: weight,
        color: colorScheme.onSurface,
      ),
    );

    if (bars) {
      // 对应 EZ 的 h1::before/::after：标题左右各一根竖条。
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 10, left: 6),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: colorScheme.onSurface),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: textWidget,
                ),
              ),
              Container(width: 5, color: colorScheme.onSurface),
            ],
          ),
        ),
      );
    }

    if (underline) {
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8, left: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colorScheme.onSurface, width: 3),
              ),
            ),
            child: textWidget,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Align(
        alignment: centered ? Alignment.center : Alignment.centerLeft,
        child: textWidget,
      ),
    );
  }

  Widget _buildParagraph(BuildContext context, _Node node) {
    // 面板教程是 HTML，源稿里的「截图组(N 张)」批注会原样下发，这里丢弃。
    if (RegExp(
      r'^\s*截图组\s*[（(]?\s*\d+\s*张\s*[)）]?\s*$',
    ).hasMatch(_plainText(node))) {
      return const SizedBox.shrink();
    }
    final colorScheme = context.colorScheme;
    final base = _bodyStyle(colorScheme);

    final status = node.attrs['aria-status'];
    // 提示条用固定浅底色，正文也必须固定深色：深色主题的 base 是浅字，
    // 直接沿用会在浅底上几乎看不见（2026-12-03 用户截图反馈）。
    final text = Text.rich(
      TextSpan(
        children: _buildInline(
          context,
          node.children,
          status == null ? base : base.copyWith(color: const Color(0xFF1A1A1A)),
        ),
      ),
    );
    if (status != null) {
      // EZ 用固定浅底色，深浅主题都保持同一套提示色。
      final (background, accent) = switch (status) {
        'warning' => (const Color(0xFFFFFCD9), const Color(0xFFFBE900)),
        'success' => (const Color(0xFFF0FFF4), const Color(0xFF00C48C)),
        'error' => (const Color(0xFFFFE3E3), const Color(0xFFFF4D4F)),
        _ => (const Color(0xFFF2F4F7), const Color(0xFF9AA4B2)),
      };
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: BoxDecoration(
          color: background,
          border: Border(left: BorderSide(color: accent, width: 4)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: DefaultTextStyle.merge(
          style: base.copyWith(
            color: const Color(0xFF1A1A1A),
            fontWeight: FontWeight.w600,
          ),
          child: text,
        ),
      );
    }

    final number = node.attrs['aria-number'];
    if (number != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(top: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colorScheme.primary,
                shape: BoxShape.circle,
              ),
              child: Text(
                number,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: text),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: text,
    );
  }

  Widget? _buildButton(BuildContext context, _Node node) {
    final label = _plainText(node);
    if (label.isEmpty) {
      return null;
    }
    final copyTemplate = node.attrs['data-copy'] ?? '';
    final url = node.attrs['data-url'] ?? node.attrs['data-href'] ?? '';
    final colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: copyTemplate.isNotEmpty
          ? () => _copyCommand(context, node, copyTemplate)
          : url.isEmpty
          ? null
          : () => unawaited(
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.primary,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }

  /// 教程里的「点我复制安装命令」：面板正文用 data-copy / data-mirrors
  /// 描述要复制的命令，客户端据此复制，不依赖网页里的 onclick。
  void _copyCommand(BuildContext context, _Node node, String template) {
    final mirrors = (node.attrs['data-mirrors'] ?? '')
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    var command = template;
    if (mirrors.isNotEmpty) {
      final pick = mirrors[Random().nextInt(mirrors.length)];
      command = command.replaceAll('{mirror}', pick);
    }
    unawaited(Clipboard.setData(ClipboardData(text: command)));
    showTipDialog(context, '已复制，到路由器粘贴执行');
  }

  void _showImageViewer(BuildContext context, String url) {
    if (url.isEmpty) {
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      navigator.push<void>(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: const Color(0xE6000000),
          barrierDismissible: true,
          pageBuilder: (dialogContext, _, _) => GestureDetector(
            onTap: () => navigator.pop(),
            child: InteractiveViewer(
              maxScale: 4,
              child: Center(child: Image.network(url, fit: BoxFit.contain)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context, String src) {
    final url = _resolveUrl(src);
    if (url.isEmpty) {
      return const SizedBox.shrink();
    }
    final colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: () => _showImageViewer(context, url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          url,
          width: double.infinity,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) {
              return child;
            }
            return Container(
              height: 120,
              alignment: Alignment.center,
              color: colorScheme.surfaceContainerHighest,
              child: const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) => Container(
            padding: const EdgeInsets.all(12),
            color: colorScheme.surfaceContainerHighest,
            child: Text(
              '图片加载失败',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget? _buildTable(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;
    final rows = node.children
        .where((child) => !child.isText && child.tag == 'tr')
        .toList();
    if (rows.isEmpty) {
      return null;
    }
    final cellsOf = <List<_Node>>[
      for (final row in rows)
        row.children
            .where(
              (child) =>
                  !child.isText && (child.tag == 'td' || child.tag == 'th'),
            )
            .toList(),
    ];
    final columns = cellsOf.fold<int>(
      0,
      (value, cells) => cells.length > value ? cells.length : value,
    );
    if (columns == 0) {
      return null;
    }
    final textStyle = _bodyStyle(
      colorScheme,
    ).copyWith(fontSize: 13, height: 1.5);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Table(
          border: TableBorder.all(color: colorScheme.outlineVariant),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            for (var i = 0; i < cellsOf.length; i++)
              TableRow(
                decoration: i == 0
                    ? BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.5,
                        ),
                      )
                    : null,
                children: [
                  for (var c = 0; c < columns; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: c < cellsOf[i].length
                              ? _buildInline(
                                  context,
                                  cellsOf[i][c].children,
                                  i == 0
                                      ? textStyle.copyWith(
                                          fontWeight: FontWeight.w700,
                                        )
                                      : textStyle,
                                )
                              : const [],
                        ),
                        style: textStyle.copyWith(
                          fontWeight: i == 0 ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCodeBlock(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;
    final code = _plainTextRaw(node);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        code,
        softWrap: true,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 12.5,
          height: 1.5,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _buildQuote(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: Border(
          left: BorderSide(color: colorScheme.outlineVariant, width: 3),
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text.rich(
        TextSpan(
          children: _buildInline(
            context,
            node.children,
            _bodyStyle(colorScheme),
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;
    final base = _bodyStyle(colorScheme);
    final items = node.children
        .where((child) => !child.isText && child.tag == 'li')
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 20,
                    child: Text(
                      node.tag == 'ol' ? '${i + 1}.' : '•',
                      style: base.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: _buildInline(
                          context,
                          items[i].children,
                          base,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 代码块里要保留原始空白，不能走 [_plainText] 的空白折叠。
  String _plainTextRaw(_Node node) {
    final buffer = StringBuffer();
    void walk(_Node current) {
      if (current.isText) {
        buffer.write(current.text);
        return;
      }
      for (final child in current.children) {
        walk(child);
      }
    }

    walk(node);
    return buffer.toString().trim();
  }

  Widget _buildDetails(BuildContext context, _Node node) {
    final colorScheme = context.colorScheme;
    final summary = node.children
        .where((child) => !child.isText && child.tag == 'summary')
        .map(_plainText)
        .join();
    final body = node.children
        .where((child) => child.isText || child.tag != 'summary')
        .toList();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summary.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    summary,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ..._buildBlocks(context, body),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 行内渲染

  List<InlineSpan> _buildInline(
    BuildContext context,
    List<_Node> nodes,
    TextStyle base,
  ) {
    final colorScheme = context.colorScheme;
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node.isText) {
        final text = _collapse(
          node.text.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ''),
        );
        if (text.isNotEmpty) {
          spans.add(TextSpan(text: text, style: base));
        }
        continue;
      }
      switch (node.tag) {
        case 'br':
          spans.add(TextSpan(text: '\n', style: base));
        case 'iframe':
        case 'video':
        case 'source':
        case 'img':
          break;
        case 'a':
          final href = _resolveUrl(node.attrs['href'] ?? '');
          final recognizer = TapGestureRecognizer();
          if (href.isNotEmpty) {
            recognizer.onTap = () => unawaited(
              launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication),
            );
            _recognizers.add(recognizer);
          }
          spans.add(
            TextSpan(
              text: _plainText(node),
              style: base.copyWith(
                color: colorScheme.primary,
                decoration: TextDecoration.underline,
              ),
              recognizer: href.isEmpty ? null : recognizer,
            ),
          );
        case 'span':
          var style = base;
          final ariaStyle = node.attrs['aria-style'];
          if (ariaStyle == 'primary') {
            style = base.copyWith(
              color: const Color(0xFF165DFD),
              fontWeight: FontWeight.bold,
            );
          } else if (ariaStyle == 'red') {
            style = base.copyWith(
              color: const Color(0xFFE53935),
              fontWeight: FontWeight.bold,
            );
          } else if (ariaStyle == 'bold') {
            // 继承传入的 base 颜色：提示条里 base 是固定深色，
            // 这里若写死 onSurface，深色主题下粗体行会在浅底上看不见。
            style = base.copyWith(fontWeight: FontWeight.w700);
          }
          spans.addAll(_buildInline(context, node.children, style));
        case 'strong':
        case 'b':
          spans.addAll(
            _buildInline(
              context,
              node.children,
              base.copyWith(fontWeight: FontWeight.w700),
            ),
          );
        case 'em':
        case 'i':
          spans.addAll(
            _buildInline(
              context,
              node.children,
              base.copyWith(fontStyle: FontStyle.italic),
            ),
          );
        case 'code':
          // 提示条里的 base 是固定深色，背景要跟着换成浅色，否则深字压深底。
          final onLightCard = base.color == const Color(0xFF1A1A1A);
          spans.add(
            TextSpan(
              text: _plainText(node),
              style: base.copyWith(
                fontFamily: 'monospace',
                backgroundColor: onLightCard
                    ? const Color(0xFFE8EBF0)
                    : colorScheme.surfaceContainerHighest,
              ),
            ),
          );
        default:
          spans.addAll(_buildInline(context, node.children, base));
      }
    }
    return spans;
  }

  // ------------------------------------------------------------------ 工具

  TextStyle _bodyStyle(ColorScheme colorScheme) => TextStyle(
    fontSize: 15,
    height: 1.9,
    color: colorScheme.onSurface.withValues(alpha: 0.9),
  );

  String _resolveUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      return '';
    }
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    if (value.startsWith('//')) {
      return 'https:$value';
    }
    final base = widget.baseUrl.trim();
    if (base.isEmpty) {
      return '';
    }
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    if (value.startsWith('/')) {
      return '$trimmed$value';
    }
    return '$trimmed/$value';
  }

  String _plainText(_Node node) {
    final buffer = StringBuffer();
    void walk(_Node current) {
      if (current.isText) {
        buffer.write(current.text);
        return;
      }
      if (current.tag == 'br') {
        buffer.write('\n');
        return;
      }
      for (final child in current.children) {
        walk(child);
      }
    }

    walk(node);
    return _collapse(buffer.toString()).trim();
  }

  String _collapse(String raw) => raw.replaceAll(RegExp(r'\s+'), ' ');
}

// ------------------------------------------------------------------ 解析

const Set<String> _voidTags = {
  'br',
  'img',
  'hr',
  'source',
  'input',
  'meta',
  'link',
};

class _Node {
  _Node.text(this.text) : tag = '', attrs = const {};

  _Node.element(this.tag, this.attrs) : text = '';

  final String tag;
  final Map<String, String> attrs;
  final String text;
  final List<_Node> children = [];

  bool get isText => tag.isEmpty;
}

final RegExp _tagPattern = RegExp(
  r'<!--[\s\S]*?-->|<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9]*)([^>]*?)(/?)\s*>',
);

final RegExp _attrPattern = RegExp(
  r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*("([^"]*)"|'([^']*)')''',
);

List<_Node> _parseHtml(String source) {
  // 注释整段丢弃：面板教程里有被注释掉的整节 HTML，
  // 正则先吃掉完整注释，再兜底吃掉未闭合的 `<!--` 到行尾/结尾。
  final cleaned = source.replaceAll(RegExp(r'<!--[\s\S]*?(?:-->|$)'), '');
  final root = _Node.element('#root', const {});
  final stack = <_Node>[root];
  var index = 0;

  void addText(String raw) {
    final text = _decodeEntities(raw).replaceAll(RegExp(r'\s+'), ' ');
    if (text.trim().isEmpty) {
      return;
    }
    stack.last.children.add(_Node.text(text));
  }

  for (final match in _tagPattern.allMatches(cleaned)) {
    if (match.start > index) {
      addText(cleaned.substring(index, match.start));
    }
    index = match.end;

    if (match.group(0)!.startsWith('<!--')) {
      continue;
    }
    final closing = match.group(1) == '/';
    final tag = match.group(2)!.toLowerCase();
    final attrs = _parseAttrs(match.group(3) ?? '');

    if (closing) {
      for (var i = stack.length - 1; i > 0; i--) {
        if (stack[i].tag == tag) {
          stack.removeRange(i, stack.length);
          break;
        }
      }
      continue;
    }

    final node = _Node.element(tag, attrs);
    stack.last.children.add(node);
    if (!_voidTags.contains(tag) && match.group(4) != '/') {
      stack.add(node);
    }
  }

  if (index < cleaned.length) {
    addText(cleaned.substring(index));
  }
  return root.children;
}

Map<String, String> _parseAttrs(String raw) {
  final attrs = <String, String>{};
  for (final match in _attrPattern.allMatches(raw)) {
    final value = match.group(3) ?? match.group(4) ?? '';
    attrs[match.group(1)!.toLowerCase()] = value;
  }
  return attrs;
}

String _decodeEntities(String raw) {
  if (!raw.contains('&')) {
    return raw;
  }
  return raw
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'");
}
