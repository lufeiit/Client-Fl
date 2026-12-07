/// 日志明文/打码的两套口径（2026-11-20 拆分）。
///
/// **为什么拆**：面板的用户列 `lfexp_log_plaintext` 是「站长排障时要看真值」，
/// 指的是**上传给面板的诊断包**；它不应该把本地界面也变成明文。以前两者共用一个
/// `SensitiveDomains.maskEnabled`，面板一开，本地连接表/日志/导出全裸（业主 2026-11-20
/// 反馈「掩码一个都没生效」就是这个）。
///
/// 现在两条独立的开关：
///
///  * [SensitiveDomains.maskEnabled] —— **本地**总闸，默认 true（掩码）。
///    唯一入口是开发者模式的「调试明文」开关（[applyLogMaskMode]），存 prefs
///    `lfexp_log_plaintext`。普通用户到不了这一页。
///  * [reportPlaintext] —— **上报**口径，由面板 `data.log_plaintext` 下发
///    （[applyPanelLogPlaintext]），存 prefs `lfexp_report_plaintext`。
///    只影响「诊断包/日志上报」里装的是原文还是掩码，本地显示永远按本地总闸。
///
/// 日志环（`Logs.add`）从 2026-11-20 起存**原文**：显示处各自掩码、导出时掩码、
/// 上报时按 [reportPlaintext] 决定 —— 否则上报永远拿不到真值，只能靠关全局闸，
/// 又把本地一起弄成明文。
library;

import 'package:fl_clash/common/sensitive_domain.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地总闸的 prefs key（开发者模式「调试明文」用；true = 本地明文）。
const String kLogMaskPlaintextKey = 'lfexp_log_plaintext';

/// 上报口径的 prefs key（面板 `data.log_plaintext` 用；true = 上报原文）。
const String kReportPlaintextKey = 'lfexp_report_plaintext';

/// 本地上报口径：true = 诊断包装原文（面板要看真值），false = 掩码。
bool reportPlaintext = false;

/// App 侧当前本地是否明文口径（本地总闸的反面）。
bool get logMaskPlaintext => !SensitiveDomains.maskEnabled;

/// 上报时是否要过掩码。所有「上传/导出给面板」的路径都用它。
String maskForReport(String text) =>
    reportPlaintext ? text : SensitiveDomains.maskAll(text);

/// 切**本地**口径（开发者模式「调试明文」）：翻本地总闸并落 prefs。
Future<void> applyLogMaskMode({required bool plaintext}) async {
  SensitiveDomains.setMaskEnabled(!plaintext);
  try {
    final prefs = await SharedPreferences.getInstance();
    if (plaintext) {
      await prefs.setBool(kLogMaskPlaintextKey, true);
    } else {
      await prefs.remove(kLogMaskPlaintextKey);
    }
  } catch (_) {
    // 存不下就算了：本次已生效，下次启动回默认掩码。
  }
}

/// 启动/进开发者页时恢复**本地**口径（读不到 = 掩码）。
Future<void> restoreLogMaskMode() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    SensitiveDomains.setMaskEnabled(
      prefs.getBool(kLogMaskPlaintextKey) != true,
    );
  } catch (_) {
    // 读不动就当没下过指令：默认掩码。
  }
}

/// 面板指令入口：`/user/getSubscribe` 的 `data.log_plaintext`。
///
/// 只改**上报**口径，不动本地总闸。`null`（面板没这个字段）= 保持现状。
Future<void> applyPanelLogPlaintext(Object? value) async {
  if (value == null) return;
  reportPlaintext = _panelTruth(value);
  try {
    final prefs = await SharedPreferences.getInstance();
    if (reportPlaintext) {
      await prefs.setBool(kReportPlaintextKey, true);
    } else {
      await prefs.remove(kReportPlaintextKey);
    }
  } catch (_) {
    // 同上：本次已生效。
  }
}

/// 启动时恢复面板上次下发的上报口径（重启后不必等下一次拉订阅）。
Future<void> restoreReportPlaintext() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    reportPlaintext = prefs.getBool(kReportPlaintextKey) == true;
  } catch (_) {
    reportPlaintext = false;
  }
}

/// 面板字段的宽松收口（与 iOS 同语义）。
bool _panelTruth(Object? value) {
  if (value == true || value == 1) return true;
  final text = '$value'.trim().toLowerCase();
  return text == 'true' || text == '1' || text == 'on';
}

/// 回到默认态（测试用）。
@visibleForTesting
void resetLogMaskModeForTest() {
  SensitiveDomains.setMaskEnabled(true);
  reportPlaintext = false;
}
