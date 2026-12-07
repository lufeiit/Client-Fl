import 'dart:convert';

/// 把面板里的 Markdown 教程转成和 HTML 教程同一套 `tutorial-section` 结构。
///
/// 用户前端的做法是：markdown-it 先渲染，再用一层 DOM 映射把常见 Markdown
/// 结构改成 `aria-number` / `aria-status` / `aria-style` / `img-pc` /
/// `buttonGroup`（见 EZ-THEME-R 的 `DocDetail.vue`）。客户端没有 DOM，
/// 这里在字符串层面做同一件事，之后交给 `HtmlDocView` 渲染，
/// 两种格式最终就共用一套卡片和排版。
String markdownToTutorialHtml(String source) {
  final text = source.replaceAll(RegExp(r'<!--[\s\S]*?(?:-->|$)'), '');
  final lines = const LineSplitter().convert(text);

  final buffer = StringBuffer();
  var sectionOpen = false;

  void openSection() {
    if (sectionOpen) {
      return;
    }
    buffer.write('<div class="tutorial-section">');
    sectionOpen = true;
  }

  void closeSection() {
    if (!sectionOpen) {
      return;
    }
    buffer.write('</div>');
    sectionOpen = false;
  }

  var index = 0;
  while (index < lines.length) {
    final start = index;
    final raw = lines[index];
    final line = raw.trimRight();

    if (line.trim().isEmpty) {
      index++;
      continue;
    }

    // 原始 HTML 块（教程里嵌的复制按钮、带样式说明块）原样透传：
    // 面板正文允许 HTML，EZ 也是 html:true 直接放行，转义会把标签当文字显示。
    if (RegExp(
      r'^<(div|table|p|ul|ol|h[1-6]|a|img)\b',
    ).hasMatch(line.trimLeft())) {
      openSection();
      final html = <String>[line];
      var index2 = index;
      // 单行即可闭合的常见写法优先；否则一直收到对应闭合标签。
      final lowered = line.toLowerCase();
      final tag = RegExp(r'^<([a-z0-9]+)').firstMatch(lowered)?.group(1) ?? '';
      if (!lowered.contains('</$tag>')) {
        index2++;
        while (index2 < lines.length) {
          html.add(lines[index2]);
          if (lines[index2].toLowerCase().contains('</$tag>')) {
            break;
          }
          index2++;
        }
      }
      buffer.write(html.join('\n'));
      index = index2 + 1;
      continue;
    }

    // 代码块先整体收走，内部不再做行内处理。
    if (line.trimLeft().startsWith('```')) {
      final code = <String>[];
      index++;
      while (index < lines.length &&
          !lines[index].trimLeft().startsWith('```')) {
        code.add(lines[index]);
        index++;
      }
      if (index < lines.length) {
        index++;
      }
      openSection();
      buffer.write('<pre><code>${_escape(code.join('\n'))}</code></pre>');
      continue;
    }

    // 章节标题：`##` 是教程的一节，转成 h1（竖条标题）。
    final h2 = RegExp(r'^##\s+(.*)$').firstMatch(line);
    if (h2 != null) {
      closeSection();
      openSection();
      buffer.write('<h1>${_inline(h2.group(1)!)}</h1>');
      index++;
      continue;
    }
    final h1 = RegExp(r'^#\s+(.*)$').firstMatch(line);
    if (h1 != null) {
      closeSection();
      openSection();
      buffer.write('<h1>${_inline(h1.group(1)!)}</h1>');
      index++;
      continue;
    }
    final h3 = RegExp(r'^###+\s+(.*)$').firstMatch(line);
    if (h3 != null) {
      openSection();
      buffer.write('<h3>${_inline(h3.group(1)!)}</h3>');
      index++;
      continue;
    }

    // 提示条：`> [!TIP] ...` 连续引用行合成一条提示。
    if (line.trimLeft().startsWith('>')) {
      final quoted = <String>[];
      while (index < lines.length && lines[index].trimLeft().startsWith('>')) {
        quoted.add(lines[index].trimLeft().replaceFirst(RegExp(r'^>\s?'), ''));
        index++;
      }
      openSection();
      buffer.write(_callout(quoted));
      continue;
    }

    // 有序列表：每项一个 aria-number 行（对应 EZ 的蓝色圆形序号）。
    if (RegExp(r'^\d+\.\s+').hasMatch(line)) {
      openSection();
      var number = 0;
      while (index < lines.length) {
        final item = RegExp(
          r'^\d+\.\s+(.*)$',
        ).firstMatch(lines[index].trimRight());
        if (item == null) {
          break;
        }
        number++;
        buffer.write('<p aria-number="$number">${_inline(item.group(1)!)}</p>');
        index++;
        // 列表项后紧跟的续行（缩进文本）并入同一项。
        while (index < lines.length) {
          final next = lines[index];
          if (next.trim().isEmpty || RegExp(r'^\d+\.\s+').hasMatch(next)) {
            break;
          }
          if (next.startsWith('  ') || next.startsWith('\t')) {
            buffer.write(''); // 已由上一行包含
            index++;
            continue;
          }
          break;
        }
      }
      continue;
    }

    // 无序列表。
    if (RegExp(r'^[-*]\s+').hasMatch(line)) {
      openSection();
      buffer.write('<ul>');
      while (index < lines.length) {
        final item = RegExp(
          r'^[-*]\s+(.*)$',
        ).firstMatch(lines[index].trimRight());
        if (item == null) {
          break;
        }
        buffer.write('<li>${_inline(item.group(1)!)}</li>');
        index++;
      }
      buffer.write('</ul>');
      continue;
    }

    // 表格：表头含「按钮」「链接」的转按钮组，其余按普通表格渲染。
    if (line.trimLeft().startsWith('|')) {
      final rows = <List<String>>[];
      while (index < lines.length && lines[index].trim().startsWith('|')) {
        final cells = lines[index]
            .trim()
            .replaceAll(RegExp(r'^\|'), '')
            .replaceAll(RegExp(r'\|$'), '')
            .split('|')
            .map((cell) => cell.trim())
            .toList();
        if (!cells.every((cell) => RegExp(r'^:?-{2,}:?$').hasMatch(cell))) {
          rows.add(cells);
        }
        index++;
      }
      openSection();
      buffer.write(_table(rows));
      continue;
    }

    // 「截图组(N 张)」是给写稿人看的批注，客户端不显示这行。
    if (RegExp(
      r'^\*{0,2}\s*截图组\s*[（(]?\s*\d+\s*张\s*[)）]?\s*\*{0,2}$',
    ).hasMatch(line.trim())) {
      index++;
      continue;
    }

    // 单独成行的图片：连续图片包成 img-pc（两列）。
    if (RegExp(r'^!\[[^\]]*\]\([^)]+\)').hasMatch(line)) {
      openSection();
      buffer.write('<div aria-label="img-pc">');
      while (index < lines.length) {
        final image = RegExp(
          r'^!\[([^\]]*)\]\(([^)]+)\)',
        ).firstMatch(lines[index].trim());
        if (image == null) {
          break;
        }
        buffer.write(
          '<img src="${_escapeAttr(image.group(2)!)}" '
          'alt="${_escapeAttr(image.group(1)!)}">',
        );
        index++;
      }
      buffer.write('</div>');
      continue;
    }

    if (RegExp(r'^---+$').hasMatch(line.trim())) {
      // 与 EZ 一致：--- 是章节分隔，不渲染可见横线；只收尾当前分区，
      // 下一段真正有内容时再开新卡，避免连续分隔行切出空卡片。
      closeSection();
      index++;
      continue;
    }

    // 普通段落：连续非空行并成一段，行间保留换行。
    final paragraph = <String>[];
    while (index < lines.length) {
      final next = lines[index].trimRight();
      if (next.trim().isEmpty ||
          RegExp(r'^#{1,6}\s').hasMatch(next) ||
          next.trimLeft().startsWith('>') ||
          RegExp(r'^\d+\.\s+').hasMatch(next) ||
          RegExp(r'^[-*]\s+').hasMatch(next) ||
          next.trim().startsWith('|') ||
          RegExp(r'^---+$').hasMatch(next.trim()) ||
          next.trimLeft().startsWith('```')) {
        break;
      }
      paragraph.add(next);
      index++;
    }
    if (paragraph.isNotEmpty) {
      openSection();
      buffer.write('<p>${_inline(paragraph.join('\n'))}</p>');
    }
    // 兜底：这一轮如果什么都没消费（行首缩进的表格/列表等边界情况），
    // 也必须前进，否则页面会卡死在这一行。
    if (index == start) {
      openSection();
      buffer.write('<p>${_inline(line.trim())}</p>');
      index++;
    }
  }

  closeSection();
  return buffer.toString();
}

/// 引用块：首行是 `[!TYPE]` 时按提示条渲染，其余按普通引用。
String _callout(List<String> lines) {
  if (lines.isEmpty) {
    return '';
  }
  final match = RegExp(
    r'^\[!(TIP|NOTE|WARNING|IMPORTANT)\]\s*(.*)$',
  ).firstMatch(lines.first.trim());
  if (match == null) {
    final body = lines
        .where((line) => line.trim().isNotEmpty)
        .map(_inline)
        .join('<br>');
    return '<blockquote>$body</blockquote>';
  }
  final status = switch (match.group(1)) {
    'TIP' => 'success',
    'WARNING' || 'IMPORTANT' => 'error',
    _ => 'warning',
  };
  final rest = <String>[
    if ((match.group(2) ?? '').trim().isNotEmpty) match.group(2)!.trim(),
    ...lines.skip(1),
  ].where((line) => line.trim().isNotEmpty).toList();
  return '<p aria-status="$status">${rest.map(_inline).join('<br>')}</p>';
}

String _table(List<List<String>> rows) {
  if (rows.isEmpty) {
    return '';
  }
  final header = rows.first;
  final labelIndex = header.indexWhere((cell) => cell.contains('按钮'));
  final urlIndex = header.indexWhere((cell) => cell.contains('链接'));
  if (labelIndex >= 0 && urlIndex >= 0) {
    final buttons = <String>[];
    for (final row in rows.skip(1)) {
      if (row.length <= urlIndex) {
        continue;
      }
      final rawUrl = row[urlIndex];
      final urlMatch = RegExp(r'\((https?://[^)]+)\)').firstMatch(rawUrl);
      final url = urlMatch?.group(1) ?? rawUrl.replaceAll('`', '').trim();
      if (!url.startsWith('http')) {
        continue;
      }
      final label = row[labelIndex].replaceAll(RegExp(r'[`*]'), '').trim();
      if (label.isEmpty) {
        continue;
      }
      buttons.add(
        '<span aria-label="button" data-url="${_escapeAttr(url)}">'
        '${_escape(label)}</span>',
      );
    }
    if (buttons.isNotEmpty) {
      return '<div aria-label="buttonGroup">${buttons.join()}</div>';
    }
  }
  final buffer = StringBuffer('<table>');
  for (var i = 0; i < rows.length; i++) {
    buffer.write('<tr>');
    for (final cell in rows[i]) {
      final tag = i == 0 ? 'th' : 'td';
      buffer.write('<$tag>${_inline(cell)}</$tag>');
    }
    buffer.write('</tr>');
  }
  buffer.write('</table>');
  return buffer.toString();
}

/// 行内标记：`%%蓝%%`、`!!红!!`、`**黑粗**`、`` `代码` ``、`[文字](链接)`。
String _inline(String text) {
  final placeholders = <String>[];

  String protect(String value) {
    placeholders.add(value);
    return '\u0000${placeholders.length - 1}\u0000';
  }

  var content = text.replaceAllMapped(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    (_) => protect('<br>'),
  );
  content = content.replaceAllMapped(
    RegExp(r'<img[^>]*src="([^"]+)"[^>]*>', caseSensitive: false),
    (match) => protect('<img src="${_escapeAttr(match.group(1)!)}">'),
  );
  content = _escape(content);

  content = content
      .replaceAllMapped(
        RegExp(r'%%([^%]+)%%'),
        (m) => '<span aria-style="primary">${m.group(1)}</span>',
      )
      .replaceAllMapped(
        RegExp(r'!!([^!]+)!!'),
        (m) => '<span aria-style="red">${m.group(1)}</span>',
      )
      .replaceAllMapped(
        RegExp(r'\*\*([^*]+)\*\*'),
        (m) => '<span aria-style="bold">${m.group(1)}</span>',
      )
      .replaceAllMapped(
        RegExp(r'`([^`]+)`'),
        (m) => '<code>${m.group(1)}</code>',
      )
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\((https?://[^)]+)\)'),
        (m) => '<a href="${_escapeAttr(m.group(2)!)}">${m.group(1)}</a>',
      );

  content = content.replaceAllMapped(
    RegExp('\u0000(\\d+)\u0000'),
    (match) => placeholders[int.parse(match.group(1)!)],
  );
  return content;
}

String _escape(String value) {
  return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

String _escapeAttr(String value) {
  return _escape(value).replaceAll('"', '&quot;');
}
