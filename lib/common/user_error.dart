import 'package:fl_clash/common/automation_notice.dart';
import 'package:fl_clash/common/panel_api.dart';
import 'package:fl_clash/common/user_err.dart';

// 让「只要 UserErr 编号」的调用方不用改 import（原来 UserErr 就定义在这个文件里）
export 'user_err.dart';
import 'package:fl_clash/l10n/l10n.dart';

/// 失败 → [UserErr]（编号 + 人话文案）的唯一分类入口。
///
/// 2026-11-01 评审后统一成三族（S 客户端 / P 面板 / D 设备网络）：
///  * 编号**不显示给用户**，只进日志、测试与文档；
///  * 屏上只给「人话 + 怎么办」，且默认归因到本机（网络/设备/账号），不甩锅给站点；
///  * 客服靠**文案本身**检索日志（文案全局唯一），不用记编号。
///
/// 分类优先级：
///   1. 抛出点显式标的 [AutomationNotice.code] / [PanelException.userErr]（最准）；
///   2. 面板会话失效、我们这侧连不上；
///   3. 原始网络异常（超时 / 连不上 / 解析失败）；
///   4. 归不了类返回 null —— 调用方保留原样，不硬套一条不准的文案。
UserErr? classifyUserErr(Object e) {
  if (e is AutomationNotice) {
    final explicit = e.code;
    if (explicit != null) return explicit;
    final message = e.message;
    if (message.contains('刷新超时')) return UserErr.subTimeout;
    if (message.contains('解密失败')) return UserErr.subDecrypt;
    if (message.contains('订阅链接')) return UserErr.subLink;
    return null;
  }
  if (e is PanelException) {
    if (e.userErr != null) return e.userErr;
    if (e.authExpired) return UserErr.authExpired;
    // internal = 我们这侧连不上/地址不对（面板没给出业务原因）
    if (e.internal) return UserErr.noNetwork;
    return null;
  }
  // 网络层：超时 / 解析失败 / 没联网 / TLS 握手失败（多半是设备时间不对）
  final netErr = userErrFromNetworkError(e);
  if (netErr != null) return netErr;
  return null;
}

/// 屏上该显示什么；返回 null 表示这条失败没有对口的用户文案。
String? userErrorMessage(AppLocalizations l10n, Object e) =>
    userErrorMessageFor(l10n, classifyUserErr(e));

/// 同 [userErrorMessage]，但已知道编号时用。
String? userErrorMessageFor(AppLocalizations l10n, UserErr? err) =>
    err == null ? null : userErrMessage(l10n, err);

/// 与屏上提示配对的日志行。
///
/// 客服拿截图上的**文案前几个字**就能搜到这一条（编号不对用户可见，
/// 所以检索入口是文案本身；编号只用于开发侧归类和测试断言）。
String userErrorLogLine(UserErr err, Object cause) =>
    '用户提示[${err.code}] ${err.name}：$cause';
