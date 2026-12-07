import 'dart:async';

import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 刚启动的那几秒，探测几乎都会先失败一次（路由还没就绪）；随后路由 epoch
/// 变化会重新探。这期间把 failed 显示成「探测中」，避免仪表盘闪一屏红叉。
mixin ProbeStartHold<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  // A start's own probes often fail; the route epoch it moves asks again.
  static const _duration = Duration(seconds: 5);

  Timer? _hold;

  ProbePhase shownPhase(ProbeEntry<Object?> entry) =>
      _hold != null && entry.phase == ProbePhase.failed
      ? ProbePhase.probing
      : entry.phase;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      routeTrackerProvider.select((state) => state.proxied),
      (_, proxied) => _rearm(proxied),
    );
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _rearm(bool proxied) {
    _hold?.cancel();
    setState(() {
      _hold = proxied
          ? Timer(_duration, () {
              if (mounted) setState(() => _hold = null);
            })
          : null;
    });
  }
}
