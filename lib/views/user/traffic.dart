import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/support/inline_notice.dart';
import 'package:fl_clash/views/support/panel_card.dart';
import 'package:fl_clash/views/support/sheet_page.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';

/// 流量明细（对齐二开）：计算公式说明、本月总用量与进度、每日流量、签到记录。
Future<void> showTrafficPage(BuildContext context) {
  return openSheetPage<void>(context, const _TrafficPage());
}

class _TrafficPage extends StatefulWidget {
  const _TrafficPage();

  @override
  State<_TrafficPage> createState() => _TrafficPageState();
}

class _TrafficPageState extends State<_TrafficPage>
    with InlineNoticeMixin<_TrafficPage> {
  List<Map<String, dynamic>> _days = const [];
  List<Map<String, dynamic>>? _checkins;
  num _used = 0;
  num _total = 0;
  num _upload = 0;
  num _download = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final sub = await SiteApi.getSubscribe();
      final logs = await SiteApi.trafficLog();
      List<Map<String, dynamic>>? checkins;
      try {
        checkins = await SiteApi.checkinLog();
      } catch (_) {
        checkins = null;
      }
      if (!mounted) return;

      final byDay = <String, List<num>>{};
      final rates = <String, num>{};
      for (final log in logs) {
        final at = _num(log['record_at']).toInt();
        if (at <= 0) continue;
        final time = DateTime.fromMillisecondsSinceEpoch(at * 1000);
        final key = '${time.year}-${_two(time.month)}-${_two(time.day)}';
        final entry = byDay.putIfAbsent(key, () => [0, 0]);
        entry[0] += _num(log['u']);
        entry[1] += _num(log['d']);
        final rate = _num(log['server_rate'], fallback: 1);
        if (rate > (rates[key] ?? 0)) {
          rates[key] = rate;
        }
      }
      final days = byDay.entries.toList()
        ..sort((a, b) => b.key.compareTo(a.key));

      final upload = _num(sub['u']);
      final download = _num(sub['d']);
      setState(() {
        _upload = upload;
        _download = download;
        _used = upload + download;
        _total = _num(sub['transfer_enable']);
        _days = [
          for (final item in days)
            {
              'date': item.key,
              'u': item.value[0],
              'd': item.value[1],
              'rate': rates[item.key] ?? 1,
            },
        ];
        _checkins = checkins;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showNotice(userFacingErrorMessage(e, context.appLocalizations));
    }
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// 面板经 MySQL 返回的数值字段可能是字符串，统一解析。
  static num _num(Object? value, {num fallback = 0}) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value) ?? fallback;
    return fallback;
  }

  static String _fmtBytes(num? bytes) {
    final value = bytes ?? 0;
    if (value == 0) return '0 B';
    final negative = value < 0;
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = value.abs().toDouble();
    var index = 0;
    while (size >= 1024 && index < units.length - 1) {
      size /= 1024;
      index++;
    }
    final text = '${size.toStringAsFixed(size >= 100 ? 0 : 1)} ${units[index]}';
    return negative ? '-$text' : text;
  }

  static String _checkinType(int? type) {
    final l10n = currentAppLocalizations;
    return type == 2 ? l10n.luckyCheckinType : l10n.normalCheckin;
  }

  static String _fmtCheckinTraffic(num? traffic) {
    final value = traffic ?? 0;
    if (value >= 0) return '+${_fmtBytes(value)}';
    return currentAppLocalizations.luckyCheckinResult(_fmtBytes(value.abs()));
  }

  static String _fmtCheckinDay(num? ts) {
    if (ts == null || ts <= 0) return '--';
    final time = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
    return '${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final percent = _total > 0 ? (_used / _total).clamp(0.0, 1.0) : 0.0;
    return SheetPageScaffold(
      title: l10n.trafficDetails,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                PanelCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Text(
                    l10n.trafficCalcFormula,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 14),
                PanelCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Text(
                        '${_fmtBytes(_used)} / ${_fmtBytes(_total)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.title2.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: percent,
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${l10n.upLabel}${_fmtBytes(_upload)} · '
                        '${l10n.downLabel}${_fmtBytes(_download)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.monthlyDailyTraffic,
                  style: AppTextStyle.callout.of(context, emphasized: true),
                ),
                const SizedBox(height: 10),
                if (_days.isEmpty)
                  Center(
                    child: Text(
                      l10n.noDailyTraffic,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                else
                  PanelCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        for (final day in _days)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    day['date'] as String,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.callout.of(context),
                                  ),
                                ),
                                if ((day['rate'] as num) != 1) ...[
                                  Text(
                                    '×${day['rate']}',
                                    style: AppTextStyle.footnote
                                        .of(context)
                                        .copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Text(
                                  '↑ ${_fmtBytes(day['u'] as num)}',
                                  style: AppTextStyle.footnote
                                      .of(context)
                                      .copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '↓ ${_fmtBytes(day['d'] as num)}',
                                  style: AppTextStyle.footnote
                                      .of(context)
                                      .copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  l10n.checkinRecords,
                  style: AppTextStyle.callout.of(context, emphasized: true),
                ),
                const SizedBox(height: 10),
                if (_checkins == null || _checkins!.isEmpty)
                  Center(
                    child: Text(
                      l10n.noCheckinRecords,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                else
                  PanelCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        for (final item in _checkins!)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _fmtCheckinDay(
                                          item['created_at'] as num?,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyle.callout.of(context),
                                      ),
                                    ),
                                    Text(
                                      _checkinType(
                                        (item['type'] as num?)?.toInt(),
                                      ),
                                      style: AppTextStyle.footnote
                                          .of(context)
                                          .copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _fmtCheckinTraffic(
                                        item['traffic'] as num?,
                                      ),
                                      style: AppTextStyle.footnote
                                          .of(context)
                                          .copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: _num(item['traffic']) >= 0
                                                ? colorScheme.primary
                                                : colorScheme.error,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item['message']?.toString() ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyle.caption1
                                            .of(context)
                                            .copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    Text(
                                      '${l10n.remainingPrefix}'
                                      '${_fmtBytes(item['after_remaining'] as num?)}',
                                      style: AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
