/// 整包日志上报的载荷构造（2026-10-26，桌面端）。
///
/// 口径与面板侧 `app/Services/DiagReportService.php` 对齐（面板是唯一验收方）：
/// * `data` = base64(gzip(诊断包明文))；
/// * `sha` = **明文**（不是 gzip 之后）的 sha256 小写十六进制。
/// 面板会解包、重算 sha 与正文比对，对不上直接 400；再按 `(user_id, sha)` 去重，
/// 所以同一份内容重复上传无害，客户端不用自己做幂等。
///
/// 三个上限就是面板侧的硬门槛：超了直接不报（重试也不会变小），不弹提示。
library;

import 'dart:convert';
import 'dart:io' show gzip, Platform;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/diag_bundle.dart';
import 'package:fl_clash/common/system.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 明文上限（面板：超过 16 MB 直接拒）。
const int kDiagReportMaxRawBytes = 16 * 1024 * 1024;

/// gzip 后上限（面板：超过 2 MB 直接拒）。
const int kDiagReportMaxGzBytes = 2 * 1024 * 1024;

/// base64 字符数上限（面板按 6 MB 字符收，POST 体再大容易被中间层掐）。
const int kDiagReportMaxB64Chars = 6 * 1024 * 1024;

/// 一份待上报的整包。
class DiagReportPayload {
  const DiagReportPayload({
    required this.sha,
    required this.data,
    required this.rawBytes,
    required this.gzBytes,
  });

  /// 诊断包明文的 sha256（64 位小写十六进制）——面板据此去重并校验正文。
  final String sha;

  /// base64(gzip(明文))，即 POST 的 `data` 字段。
  final String data;

  /// 明文字节数（也打进日志，方便看出「这份包怎么这么大」）。
  final int rawBytes;

  /// gzip 后字节数。
  final int gzBytes;
}

/// 把诊断包正文压成上报载荷；空包或超限返回 null（调用方静默跳过）。
DiagReportPayload? buildDiagReportPayload(String text) {
  if (text.isEmpty) return null;
  final Uint8List raw = Uint8List.fromList(utf8.encode(text));
  if (raw.lengthInBytes > kDiagReportMaxRawBytes) return null;
  final Uint8List gz = Uint8List.fromList(gzip.encode(raw));
  if (gz.lengthInBytes > kDiagReportMaxGzBytes) return null;
  final String b64 = base64Encode(gz);
  if (b64.length > kDiagReportMaxB64Chars) return null;
  return DiagReportPayload(
    sha: sha256.convert(raw).toString(),
    data: b64,
    rawBytes: raw.lengthInBytes,
    gzBytes: gz.lengthInBytes,
  );
}

/// 随包上报的元信息，按面板列宽截好（device_name varchar(128)、kind
/// varchar(32)、source varchar(16)、app_version varchar(32)；MySQL 严格模式
/// 下超长直接报错，不能指望数据库帮我们截）。
Future<Map<String, String>> buildDiagReportMeta({
  String kind = 'bundle',
  required String source,
}) async {
  String version = '';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  String device = '';
  try {
    final Map<String, String> info = await System().deviceInfo;
    final String name = info['name'] ?? '';
    device = name.isNotEmpty
        ? name
        : '${info['os'] ?? 'unknown'}-${info['os_version'] ?? ''}';
  } catch (_) {}
  return <String, String>{
    'kind': _cut(kind, 32),
    'source': _cut(source, 16),
    'device_name': _cut(device, 128),
    'app_version': _cut(version, 32),
    // 内核版本（2026-10-31 审计 P-08）：面板 `lfexp_diag_reports.core_version`
    // 读的是这个字段；只有正文有、列上没有，等于排障时看不出版本错配 ——
    // iOS 侧一直有，桌面端漏了（两端同源口径）。
    'core_version': _cut(kCoreVersion, 32),
  };
}

/// 整包正文的头：版本 + 系统 + 开关状态 + 时间，一行一个键，跟 iOS 那份对齐
/// （面板后台「整包日志」里靠这几行判断是谁、哪个版本、开关当时开没开）。
/// 正文里**不含**设备指纹全值，只有前缀，跟 iOS 一样。
Future<String> buildDiagReportHeader({
  required String source,
  required bool diagReportOn,
  String? deviceIdPrefix,
}) async {
  String version = '';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  final lines = <String>[
    'app=$appName version=$version',
    'platform=${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    'diag_report=${diagReportOn ? 'on' : 'off'} source=$source',
    'time=${DateTime.now().toIso8601String()}',
  ];
  final prefix = deviceIdPrefix;
  if (prefix != null && prefix.isNotEmpty) lines.add('device_id=$prefix');
  return '${lines.join('\n')}\n\n';
}

String _cut(String value, int maxChars) {
  if (value.length <= maxChars) return value;
  // 按 rune（码点）截断：substring 切在 UTF-16 代理对中间会留下孤立代理项，
  // jsonEncode 出来是替换字符，面板侧看到的是乱码设备名（2026-10-31 审计 P-17）。
  return String.fromCharCodes(value.runes.take(maxChars));
}
