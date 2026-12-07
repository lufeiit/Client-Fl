import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/custom/outbound_mode_state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;
import 'package:rust_api/tray.dart';

import 'app_localizations.dart';
import 'print.dart';

/// 面板三档出站模式的唯一映射表：仪表盘、托盘菜单与热键都从这里取，
/// 官方文件里只留调用，不再各写一份 switch。
String outboundModeLabel(OutboundModeType mode) {
  final appLocalizations = currentAppLocalizations;
  return switch (mode) {
    OutboundModeType.simple => appLocalizations.simpleMode,
    OutboundModeType.split => appLocalizations.splitMode,
    OutboundModeType.global => appLocalizations.globalMode,
  };
}

Glyph outboundModeGlyph(OutboundModeType mode) => switch (mode) {
  OutboundModeType.simple => AppGlyphs.rules,
  OutboundModeType.split => AppGlyphs.split,
  OutboundModeType.global => AppGlyphs.proxies,
};

/// 托盘菜单里给该档标注的快捷键；分流没有独立热键。
HotAction? outboundModeHotAction(OutboundModeType mode) => switch (mode) {
  OutboundModeType.simple => HotAction.ruleMode,
  OutboundModeType.split => null,
  OutboundModeType.global => HotAction.globalMode,
};

/// 该热键切到哪一档。直连档是内核 `Mode.direct` 的后门，不在三档里。
OutboundModeType? outboundModeOfHotAction(HotAction action) => switch (action) {
  HotAction.ruleMode => OutboundModeType.simple,
  HotAction.globalMode => OutboundModeType.global,
  _ => null,
};

/// 托盘菜单那三行。官方 `tray.dart` 只把这段展开，不再自己拼菜单项。
List<TrayMenuItem> outboundModeTrayItems({
  required OutboundModeType selected,
  required SetupAction setupAction,
  required String? Function(HotAction action) shortcut,
}) {
  return [
    for (final mode in OutboundModeType.values)
      TrayMenuCheckbox(
        label: outboundModeLabel(mode),
        checked: mode == selected,
        detail: switch (outboundModeHotAction(mode)) {
          final action? => shortcut(action),
          null => null,
        },
        onSelected: () {
          unawaited(setupAction.changeOutboundMode(mode));
        },
      ),
  ];
}

/// 热键循环：简单 → 分流 → 全局 → 简单。
///
/// 取 `read` 而不是 `WidgetRef`，这样 `Ref` 与 `WidgetRef` 都能用。
void cycleOutboundMode<T>(T Function<T>(ProviderListenable<T>) read) {
  final next = read(outboundModeProvider).next;
  unawaited(
    read.call(setupActionProvider.notifier).changeOutboundMode(next).catchError(
      (Object error) {
        commonPrint.log('切换出站模式失败: $error', logLevel: LogLevel.warning);
      },
    ),
  );
}
