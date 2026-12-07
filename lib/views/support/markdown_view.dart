import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// 知识库文章的轻量 Markdown 渲染。
///
/// 面板的教程正文是 Markdown + 站点自定义标记：
/// `%%次要说明%%`、`!!重点警告!!`、GitHub 风格的 `> [!TIP]` 提示块，
/// 以及少量内联 HTML（`<br>`、`<img>`）。这里按行渲染，覆盖教程实际用到的
/// 语法，不引入完整的 Markdown 依赖。
class LiteMarkdown extends StatelessWidget {
  const LiteMarkdown(this.source, {super.key, this.baseUrl = ''});

  /// 站点根地址：正文里的图片多为 `/3000/xxx.png` 这类相对路径。
  final String baseUrl;

  final String source;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    final lines = source.split('\n');
    var index = 0;
    while (index < lines.length) {
      final line = lines[index];
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        index++;
        continue;
      }
      if (trimmed == '---' || trimmed == '***') {
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(
              height: 1,
              color: context.colorScheme.outlineVariant,
            ),
          ),
        );
        index++;
        continue;
      }
      final heading = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(trimmed);
      if (heading != null) {
        final level = heading.group(1)!.length;
        // 字号与间距对齐用户前端（EZ-THEME-R 的 doc-body）：
        // h1 2.2 / h2 1.8 / h3 1.5 / h4 1.25 rem，标题上方留白更大。
        final style = switch (level) {
          1 => AppTextStyle.title1,
          2 => AppTextStyle.title2,
          3 => AppTextStyle.title3,
          _ => AppTextStyle.callout,
        };
        final top = switch (level) {
          1 => 24.0,
          2 => 20.0,
          3 => 16.0,
          _ => 12.0,
        };
        final bottom = switch (level) {
          1 => 8.0,
          2 => 6.0,
          _ => 4.0,
        };
        final headingText = Text.rich(
          TextSpan(children: _inline(context, heading.group(2)!)),
          style: style.of(context, emphasized: true),
        );
        // 标题外观与 HTML 教程一致：h1 左右竖条、h2 粗下划线、h3 居中。
        final Widget headingWidget;
        if (level == 1) {
          final bar = context.colorScheme.onSurface;
          headingWidget = IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 5, color: bar),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: headingText,
                  ),
                ),
                Container(width: 5, color: bar),
              ],
            ),
          );
        } else if (level == 2) {
          headingWidget = Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.only(bottom: 2),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: context.colorScheme.onSurface,
                    width: 3,
                  ),
                ),
              ),
              child: headingText,
            ),
          );
        } else if (level == 3) {
          headingWidget = Align(
            alignment: Alignment.center,
            child: headingText,
          );
        } else {
          headingWidget = headingText;
        }
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: top, bottom: bottom),
            child: headingWidget,
          ),
        );
        index++;
        continue;
      }
      if (trimmed.startsWith('>')) {
        final quote = <String>[];
        while (index < lines.length && lines[index].trim().startsWith('>')) {
          quote.add(lines[index].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          index++;
        }
        blocks.add(_callout(context, quote));
        continue;
      }
      if (RegExp(r'^!\[[^\]]*\]\([^)]+\)').hasMatch(trimmed)) {
        final match = RegExp(r'^!\[[^\]]*\]\(([^)]+)\)').firstMatch(trimmed)!;
        blocks.add(_image(context, match.group(1)!));
        index++;
        continue;
      }
      if (trimmed.startsWith('```')) {
        final code = <String>[];
        index++;
        while (index < lines.length && !lines[index].trim().startsWith('```')) {
          code.add(lines[index]);
          index++;
        }
        if (index < lines.length) index++;
        blocks.add(_code(context, code.join('\n')));
        continue;
      }
      if (trimmed.startsWith('|')) {
        final rows = <String>[];
        while (index < lines.length && lines[index].trim().startsWith('|')) {
          rows.add(lines[index].trim());
          index++;
        }
        blocks.add(_table(context, rows));
        continue;
      }
      final listMatch = RegExp(r'^(\d+\.|[-*])\s+(.*)$').firstMatch(trimmed);
      if (listMatch != null) {
        final ordered = RegExp(r'^\d').hasMatch(listMatch.group(1)!);
        final number = ordered
            ? '${RegExp(r'^(\d+)').firstMatch(listMatch.group(1)!)!.group(1)}. '
            : '• ';
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 5, left: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(number, style: AppTextStyle.callout.of(context)),
                ),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: _inline(context, listMatch.group(2)!)),
                    style: AppTextStyle.callout.of(context),
                  ),
                ),
              ],
            ),
          ),
        );
        index++;
        continue;
      }
      // 普通段落：把连续的非空行并成一段。
      final paragraph = <String>[];
      while (index < lines.length) {
        final next = lines[index].trim();
        if (next.isEmpty ||
            next.startsWith('>') ||
            RegExp(r'^#{1,4}\s').hasMatch(next) ||
            RegExp(r'^(\d+\.|[-*])\s+').hasMatch(next) ||
            next == '---' ||
            next.startsWith('|') ||
            RegExp(r'^!\[[^\]]*\]\([^)]+\)').hasMatch(next)) {
          break;
        }
        paragraph.add(next);
        index++;
      }
      if (paragraph.isNotEmpty) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text.rich(
              TextSpan(children: _inline(context, paragraph.join('\n'))),
              // 与 EZ 一致：正文 1.2rem、行高 1.8。
              style: AppTextStyle.callout.of(context).copyWith(height: 1.8),
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  Widget _callout(BuildContext context, List<String> lines) {
    String? marker;
    String? title;
    if (lines.isNotEmpty) {
      final match = RegExp(
        r'^\[!(TIP|NOTE|WARNING|IMPORTANT)\]\s*(.*)$',
      ).firstMatch(lines.first.trim());
      if (match != null) {
        marker = match.group(1);
        final rest = match.group(2) ?? '';
        title = rest.isEmpty ? null : rest;
        lines = lines.sublist(1);
      }
    }
    // 配色对齐用户前端（EZ 的 tutorial 提示条）：TIP 绿、NOTE 黄、WARNING 红。
    final kind = switch (marker) {
      'TIP' => 'TIP',
      'WARNING' || 'IMPORTANT' => 'WARNING',
      _ => 'NOTE',
    };
    final (background, accent) = switch (kind) {
      'TIP' => (const Color(0xFFF0FFF4), const Color(0xFF00C48C)),
      'WARNING' => (const Color(0xFFFFE3E3), const Color(0xFFFF4D4F)),
      _ => (const Color(0xFFFFFCD9), const Color(0xFFFBE900)),
    };
    const foreground = Color(0xFF1A1A1A);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: BoxDecoration(
          color: background,
          border: Border(left: BorderSide(color: accent, width: 4)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              if (title != null) ...[
                TextSpan(
                  children: _inline(context, title, color: foreground),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const TextSpan(text: '\n'),
              ],
              ..._inline(context, lines.join('\n'), color: foreground),
            ],
          ),
          style: AppTextStyle.footnote.of(context).copyWith(color: foreground),
        ),
      ),
    );
  }

  Widget _code(BuildContext context, String code) {
    if (code.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: SelectableText(
          code,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(fontFamily: 'monospace'),
        ),
      ),
    );
  }

  Widget _table(BuildContext context, List<String> rows) {
    final cells = rows.map((row) {
      final trimmed = row.trim();
      final inner = trimmed.substring(1, trimmed.length - 1);
      return inner.split('|').map((cell) => cell.trim()).toList();
    }).toList();
    final body = <List<String>>[];
    for (var i = 0; i < cells.length; i++) {
      final row = cells[i];
      final isDivider = row.every(
        (cell) => RegExp(r'^:?-{2,}:?$').hasMatch(cell),
      );
      if (isDivider) continue;
      body.add(row);
    }
    if (body.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < body.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
              decoration: BoxDecoration(
                color: i == 0 ? context.colorScheme.surfaceContainerHigh : null,
                border: Border(
                  bottom: BorderSide(color: context.colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final cell in body[i])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text.rich(
                          TextSpan(children: _inline(context, cell)),
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(
                                fontWeight: i == 0
                                    ? FontWeight.w600
                                    : FontWeight.w400,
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

  Widget _image(BuildContext context, String url) {
    final resolved = _resolveImageUrl(url);
    if (resolved.isEmpty) {
      return const SizedBox.shrink();
    }
    final uri = Uri.tryParse(resolved);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          resolved,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Text(
            url,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }

  /// 相对路径图片按站点根拼；已经是 http(s) 的直接用。
  String _resolveImageUrl(String raw) {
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
    final base = baseUrl.trim();
    if (base.isEmpty) {
      return '';
    }
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return value.startsWith('/') ? '$trimmed$value' : '$trimmed/$value';
  }

  /// 行内标记：`%%次要%%`、`!!警告!!`、`**加粗**`、`[文字](链接)`、`<br>`。
  List<InlineSpan> _inline(BuildContext context, String text, {Color? color}) {
    final content = text
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'%%([\s\S]*?)%%|!!([\s\S]*?)!!|\*\*([\s\S]*?)\*\*|`([^`]+)`|\[([^\]]+)\]\(([^)]+)\)',
    );
    var last = 0;
    for (final match in pattern.allMatches(content)) {
      if (match.start > last) {
        spans.add(TextSpan(text: content.substring(last, match.start)));
      }
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: match.group(1),
            style: TextStyle(
              color: color ?? context.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2),
            style: TextStyle(
              color: color ?? context.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      } else if (match.group(3) != null) {
        spans.add(
          TextSpan(
            text: match.group(3),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      } else if (match.group(4) != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: context.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                match.group(4)!,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(fontFamily: 'monospace'),
              ),
            ),
          ),
        );
      } else if (match.group(5) != null && match.group(6) != null) {
        final url = match.group(6)!;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () {
                final uri = Uri.tryParse(url);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: Text(
                match.group(5)!,
                style: AppTextStyle.callout
                    .of(context)
                    .copyWith(
                      color: context.colorScheme.primary,
                      decoration: TextDecoration.underline,
                    ),
              ),
            ),
          ),
        );
      }
      last = match.end;
    }
    if (last < content.length) {
      spans.add(TextSpan(text: content.substring(last)));
    }
    return spans;
  }
}
