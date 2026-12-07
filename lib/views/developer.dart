import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/log_mask_mode.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DeveloperView extends ConsumerWidget {
  const DeveloperView({super.key});

  Widget _getDeveloperList(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return generateSection(
      title: appLocalizations.options,
      items: [
        ListItem(
          title: Text(appLocalizations.messageTest),
          onTap: () {
            for (final level in BannerLevel.values) {
              dialogs.showBanner(
                '${level.name}: ${appLocalizations.messageTestTip}',
                level: level,
              );
            }
          },
        ),
        const _DebugLogPlaintextSwitch(),
        ListItem(
          title: Text(appLocalizations.logsTest),
          onTap: () {
            for (int i = 0; i < 1000; i++) {
              ref
                  .read(logsProvider.notifier)
                  .add(
                    Log.app(
                      '[$i]${generateRandomString(maxLength: 200, minLength: 20)}',
                    ),
                  );
            }
          },
        ),
        if (globalState.canCrashCore)
          ListItem(
            title: Text(appLocalizations.crashTest),
            onTap: () async {
              final coreAction = ref.read(coreActionProvider.notifier);
              final res = await dialogs.showMessage(
                message: TextSpan(text: appLocalizations.confirmForceCrashCore),
                destructive: true,
              );
              if (res != true) {
                return;
              }
              unawaited(coreAction.crash());
            },
          ),
        if (selfUpdateSuffix != null)
          ListItem(
            title: Text(appLocalizations.updateDownloadTest),
            onTap: () {
              if (ref.read(loadingProvider(LoadingTag.checkUpdate))) return;
              unawaited(
                ref.read(commonActionProvider.notifier).testUpdateDownload(),
              );
            },
          ),
        ListItem(
          title: Text(appLocalizations.clearData),
          onTap: () async {
            final storeAction = ref.read(storeActionProvider.notifier);
            final res = await dialogs.showMessage(
              message: TextSpan(text: appLocalizations.confirmClearAllData),
              destructive: true,
              confirmText: appLocalizations.clearData,
            );
            if (res != true) {
              return;
            }
            await storeAction.handleClear();
          },
        ),
        ListItem(
          title: Text(appLocalizations.pruneCache),
          onTap: () async {
            await ref.read(storeActionProvider.notifier).shakingStore();
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      appSettingProvider.select((state) => state.developerMode),
    );
    return BaseScaffold(
      title: appLocalizations.developerMode,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            items: [
              ListItem.toggle(
                title: Text(appLocalizations.developerMode),
                value: enable,
                onChanged: (value) async {
                  // 打开开发者模式先验密码；关闭不做校验（随时可以退出去）。
                  if (value && !await DevMode.verifyDevModePassword(context)) {
                    return;
                  }
                  ref
                      .read(appSettingProvider.notifier)
                      .update((state) => state.copyWith(developerMode: value));
                },
              ),
            ],
          ),
          _getDeveloperList(context, ref),
        ],
      ),
    );
  }
}

/// 本地「调试明文」开关（2026-11-20，按业主口径补）。
///
/// 只翻**本地**总闸（SensitiveDomains.maskEnabled）：界面、日志页、导出文件。
/// 上报给面板的诊断包由面板的 `lfexp_log_plaintext` 单独控制，两者互不影响。
/// 整页受开发者模式门禁保护，普通用户到不了这里。
class _DebugLogPlaintextSwitch extends StatefulWidget {
  const _DebugLogPlaintextSwitch();

  @override
  State<_DebugLogPlaintextSwitch> createState() =>
      _DebugLogPlaintextSwitchState();
}

class _DebugLogPlaintextSwitchState extends State<_DebugLogPlaintextSwitch> {
  @override
  void initState() {
    super.initState();
    restoreLogMaskMode().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: Text(appLocalizations.plaintextLogSwitch),
      subtitle: Text(appLocalizations.plaintextLogSwitchTip),
      trailing: Switch(
        value: logMaskPlaintext,
        onChanged: (value) async {
          await applyLogMaskMode(plaintext: value);
          if (mounted) setState(() {});
        },
      ),
    );
  }
}
