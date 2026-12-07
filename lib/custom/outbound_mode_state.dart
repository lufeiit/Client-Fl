import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 面板三档出站模式的独立状态。
///
/// 官方 0.9.5 把 `outboundMode` 从 `AppSettingProps` 移除了，这里改为
/// `lib/custom` 自己的 provider + SharedPreferences，不改官方 config 模型。
const _outboundModeKey = 'lf_outbound_mode';

class OutboundModeNotifier extends Notifier<OutboundModeType> {
  @override
  OutboundModeType build() {
    _restore();
    return OutboundModeType.split;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_outboundModeKey);
      for (final mode in OutboundModeType.values) {
        if (mode.name == saved) {
          state = mode;
          return;
        }
      }
    } catch (_) {
      // 读不到就保持默认「分流」，不影响启动。
    }
  }

  Future<void> change(OutboundModeType mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_outboundModeKey, mode.name);
    } catch (_) {
      // 持久化失败不阻塞切换。
    }
  }
}

final outboundModeProvider =
    NotifierProvider<OutboundModeNotifier, OutboundModeType>(
  OutboundModeNotifier.new,
);
