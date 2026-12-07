import 'dart:async';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart';

extension FutureExt<T> on Future<T> {
  Future<T> withTimeout({
    Duration? timeout,
    String? tag,
    VoidCallback? onLast,
    FutureOr<T> Function()? onTimeout,
  }) {
    final realTimeout = timeout ?? const Duration(minutes: 3);
    final cleanupTimer = onLast == null
        ? null
        : Timer(realTimeout + commonDuration, onLast);
    if (cleanupTimer != null) {
      unawaited(
        then<void>(
          (_) => cleanupTimer.cancel(),
          onError: (Object _, StackTrace _) {
            cleanupTimer.cancel();
          },
        ),
      );
    }
    return this.timeout(
      realTimeout,
      onTimeout: () async {
        if (onTimeout != null) {
          return onTimeout();
        } else {
          throw TimeoutException('${tag ?? runtimeType} timeout');
        }
      },
    );
  }
}

/// Resolves once, then hands out the value rather than the future that
/// resolved it: a completed future still runs its listeners in the zone it was
/// created in, which under test may be a fake-async zone nothing drives.
class ResolveOnce<T> {
  final Future<T> Function() _resolve;
  Future<T>? _pending;
  ({T value})? _resolved;

  ResolveOnce(this._resolve);

  Future<T> get value async {
    if (_resolved case (:final value)) return value;
    final value = await (_pending ??= _resolve());
    _resolved = (value: value);
    return value;
  }
}

extension CompleterExt<T> on Completer<T> {
  void safeCompleter(T value) {
    if (isCompleted) {
      return;
    }
    complete(value);
  }
}

/// One isolate run at a time; [_onResult] gets only the latest input's result.
class LatestCompute<I, O> {
  final ComputeCallback<I, O> _task;
  final void Function(O result) _onResult;
  ({I input})? _pending;
  var _running = false;
  var _generation = 0;

  LatestCompute(this._task, this._onResult);

  void run(I input) {
    _generation++;
    _pending = (input: input);
    if (!_running) {
      unawaited(_drain());
    }
  }

  void cancel() {
    _generation++;
    _pending = null;
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (_pending != null) {
        final input = _pending!.input;
        _pending = null;
        final generation = _generation;
        try {
          final result = await compute(_task, input);
          if (generation == _generation) {
            _onResult(result);
          }
        } catch (e, s) {
          commonPrint.log(
            'Background compute failed: $e, $s',
            logLevel: LogLevel.warning,
          );
        }
      }
    } finally {
      _running = false;
    }
  }
}

/// 同一 key 只允许一个 Future 在途；后来者复用在途的那份。
///
/// 清除登记写成 `finally` 里的语句（`remove` 的返回值必须丢掉）——
/// `Map.remove` 返回刚登记的 Future，`whenComplete` 会等它自己，形成自锁。
class InFlight<T> {
  final Map<String, Future<T>> _running = {};

  Future<T> run(
    String key,
    Future<T> Function() work, {
    void Function()? onReuse,
  }) {
    final running = _running[key];
    if (running != null) {
      onReuse?.call();
      return running;
    }
    final fresh = _start(key, work);
    _running[key] = fresh;
    return fresh;
  }

  Future<T> _start(String key, Future<T> Function() work) async {
    try {
      return await work();
    } finally {
      _running.remove(key);
    }
  }
}
