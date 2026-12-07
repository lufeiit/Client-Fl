/// 自动化 / 诊断链路专用的失败说明（桌面 + 安卓线；iOS 线有同名文件，类形状一致）。
///
/// 这类文案是写给业主和 CI 看的——「订阅刷新超时（90 秒没返回）」「订阅解密失败：xxx」
/// 这种带着内部细节的句子，本来不是给用户的提示。2026-10-27 iOS 线定过口径：
/// 「叫自动化 CI 添加的所有提示不要让用户察觉，仅需日志展现，正式版要去掉」。
///
/// 2026-10-29 业主口径补正（同一天晚些时候，两端都要改）：完全不显示会让用户
/// 不知道该干嘛，而业主还得自己翻网站日志才知道是哪类失败。于是统一成：
///   - **带编号**（`code`）的这条失败 → 屏上弹 `user_error.dart` 里那句说人话的文案
///     （用户能照着做、能整条截图给客服），原始技术句仍然只进日志；
///   - **不带编号**的 → 维持各端老行为：桌面/安卓这里回退成原来的
///     `refreshSubscribeFailedDetail(原始原因)`，iOS 正式版回退成通用「刷新订阅失败」
///     （完整原因只在 iOS 诊断包里出现）。
///
/// 规则不变：该抛还抛（超时、降级、按失败处理的逻辑一律不动），只在横幅出口做口径选择。
library;

import 'package:fl_clash/common/user_error.dart';

/// 内部失败说明：原始技术句留给日志，屏上按 [code] 决定给用户看哪句。
///
/// 抛出点应该在自己那一行之前先写日志；横幅出口拦下它时会再补一条带编号的
/// `用户提示[Sxx] …`（见 `userErrorLogLine`），保证截图能 grep 回日志。
class AutomationNotice implements Exception {
  final String message;

  /// 对口的用户口径；null = 未归类（屏上回退各端原有显示方式）。
  final UserErr? code;

  const AutomationNotice(this.message, {this.code});

  @override
  String toString() => message;
}
