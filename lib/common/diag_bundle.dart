/// 桌面端一键诊断包（2026-10-29，从 iOS 线回流）。
///
/// 背景：用户反馈「登不上 / 订阅拉不到 / 节点连不上」时，我们只能靠用户导出的日志排查，
/// 而那份日志有两个门槛：
///  - 日志页（内存环形，导出带体积预算）：用户能导出，但没有「哪几行是关键失败」的筛选，
///    微信里发十几屏截图也说不清；
///  - 内核侧的失败行混在几千行流量/状态日志里：`lib/manager/core_manager.dart` 的 `onLog`
///    是内核日志进日志环的唯一入口（脱敏后 add 进 logsProvider），关键行靠人眼翻不出来。
/// 这里把「版本/开关状态头部 + 内核关键行摘要 + 日志环尾部」收成一个 txt（外加一份适合
/// 发微信的短摘要），用户点一下就能给我们。
///
/// 与 iOS 版（ios 分支 lib/common/diag_bundle.dart）的差别，全部有据：
///  * iOS 打包四处来源（日志环 / App Group app.log / extDiag.txt / Documents/vpnlog.txt）。
///    桌面**没有落盘日志文件**：`lib/common/print.dart:23-36` 只 debugPrint + 进日志环，
///    `:27-28` 的落盘（_writeIosLog → App Group logs/app.log）是 `system.isIOS` 专属分支；
///    导出时才写临时文件（lib/providers/app.dart:57-72）。所以桌面的"App 日志段"与
///    "内核摘要段"都取自同一个日志环，文件尾读取（_tailLines/_groupFile/_documentsFile）不搬。
///  * iOS 的「内核摘要」读 App Group extDiag.txt（内核 logf 被 Swift freopen 重定向过去的
///    文件）；桌面内核的 [LFEXP] 里走 mihomo 日志流的那部分（core/lfexp_dropidle_poll.go:50,54
///    的 log.Errorln/Infoln）经 onLog 直接进日志环，另一部分（core/Clash.Meta/transport/lfexp/
///    client.go:67-69 的 logf）写本进程 stderr、进不了环——要把它搬进环必须动内核契约，不搬。
///  * 采集起点窗口（DiagPolicy.collect_from / bootstrap）是 iOS 面板的采样开关语义；桌面的
///    账号级开关（core/diag_report_flag.dart）语义是「常开到我手动关」、没有窗口，
///    所以 `since` 参数保留但生产恒为 null，包头写明没有窗口。
///
/// 脱敏：整包逐行走 maskForReport（面板下发 log_plaintext 时保留原文，否则掩码；
/// 本地上报口径与本地显示口径已拆分，见 common/log_mask_mode.dart）。像主机名的串、IP 后两段、端口、token、
/// 设备 UUID、邮箱一律打掩）——诊断包会离开设备，这一步不能省。
library;

import 'dart:io';

import 'package:fl_clash/common/device_id.dart';
import 'package:fl_clash/common/log_mask_mode.dart';
import 'package:fl_clash/common/sensitive_domain.dart';
import 'package:fl_clash/core/diag_report_flag.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 内核诊断行的关键字（日志页摘要与诊断包共用一份，避免两处漂移）。
///
/// 全部是**失败类**标记（2026-10-26 iOS 侧补，桌面沿用）：排查时最想看到的不是「起来了」
/// 而是「为什么没连上」。`[LFEXP]` 保留：桌面内核 drop-idle 轮询用 mihomo 的 log 包写
/// `[LFEXP] drop-idle 触发…`（core/lfexp_dropidle_poll.go:50,54），会进日志环。
///
/// iOS 表里的 `kernel-limits` / `app-params` / `mem-guard` / `wire v2` / `[ext] startTunnel`
/// / `[SPEEDTEST]` 没有搬：它们由 iOS 专属内核路径写到 App Group extDiag 或 stderr
/// （桌面等价物要么不存在、要么走 client.go:67 的 os.Stderr 进不了日志环）。
const List<String> kKernelDigestKeys = [
  'timeout',
  'refused',
  'TLS handshake',
  'no such host',
  'lookup ',
  'connection reset',
  'unexpected status',
  'rejected',
  '[LFEXP]',
];

/// 从**尾部**往前挑关键行（按时间正序返回）。
///
/// 必须从尾部扫：要看的行（最近一次失败）在尾部，日志环动辄几千行。
/// 与 iOS 的差别：iOS 读 App Group extDiag.txt（Future + 文件 IO），桌面读的是日志环里
/// 已有的行（入参 [lines]，同步纯函数）——环里那一行的原文就是 payload。
List<String> collectKernelDigestLines(
  List<String> lines, {
  int maxLines = 40,
  DateTime? since,
}) {
  final picked = <String>[];
  for (var i = lines.length - 1; i >= 0 && picked.length < maxLines; i--) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    if (!kKernelDigestKeys.any((key) => line.contains(key))) continue;
    // 起点之前的一律不算（桌面生产 since 恒为 null，保留是为了与 iOS 口径对齐）。
    if (since != null) {
      final DateTime? st = parseLogStamp(line);
      if (st != null && st.isBefore(since)) continue;
    }
    picked.add(line.length > 300 ? line.substring(0, 300) : line);
  }
  return picked.reversed.map(maskForReport).toList();
}

/// 认两种日志时间前缀，返回**本机时间轴**上的时刻（认不出返回 null）。
///
///  - App 日志：`2026-10-27T01:30:28.427143 [APP] …` —— 不带偏移，按本机时间理解；
///  - 扩展 / 内核：`[2026-10-28 05:18:14 +0800] [ext] …` 或 `2026-10-28 05:18:14 +0800 …`
///    —— 带偏移的先化成 UTC 瞬间再转回本机时区，才能跟 App 的行放在同一条起点线上比。
/// 偏移只在行首 32 个字符里找：整行里 `+08:00` 这种串也可能出现在正文（端口、路径），
/// 全文找会认错。
DateTime? parseLogStamp(String line) {
  // 行首允许最多 3 个 `[tag]` 再遇到时间戳：内核自己写的行是
  // `[LFEXP] [2026-10-28 17:38:20.777 +0800] reality handshake …` —— 时间戳在第二个括号里。
  // 括号里的内容必须是纯 tag 字符（不含空格/冒号），所以 `[2026-10-28 05:18:14 +0800]` 这种
  // 时间戳自带括号的行不会被误当 tag 吃掉，老格式的解析路径一字不变。
  final m = RegExp(
    r'^\s*(?:\[[A-Za-z0-9_.\-]+\]\s*){0,3}\[?(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(line);
  if (m == null) return null;
  try {
    final int y = int.parse(m.group(1)!);
    final int mo = int.parse(m.group(2)!);
    final int d = int.parse(m.group(3)!);
    final int h = int.parse(m.group(4)!);
    final int mi = int.parse(m.group(5)!);
    final int sec = int.parse(m.group(6)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final String head = line.length > 32 ? line.substring(0, 32) : line;
    final off = RegExp(r'([+-])(\d{2}):?(\d{2})').firstMatch(head);
    if (off != null) {
      final int sign = off.group(1) == '-' ? -1 : 1;
      final Duration o = Duration(
        hours: int.parse(off.group(2)!) * sign,
        minutes: int.parse(off.group(3)!) * sign,
      );
      return DateTime.utc(y, mo, d, h, mi, sec).subtract(o).toLocal();
    }
    return DateTime(y, mo, d, h, mi, sec);
  } catch (_) {
    return null;
  }
}

/// 按采集起点过滤日志行（起点为 null 时原样返回）。
///
/// 没有时间的行（上一条被截断的续行、内核多行崩溃栈等）**跟着上一行的去留**，不单独判定：
/// 否则一份日志会被从中间啃掉几块，反而更难读。
class DiagSinceFilter {
  const DiagSinceFilter(this.kept, this.stale, this.followDeleted);
  final List<String> kept;
  final int stale; // 时间戳早于采集起点，被排除的行数（写进段标题的那个数）
  final int followDeleted; // 没有时间戳、跟着上一行被删的续行数（不算"起点之前"）
}

DiagSinceFilter filterSince(List<String> lines, DateTime? since) {
  if (since == null) return DiagSinceFilter(lines, 0, 0);
  final List<String> kept = <String>[];
  int stale = 0, follow = 0;
  bool prevKept = false, seenStamp = false;
  for (final String l in lines) {
    final DateTime? st = parseLogStamp(l);
    if (st == null) {
      if (!seenStamp || prevKept) {
        kept.add(l);
      } else {
        follow++;
      }
      continue;
    }
    seenStamp = true;
    if (st.isBefore(since)) {
      stale++;
      prevKept = false;
    } else {
      kept.add(l);
      prevKept = true;
    }
  }
  return DiagSinceFilter(kept, stale, follow);
}

/// 起点那行（给包头用）：带本机偏移，跟日志行的时间轴一致，好直接比对。
String diagSinceStamp(DateTime? since) {
  if (since == null) return 'none（当前没有采集窗口：本包只是这台设备最近日志的尾部）';
  final DateTime local = since.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final Duration off = local.timeZoneOffset;
  final int sign = off.isNegative ? -1 : 1;
  final Duration a = off.abs();
  final String hhmm =
      '${sign >= 0 ? '+' : '-'}${two(a.inHours)}${two(a.inMinutes % 60)}';
  return '${local.year}-${two(local.month)}-${two(local.day)}'
      'T${two(local.hour)}:${two(local.minute)}:${two(local.second)}$hhmm';
}

/// 上一段因「在采集起点之前」被排除的行数：拼在该段标题上，让看的人知道少在哪、不是没发生。
/// 每读一段之前先 resetSkip()，别把两段的数累到一起。
int _lastSkipped = 0;

void resetSkip() => _lastSkipped = 0;

String skipNote() => _lastSkipped > 0 ? '（采集起点之前排除 $_lastSkipped 行）' : '';

/// 内核（core/Clash.Meta）的版本：CI 以 `--dart-define=CORE_VERSION=<commit>` 传进来，写进诊断包
/// 包头。本地手构建没传就是空串、包里写 `-` —— 不猜，免得把上一版的 commit 当成本次的
/// （真机出问题时"哪一版内核"是第一要问的东西）。
const String kCoreVersion = String.fromEnvironment('CORE_VERSION');

/// 诊断头部：版本 / 构建号 / 上报开关状态 / 系统版本 / 设备指纹前缀。
///
/// 这几行决定我们拿到日志后的第一判断——哪个版本、上报开关有没有生效、是不是这台设备
/// （指纹前缀与面板侧对得上才对得上账号）。
///
/// 与 iOS 版头部的差别（iOS 版见 ios 分支 `_diagHeader`）：
///  * `diag_build / diag_active / diag_remote`（iOS 三层开关）换成桌面现成判据
///    `diag_report=${DiagReport.userEnabled}`（core/diag_report_flag.dart）；
///  * `log_mask=` 一行与 iOS 同款：桌面 SensitiveDomains 同样有「调试明文」开关
///    （sensitive_domain.dart:664 的 maskEnabled，默认开=掩码；桌面暂无设置页入口，
///    开发者可经 setMaskEnabled 关掉）；
///  * 没有 `legacy=` 行：桌面 common/device_id.dart 没有 getLegacyDeviceId（只有
///    getLocalDeviceId + deviceIdDerivationSource，:32/:153）；
///  * 没有 `collect_from/reason/until` 三行：桌面开关没有采集窗口语义（见文件头），
///    包头也不放假的窗口，`collect_from` 恒为 none 并写明含义。
Future<String> _diagHeader({required String appName}) async {
  String version = '?', build = '?';
  try {
    final info = await PackageInfo.fromPlatform();
    version = info.version;
    build = info.buildNumber;
  } catch (_) {}
  String id = '';
  try {
    id = await getLocalDeviceId();
  } catch (_) {}
  final head = <String>[
    'app=$appName version=$version(${build.isEmpty ? '-' : build})',
    // 打包时刻（本机时区、与日志行同一套写法）。面板那边只有"到达时间"，于是几小时前打的包
    // 补传上来之后长得像刚采的（iOS 侧真机实测 16:10 打包、20:19 补传）。
    'build_at=${diagSinceStamp(DateTime.now())}',
    // 哪一版内核（CI 传入，见 kCoreVersion）。
    'core_version=${kCoreVersion.isEmpty ? '-' : kCoreVersion}',
    'release_mode=${kReleaseMode ? 'release' : 'debug'} '
        'diag_report=${DiagReport.userEnabled}',
    'os=${Platform.operatingSystem}-${Platform.operatingSystemVersion}',
    'device_id=${id.isEmpty ? '-' : id.substring(0, id.length > 12 ? 12 : id.length)}… '
        'src=${deviceIdDerivationSource()}',
    // 收这份报告的人要先知道它是脱敏的还是明文的（调试明文开着时整包明文）。
    'log_mask=${reportPlaintext ? 'off（面板要求明文上报，本包为原文）' : 'on（已脱敏）'}',
    // 桌面没有采集窗口（DiagPolicy 是 iOS 专属），说清楚本包的含义，别让人以为有窗口。
    'collect_from=${diagSinceStamp(null)}',
  ];
  return maskForReport(head.join('\n'));
}

String _tailFromList(List<String> lines, int maxLines, {DateTime? since}) {
  _lastSkipped = 0;
  final List<String> pool = since == null
      ? lines
      : (lines.length > maxLines * 4
            ? lines.sublist(lines.length - maxLines * 4)
            : lines);
  final DiagSinceFilter flt = filterSince(pool, since);
  final List<String> out = flt.kept.length > maxLines
      ? flt.kept.sublist(flt.kept.length - maxLines)
      : flt.kept;
  _lastSkipped = flt.stale;
  return out.map(maskForReport).join('\n');
}

/// 一键诊断包正文（逐行已脱敏，可直接发给运维 / 我们）。
///
/// 与 iOS 版的段落差别：iOS 是「内核摘要 + extDiag 尾部 + App 日志尾部 + 日志页 + vpnlog」
/// 五段（四处文件来源），桌面只有日志环一个来源 ⇒ 「内核关键行摘要」与「日志页当前内容」
/// 两段，见文件头的取证说明。
Future<String> buildDiagBundle({
  required String appName,
  required List<String> memoryLines,
  int digestLines = 40,
  int memoryTailLines = 400,
}) async {
  final b = StringBuffer()..writeln(await _diagHeader(appName: appName));

  // 每段都是「先读正文、再写标题」：StringBuffer 的级联从左往右跑，正文里那个"排除多少行"
  // 的计数要读 complete 才知道，标题跟正文写在同一个级联里就会拿到上一段的数。
  final String digestBody = collectKernelDigestLines(
    memoryLines,
    maxLines: digestLines,
  ).join('\n');
  b
    ..writeln('==== 内核关键行摘要（日志环按关键字过滤）====')
    ..writeln(digestBody.isEmpty ? '（无）' : digestBody);

  resetSkip();
  final String memBody = _tailFromList(memoryLines, memoryTailLines);
  final String memNote = skipNote();
  b
    ..writeln()
    ..writeln('==== 日志页当前内容（尾部 $memoryTailLines 条）$memNote ====')
    ..writeln(memBody);

  return b.toString();
}

/// 适合发微信 / 直接贴给我们的短摘要（手机上/桌面上看得不长的那一版）。
Future<String> buildDiagSummary({
  required String appName,
  required List<String> memoryLines,
  int memoryTailLines = 25,
}) async {
  final b = StringBuffer()..writeln(await _diagHeader(appName: appName));
  final digest = collectKernelDigestLines(memoryLines, maxLines: 12);
  b
    ..writeln()
    ..writeln('---- 内核关键行 ----')
    ..writeln(digest.isEmpty ? '（无）' : digest.join('\n'))
    ..writeln()
    ..writeln('---- 最近 $memoryTailLines 条日志 ----')
    ..writeln(_tailFromList(memoryLines, memoryTailLines));
  return b.toString();
}

/// 诊断包的默认文件名（品牌 + 版本 + 时间，多次导出好区分）。
Future<String> diagBundleFileName({required String appName}) async {
  String version = 'unknown';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final ts =
      '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}';
  return 'diag-$appName-$version-$ts.txt';
}
