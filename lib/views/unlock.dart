import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';

/// 解锁服务（运行时从节点 `unlock_result` 动态收集，与用户前端 EZ-THEME-R 一致）。
class _UnlockService {
  final String group;
  final String key;
  final String label;
  final List<String> aliases;
  int hits = 0;
  final Set<String> regions = <String>{};

  _UnlockService(this.group, this.key, this.label, [this.aliases = const []]);
}

/// 订阅分流分组：筛选栏固定显示这些项（未解锁也显示），顺序与
/// `custom.lfexp.yaml` 的 proxy-groups 对齐。
const List<String> _subscriptionOrder = <String>[
  'media:netflix',
  'media:disney_plus',
  'media:youtube_premium',
  'media:tiktok',
  'media:max',
  'media:bilibili_anime',
  'ai:openai_chatgpt',
  'ai:microsoft_copilot',
  'ai:google_gemini',
  'ai:anthropic_claude',
];

const Map<String, String> _subscriptionLabels = <String, String>{
  'media:netflix': 'Netflix',
  'media:disney_plus': 'Disney',
  'media:youtube_premium': 'YouTube',
  'media:tiktok': 'TikTok',
  'media:max': 'HboMax',
  'media:bilibili_anime': 'BiliBili港澳台',
  'ai:openai_chatgpt': 'ChatGPT',
  'ai:microsoft_copilot': 'Copilot',
  'ai:google_gemini': 'Gemini',
  'ai:anthropic_claude': 'Claude',
};

/// 检测脚本历史上用过的字段名，归一到同一服务。
const Map<String, List<String>> _serviceAliases = <String, List<String>>{
  'microsoft_copilot': ['bing_region', 'copilot'],
  'openai_chatgpt': ['chatgpt', 'openai'],
  'anthropic_claude': ['claude', 'anthropic'],
};

/// 行内展示顺序（先固定项，其余按名称）。
const List<String> _pinnedMedia = <String>[
  'netflix',
  'disney_plus',
  'dazn',
  'amazon_prime_video',
  'youtube_premium',
  'tiktok',
  'spotify_registration',
];

const List<String> _pinnedAi = <String>[
  'microsoft_copilot',
  'openai_chatgpt',
  'google_gemini',
  'anthropic_claude',
  'mistral_ai',
  'quora_poe',
  'perplexity_ai',
  'x_ai_grok',
];

String _canonicalKey(String key) {
  for (final entry in _serviceAliases.entries) {
    if (entry.key == key || entry.value.contains(key)) return entry.key;
  }
  return key;
}

String _regionCode(Map<String, dynamic> node) {
  final name = (node['name'] as String?) ?? '';
  final match = RegExp(r'^([A-Za-z]{2})\b').firstMatch(name);
  return match?.group(1)?.toUpperCase() ?? '';
}

String _nodeId(Map<String, dynamic> node) {
  final id = node['id']?.toString();
  if (id != null && id.isNotEmpty) return id;
  return (node['name'] as String?) ?? '';
}

Map<String, dynamic> _unlockOf(Map<String, dynamic> server) {
  final result = server['unlock_result'];
  return result is Map<String, dynamic> ? result : const {};
}

Future<void> showUnlockPage(BuildContext context) {
  return openSheetPage<void>(context, const _UnlockPage());
}

class _UnlockPage extends StatefulWidget {
  const _UnlockPage();

  @override
  State<_UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<_UnlockPage>
    with InlineNoticeMixin<_UnlockPage> {
  List<Map<String, dynamic>> _nodes = const [];
  bool _loading = true;
  // 筛选：单选 / 多选（与用户前端解锁视图一致），空表示不过滤。
  String _mode = 'single';
  final List<String> _serviceKeys = [];
  bool _mediaExpanded = false;
  // 服务目录：key -> 服务（hits / 地区 / 展示名）。
  Map<String, _UnlockService> _catalog = const {};
  // 节点 -> 已解锁服务 key，预先算好，筛选时只查 Set。
  Map<String, Set<String>> _nodeKeys = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final servers = await SiteApi.servers();
      if (!mounted) return;
      setState(() {
        // 与二开一致：列出全部节点，没有检测数据的行显示「暂无」。
        _nodes = servers;
        _buildCatalog();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  /// 一次遍历统计每个服务的命中节点数与出现地区；检测脚本新增项目会自动出现。
  void _buildCatalog() {
    final catalog = <String, _UnlockService>{};
    final nodeKeys = <String, Set<String>>{};
    for (final node in _nodes) {
      final unlock = _unlockOf(node);
      final region = _regionCode(node);
      final own = <String>{};
      for (final group in const ['media', 'ai']) {
        final bucket = unlock[group];
        if (bucket is! Map) continue;
        bucket.forEach((rawKey, rawItem) {
          final key = _canonicalKey(rawKey.toString());
          final item = rawItem is Map ? rawItem : null;
          final status = item?['status']?.toString().toLowerCase() ?? '';
          // Copilot 旧字段 bing_region 可能是 unknown，仍视为有结果。
          final unlocked =
              status == 'yes' ||
              (key == 'microsoft_copilot' && status == 'unknown');
          final service = catalog.putIfAbsent(
            key,
            () => _UnlockService(
              group,
              key,
              _labelFor(group, key, item),
              _serviceAliases[key] ?? const [],
            ),
          );
          if (!unlocked) return;
          own.add(key);
          service.hits += 1;
          if (region.isNotEmpty) service.regions.add(region);
        });
      }
      if (own.isNotEmpty) nodeKeys[_nodeId(node)] = own;
    }
    _catalog = catalog;
    _nodeKeys = nodeKeys;
  }

  static String _labelFor(
    String group,
    String key,
    Map<dynamic, dynamic>? item,
  ) {
    final pinned = _subscriptionLabels['$group:$key'];
    if (pinned != null) return pinned;
    final name = item?['name']?.toString().trim() ?? '';
    if (name.isNotEmpty && name.toLowerCase() != 'unknown') return name;
    return key;
  }

  /// 筛选栏：订阅分组固定项 + 出现在 2 个以上地区的全球性服务（按命中数降序）。
  List<_UnlockService> _filtersOf(String group) {
    final all = _catalog.values.where((s) => s.group == group).toList();
    final byKey = <String, _UnlockService>{for (final s in all) s.key: s};
    final preferred = <_UnlockService>[];
    for (final compound in _subscriptionOrder) {
      if (!compound.startsWith('$group:')) continue;
      final key = compound.substring(group.length + 1);
      final label = _subscriptionLabels[compound]!;
      final service = _UnlockService(
        group,
        key,
        label,
        _serviceAliases[key] ?? const [],
      );
      final found = byKey[key];
      if (found != null) {
        service.hits = found.hits;
        service.regions.addAll(found.regions);
      }
      preferred.add(service);
    }
    final pinned = preferred.map((s) => s.key).toSet();
    final rest =
        all
            .where((s) => !pinned.contains(s.key) && s.regions.length >= 2)
            .toList()
          ..sort((a, b) {
            final byHits = b.hits.compareTo(a.hits);
            return byHits != 0 ? byHits : a.label.compareTo(b.label);
          });
    return [...preferred, ...rest];
  }

  /// 行内展示：该节点实际解锁的全部服务，按固定项优先排序。
  List<_UnlockService> _rowServicesOf(String group) {
    final pinned = group == 'media' ? _pinnedMedia : _pinnedAi;
    final list = _catalog.values.where((s) => s.group == group).toList();
    list.sort((a, b) {
      final ai = pinned.indexOf(a.key);
      final bi = pinned.indexOf(b.key);
      final av = ai < 0 ? 9999 : ai;
      final bv = bi < 0 ? 9999 : bi;
      if (av != bv) return av - bv;
      return a.label.compareTo(b.label);
    });
    return list;
  }

  /// 某节点是否支持指定服务（按 key + 别名查 status == yes）。
  List<Map<String, dynamic>> get _visibleNodes {
    if (_serviceKeys.isEmpty) return _nodes;
    return _nodes.where((node) {
      final keys = _nodeKeys[_nodeId(node)];
      if (keys == null) return false;
      return _serviceKeys.every(keys.contains);
    }).toList();
  }

  void _toggleService(String key) {
    setState(() {
      final selected = _serviceKeys.contains(key);
      if (_mode == 'single') {
        _serviceKeys.clear();
        if (!selected) _serviceKeys.add(key);
      } else if (selected) {
        _serviceKeys.remove(key);
      } else {
        _serviceKeys.add(key);
      }
    });
  }

  String _checkedAt(Map<String, dynamic> server) {
    final node = _unlockOf(server)['node'];
    final at = node is Map ? (node['checked_at'] as num?)?.toInt() : null;
    if (at == null || at <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    return '${time.year}-${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final nodes = _visibleNodes;
    return SheetPageScaffold(
      title: l10n.unlockTitle,
      trailing: IconButton(
        icon: const GlyphIcon(AppGlyphs.refresh),
        tooltip: '刷新',
        onPressed: () => unawaited(_load()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildNotice(context),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_nodes.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  PromptTexts.text('unlock.emptyNodes', l10n.unlockNoNodes),
                  style: AppTextStyle.callout.of(context),
                ),
              ),
            )
          else if (nodes.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  PromptTexts.text('unlock.emptyMatched', l10n.unlockNoMatched),
                  style: AppTextStyle.callout.of(context),
                ),
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  // 与主题页/仪表盘同一套卡片：筛选栏和表格都在一张卡片里，
                  // 表头底色和行分隔线保留，卡片圆角由 PanelCard 裁切。
                  PanelCard(
                    padding: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                          child: _buildFilterBar(context),
                        ),
                        _UnlockTableHeader(
                          nodeLabel: l10n.unlockNodeName,
                          servicesLabel: l10n.unlockTableHeader,
                        ),
                        for (final node in nodes)
                          _UnlockRow(
                            node: node,
                            mediaServices: _rowServicesOf('media'),
                            aiServices: _rowServicesOf('ai'),
                            mediaLabel: l10n.unlockTableMedia,
                            aiLabel: 'AI',
                            noDataLabel: l10n.unlockNoData,
                            checkedAt: _checkedAt(node),
                            checkedAtLabel: l10n.unlockCheckedAt,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final l10n = context.appLocalizations;
    final media = _filtersOf('media');
    final ai = _filtersOf('ai');
    final collapsed = !_mediaExpanded && media.length > 8;
    final shownMedia = collapsed ? media.take(8).toList() : media;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _ModeChip(
              label: l10n.unlockModeSingle,
              selected: _mode == 'single',
              onTap: () => setState(() {
                _mode = 'single';
                if (_serviceKeys.length > 1) {
                  _serviceKeys.removeRange(1, _serviceKeys.length);
                }
              }),
            ),
            const SizedBox(width: 6),
            _ModeChip(
              label: l10n.unlockModeMultiple,
              selected: _mode == 'multiple',
              onTap: () => setState(() => _mode = 'multiple'),
            ),
            const Spacer(),
            Text(
              '${_visibleNodes.length}/${_nodes.length}',
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _FilterRow(
          label: l10n.unlockTableMedia,
          services: shownMedia,
          selectedKeys: _serviceKeys,
          onTap: _toggleService,
          trailing: media.length > 8
              ? _FilterToggle(
                  label: _mediaExpanded
                      ? l10n.unlockShowLess
                      : l10n.unlockShowMore,
                  onTap: () => setState(() => _mediaExpanded = !_mediaExpanded),
                )
              : null,
        ),
        const SizedBox(height: 6),
        _FilterRow(
          label: 'AI',
          services: ai,
          selectedKeys: _serviceKeys,
          onTap: _toggleService,
        ),
        if (_serviceKeys.isNotEmpty) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: _FilterToggle(
              label: l10n.unlockClearFilters,
              onTap: () => setState(_serviceKeys.clear),
            ),
          ),
        ],
      ],
    );
  }
}

/// 一行筛选：左侧分组名，右侧服务胶囊。
class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.label,
    required this.services,
    required this.selectedKeys,
    required this.onTap,
    this.trailing,
  });

  final String label;
  final List<_UnlockService> services;
  final List<String> selectedKeys;
  final void Function(String key) onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              label,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontWeight: FontWeight.w700,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final service in services)
                _ServiceChip(
                  label: service.label,
                  count: service.hits,
                  selected: selectedKeys.contains(service.key),
                  onTap: () => onTap(service.key),
                ),
              ?trailing,
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterToggle extends StatelessWidget {
  const _FilterToggle({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: colorScheme.primary.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.primary),
        ),
      ),
    );
  }
}

class _UnlockTableHeader extends StatelessWidget {
  const _UnlockTableHeader({
    required this.nodeLabel,
    required this.servicesLabel,
  });

  final String nodeLabel;
  final String servicesLabel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      ),
      child: Row(
        children: [
          SizedBox(
            width: _UnlockRow.nodeColumnWidth,
            child: Text(
              nodeLabel,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              servicesLabel,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 解锁表格行：左列节点名，右列「流媒体」+「AI」两段胶囊。
class _UnlockRow extends StatelessWidget {
  const _UnlockRow({
    required this.node,
    required this.mediaServices,
    required this.aiServices,
    required this.mediaLabel,
    required this.aiLabel,
    required this.noDataLabel,
    required this.checkedAt,
    required this.checkedAtLabel,
  });

  static const nodeColumnWidth = 110.0;

  final Map<String, dynamic> node;
  final List<_UnlockService> mediaServices;
  final List<_UnlockService> aiServices;
  final String mediaLabel;
  final String aiLabel;
  final String noDataLabel;
  final String checkedAt;
  final String checkedAtLabel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final name = (node['name'] as String?) ?? '';
    final media = mediaServices
        .map((s) => (s, _resultOf(node, s)))
        .where((pair) => pair.$2 != null)
        .map((pair) => (pair.$1, pair.$2!))
        .toList();
    final ai = aiServices
        .map((s) => (s, _resultOf(node, s)))
        .where((pair) => pair.$2 != null)
        .map((pair) => (pair.$1, pair.$2!))
        .toList();
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: nodeColumnWidth,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.callout
                        .of(context)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (checkedAt.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      checkedAt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _UnlockSection(
                  title: mediaLabel,
                  items: media,
                  noDataLabel: noDataLabel,
                ),
                Container(
                  height: 0.5,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  color: colorScheme.outlineVariant,
                ),
                _UnlockSection(
                  title: aiLabel,
                  items: ai,
                  noDataLabel: noDataLabel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Map<String, dynamic>? _resultOf(
    Map<String, dynamic> node,
    _UnlockService service,
  ) {
    final group = _unlockOf(node)[service.group];
    if (group is! Map) return null;
    for (final key in [service.key, ...service.aliases]) {
      final item = group[key];
      if (item is! Map) continue;
      final status = item['status']?.toString().toLowerCase() ?? '';
      if (status == 'yes' ||
          (service.key == 'microsoft_copilot' && status == 'unknown')) {
        return Map<String, dynamic>.from(item);
      }
    }
    return null;
  }
}

/// 分区：标题列 + 横向滚动服务胶囊。
class _UnlockSection extends StatelessWidget {
  const _UnlockSection({
    required this.title,
    required this.items,
    required this.noDataLabel,
  });

  final String title;
  final List<(_UnlockService, Map<String, dynamic>)> items;
  final String noDataLabel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 52,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              title,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    noDataLabel,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (service, value) in items)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _UnlockMark(service: service, value: value),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// 解锁标记胶囊：主题绿色底 + 服务名（有真实地区时追加）。
class _UnlockMark extends StatelessWidget {
  const _UnlockMark({required this.service, required this.value});

  final _UnlockService service;
  final Map<String, dynamic> value;

  @override
  Widget build(BuildContext context) {
    final region = _regionOfValue(value);
    final color = context.colorScheme.tertiary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 132),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        region.isNotEmpty ? '${service.label} $region' : service.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  /// 面板的 region 多为 "unknown"，只显示真实地区码。
  static String _regionOfValue(Map<String, dynamic> item) {
    final region = item['region']?.toString().trim() ?? '';
    if (region.isEmpty || region.toLowerCase() == 'unknown') return '';
    return region;
  }
}

/// 单选/多选模式切换 chip。
class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}

class _ServiceChip extends StatelessWidget {
  const _ServiceChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
