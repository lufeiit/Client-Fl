import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/panel_profile.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

/// 刷新订阅（对齐二开）：点击后立刻盖上「正在更新订阅」遮罩，一直显示到
/// 下载/解密完成；完成后弹横幅（带更新时间），失败则弹出面向普通用户的原因。
///
/// 首页右上角刷新与配置卡上的刷新都走这里 —— 传 [profile] 就刷指定那条，
/// 不传则自动挑一条面板订阅。两个入口的加载态、成功横幅、失败文案因此一致。
///
/// 遮罩用独立路由（`removeRoute` 收尾），不用 dialog：prism 的 floating
/// dialog 有自己的 navigator，从外面 pop 不掉，之前会卡在加载中。
Future<void> refreshProfileWithProgress(
  BuildContext context,
  WidgetRef ref, {
  Profile? profile,
}) async {
  final l10n = context.appLocalizations;
  // 面板订阅存的是 type=url/file + panelEmail/panelPassword（老库可能只剩
  // subscribeEncrypted），判据统一走 common/panel_profile.dart。
  final target = profile ?? pickPanelSubscription(ref.read(profilesProvider));
  if (target == null) {
    dialogs.showBanner(l10n.refreshSubscribeFailed, level: BannerLevel.error);
    return;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _ProgressRoute(title: l10n.refreshingSubscribe);
  navigator.push(route);
  try {
    // updateProfile(showLoading: true) 自己会挂 LoadingTag.profiles，
    // 这里不再包 loadingRun（那层会把错误吞成 null）。
    await ref
        .read(profilesActionProvider.notifier)
        .updateProfile(target, showLoading: true);
    final latest = ref
        .read(profilesProvider)
        .where((item) => item.id == target.id)
        .firstOrNull;
    if (latest == null || latest.lastUpdateDate == target.lastUpdateDate) {
      throw StateError(l10n.refreshSubscribeFailed);
    }
    if (!context.mounted) return;
    dialogs.showBanner(_resultText(latest, l10n), level: BannerLevel.success);
    // 刷新完顺手看一次客户端版本：面板抬了 version / min_version 就在这里提示。
    unawaited(
      ref.read(commonActionProvider.notifier).checkUpdateAfterRefresh(),
    );
  } catch (e) {
    if (!context.mounted) return;
    await dialogs.showMessage(
      title: l10n.refreshSubscribe,
      // 先走编号文案（面板拒绝/设备超限/订阅不可用…都有人话），
      // 认不出来才退回通用错误串——否则面板 403 会原样甩出 block_user 这类内部码。
      message: TextSpan(
        text: userErrorMessage(l10n, e) ?? userFacingErrorMessage(e, l10n),
      ),
    );
  } finally {
    if (route.isActive) {
      navigator.removeRoute(route);
    }
  }
}

/// 结果文案：刷新成功 + 最新的获取时间。
String _resultText(Profile latest, AppLocalizations l10n) {
  final at = latest.lastUpdateDate;
  if (at == null) {
    return l10n.refreshSubscribe;
  }
  final stamp =
      '${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')} '
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  return '${l10n.refreshSubscribe} · $stamp';
}

class _ProgressRoute extends PageRoute<void> {
  _ProgressRoute({required this.title});

  final String title;

  @override
  bool get opaque => false;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => const Color(0x33000000);

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 160);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _UpdatingSubscriptionOverlay(title: title);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);
}

class _UpdatingSubscriptionOverlay extends StatelessWidget {
  const _UpdatingSubscriptionOverlay({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          decoration: BoxDecoration(
            color: context.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
