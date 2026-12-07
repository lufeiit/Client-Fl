import 'package:fl_clash/common/prompt_defaults.g.dart';
import 'package:intl/intl.dart';

/// 面向用户的提示文案。
///
/// 数据来自 oss 远程配置（和 domain / userAgents 同一个加密单文件）里的
/// `prompts` 节点，按站点各自下发；没配置的 key 一律用调用方给的兜底文案，
/// 所以老客户端、没下发的站点、断网时都保持现在的行为。
///
/// 约定：key 用点分命名（`checkin.alreadyDone`），文案里可用 `{traffic}`
/// 这类占位符，由调用方传参替换。
class PromptTexts {
  PromptTexts._();

  static Map<String, String> _values = const {};

  static Map<String, String> get values => _values;

  /// 应用站点下发的文案（空 map 表示恢复默认）。
  static void apply(Map<String, String> values) {
    _values = Map<String, String>.unmodifiable(values);
  }

  /// 取一条文案：先按界面语言找（zh_CN / en / ja …），再退到英文与简中，
  /// 都没有才用调用方给的 [fallback]。
  static String text(
    String key,
    String fallback, {
    String? locale,
    Map<String, String>? args,
  }) {
    var value = '';
    // 调用方大多不传 locale：按当前界面语言取，否则英文界面会一直拿到中文文案。
    for (final code in _candidates(locale ?? Intl.getCurrentLocale())) {
      final candidate = _values['$code.$key'] ?? kPromptDefaults['$code.$key'];
      if (candidate != null && candidate.trim().isNotEmpty) {
        value = candidate;
        break;
      }
    }
    if (value.isEmpty) {
      value = fallback;
    }
    if (args != null && args.isNotEmpty) {
      args.forEach((name, replacement) {
        value = value.replaceAll('{$name}', replacement);
      });
    }
    return value;
  }

  /// 语言候选：`zh-CN` → zh_CN → zh → en。
  static List<String> _candidates(String? locale) {
    final raw = (locale ?? 'zh_CN').replaceAll('-', '_');
    final language = raw.split('_').first;
    return <String>[
      if (raw.isNotEmpty) raw,
      language,
      if (language == 'zh') 'zh_CN',
      'en',
    ];
  }
}
