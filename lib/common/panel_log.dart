/// 面板错误的日志行（纯函数，桌面/安卓 main 与 ios 两个分支**逐字节相同**）。
///
/// 为什么要这一条（2026-10-26）：用户反馈最多的三类是「登不上」「登上了但订阅拉不到
/// /没有节点」「节点连不上」。前两类面板其实都给了原因（`message`：密码错误、账户
/// 被禁用、订阅过期、token 失效……），但客户端只把它弹成 toast，日志里一个字都没有
/// ⇒ 日志导出给我们之后，完全分不出「面板拒绝」还是「网络不通」。这里把面板的原因
/// 收成一行，由调用点打进日志（真机排查全靠这份日志）。
///
/// 脱敏**不在这里做**：`CommonPrint.log` 与日志列表落盘前都会过
/// `SensitiveDomains.maskAll`（那才是唯一收口）。这里只保证「单行、够短」——message
/// 压成一行并截到 120 字符，免得面板回一整个 HTML 错误页时把日志刷爆。
library;

import 'dart:convert';

/// 取面板响应体里的原因文案（兼容 Map / JSON 字符串 / 字节流三种形态）。
///
/// 订阅下载走 `ResponseType.bytes`，拿到的是 `Uint8List`，所以字节流也要解。
String panelMessageBody(Object? data) {
  Object? body = data;
  if (body is List<int> && body.isNotEmpty) {
    try {
      body = utf8.decode(body);
    } catch (_) {
      return '';
    }
  }
  if (body is String && body.isNotEmpty) {
    final text = body.trim();
    if (!text.startsWith('{') && !text.startsWith('[')) return text;
    try {
      body = jsonDecode(text);
    } catch (_) {
      return text;
    }
  }
  if (body is Map) {
    final msg = body['message'] ?? body['msg'];
    if (msg is String) return msg;
    if (msg is Map) {
      // v2board 的 validate 错误：{email: ["邮箱格式不正确"]}
      final flat = <String>[];
      for (final entry in msg.entries) {
        final v = entry.value;
        flat.add("${entry.key} ${v is List ? v.join(',') : v}");
      }
      return flat.join(' | ');
    }
    final errors = body['errors'];
    if (errors is List) return errors.join(' | ');
  }
  return '';
}

/// 取面板的稳定错误码（`code`，对应面板 docs/error-codes.md）。
String panelErrorCodeBody(Object? data) {
  if (data is Map) {
    final code = data['code'];
    if (code is String) return code;
  }
  return '';
}

/// 组一行面板错误记录：`panel <stage> http=NNN err=… code=… msg=…`。
String panelErrorLine({
  required String stage,
  int? http,
  String? err,
  String? code,
  String? message,
}) {
  final out = StringBuffer('panel $stage');
  if (http != null) out.write(' http=$http');
  if (err != null && err.isNotEmpty) out.write(' err=$err');
  if (code != null && code.isNotEmpty) out.write(' code=$code');
  final msg = (message ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (msg.isNotEmpty) {
    out.write(' msg=${msg.length > 120 ? msg.substring(0, 120) : msg}');
  }
  return out.toString();
}

/// 去重键（与 [panelErrorLine] 同源，避免两处口径漂移）。
String panelErrorKey({required String stage, int? http, String? err}) =>
    '$stage|${http ?? ''}|${err ?? ''}';

final Map<String, DateTime> _lastLogged = {};
DateTime? _nowOverride;

/// 同一原因在 [window] 内只记一次。
///
/// 入口被墙 / 面板挂了时，订阅刷新 + 流量轮询 + 套餐轮询会连着报同一个错；日志
/// 列表是 1000 条环形缓冲，不去重就会被同一句话挤满，把更有用的行顶掉。
bool shouldLogPanelError(
  String key, {
  Duration window = const Duration(seconds: 30),
}) {
  final now = _nowOverride ?? DateTime.now();
  final last = _lastLogged[key];
  if (last != null && now.difference(last) < window) return false;
  _lastLogged[key] = now;
  if (_lastLogged.length > 40) {
    for (final entry in _lastLogged.entries.toList()) {
      if (now.difference(entry.value) > const Duration(minutes: 10)) {
        _lastLogged.remove(entry.key);
      }
    }
  }
  return true;
}

/// 测试用：清历史（[now] 非空时固定时钟，便于测 30s 窗口）。
void resetPanelErrorLog({DateTime? now}) {
  _lastLogged.clear();
  _nowOverride = now;
}
