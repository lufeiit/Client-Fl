import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/common/sensitive_domain.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';

String compactError(Object error) {
  if (error is DioException) {
    final statusCode = error.response?.statusCode;
    return statusCode != null
        ? 'DioException(${error.type.name}, HTTP $statusCode)'
        : 'DioException(${error.type.name})';
  }
  return error.toString();
}

class CommonPrint {
  static bool _runtimeFileLog = false;
  static String? _filePath;
  static const int _maxFileBytes = 8 * 1024 * 1024;

  static bool get isFileLogEnabled => _runtimeFileLog;

  /// LFEXP: 把日志同时追加到文件（调试构建或面板 diag 开关开启时生效）。
  ///
  /// 桌面端从计划任务启动，stdout 直接丢弃；没有这条通道就没法定位「刷新订阅
  /// 慢在哪一段」。文件超过 8MB 时在启动时清空一次，避免无限增长。
  static void setupFileLog(String path) {
    _filePath = path;
    unawaited(() async {
      try {
        final file = File(path);
        if (await file.exists() && await file.length() > _maxFileBytes) {
          await file.delete();
        }
      } catch (_) {}
    }());
  }

  static void applyRemoteDebugLog(Object? value) {
    _runtimeFileLog =
        value == true ||
        value == 1 ||
        (value is String && value.trim().toLowerCase() == 'true');
  }

  /// 落盘队列：并发 append 会让日志行交错甚至丢失，串行写一次一份。
  static final List<String> _fileQueue = [];
  static bool _fileFlushing = false;

  static void _flushFileQueue(String path) {
    if (_fileFlushing) return;
    _fileFlushing = true;
    unawaited(() async {
      try {
        while (_fileQueue.isNotEmpty) {
          final chunk = _fileQueue.join();
          _fileQueue.clear();
          await File(path).writeAsString(chunk, mode: FileMode.append);
        }
      } catch (_) {
        _fileQueue.clear();
      } finally {
        _fileFlushing = false;
      }
    }());
  }

  static CommonPrint? _instance;

  CommonPrint._internal();

  factory CommonPrint() {
    _instance ??= CommonPrint._internal();
    return _instance!;
  }

  /// 异常诊断：即使远程 diag 开关把运行时文件日志关了，也要落盘。
  /// 只用于 FlutterError.onError 这类必须留痕的路径。
  void logAlways(String? text, {LogLevel logLevel = LogLevel.info}) {
    final raw = '[APP] $text';
    final masked = SensitiveDomains.maskAll(raw);
    debugPrint(masked);
    final path = _filePath;
    if (path != null) {
      _fileQueue.add('${DateTime.now().toIso8601String()} $masked\n');
      _flushFileQueue(path);
    }
    if (!globalState.isAttach) {
      return;
    }
    globalState.container
        .read(logsProvider.notifier)
        .add(Log.app(raw).copyWith(logLevel: logLevel));
  }

  void log(String? text, {LogLevel logLevel = LogLevel.info}) {
    // 环里存原文（上报要真值），落盘与控制台一律掩码（本地不落明文）。
    final raw = '[APP] $text';
    final masked = SensitiveDomains.maskAll(raw);
    debugPrint(masked);
    _appendToFile(masked);
    if (!globalState.isAttach) {
      return;
    }
    globalState.container
        .read(logsProvider.notifier)
        .add(Log.app(raw).copyWith(logLevel: logLevel));
  }
}

extension on CommonPrint {
  void _appendToFile(String payload) {
    final path = CommonPrint._filePath;
    if (path == null || !CommonPrint._runtimeFileLog) return;
    CommonPrint._fileQueue.add(
      '${DateTime.now().toIso8601String()} $payload\n',
    );
    CommonPrint._flushFileQueue(path);
  }
}

final commonPrint = CommonPrint();
