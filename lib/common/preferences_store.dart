import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/file.dart';
import 'package:fl_clash/common/sensitive_cipher.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

const _defaultPrefix = 'flutter.';

/// 首次启动把平台旧存储（macOS 的 NSUserDefaults / Android 的
/// SharedPreferences.xml）搬进加密文件。只在新文件为空时执行，搬过就不再读旧存储。
Future<bool> migrateLegacyPreferences({
  required SharedPreferencesStorePlatform legacy,
  required AtomicFilePreferencesStore target,
}) async {
  try {
    final existing = await target.getAll();
    if (existing.isNotEmpty) {
      return true;
    }
    final legacyValues = await legacy.getAll();
    if (legacyValues.isEmpty) {
      return true;
    }
    for (final entry in legacyValues.entries) {
      final type = _preferenceValueType(entry.value);
      if (type == null) {
        continue;
      }
      await target.setValue(type, entry.key, entry.value);
    }
    return true;
  } catch (_) {
    // 旧存储读不到（插件未注册、权限异常）时保持空文件，不影响启动。
    return false;
  }
}

/// 迁移完成后清掉旧平台的明文偏好：Android 的 `FlutterSharedPreferences.xml`、
/// macOS 的 `NSUserDefaults`（`~/Library/Preferences/<bundleId>.plist`）。
/// 新数据已经在整份加密的 `shared_preferences.json` 里，旧文件留着只会留下明文。
Future<void> cleanupLegacyPreferenceStores() async {
  try {
    if (Platform.isAndroid) {
      final support = await getApplicationSupportDirectory();
      final file = File(
        '${support.parent.path}/shared_prefs/'
        'FlutterSharedPreferences.xml',
      );
      if (await file.exists()) {
        await file.delete();
        commonPrint.log(
          '[STORAGE] 已清理旧版 Android 明文偏好（FlutterSharedPreferences.xml）',
        );
      }
    } else if (Platform.isMacOS) {
      final info = await PackageInfo.fromPlatform();
      final result = await Process.run('defaults', [
        'delete',
        info.packageName,
      ]);
      if (result.exitCode == 0) {
        commonPrint.log(
          '[STORAGE] 已清理旧版 macOS 明文偏好（${info.packageName}）',
        );
      }
    }
  } catch (error) {
    commonPrint.log(
      '[STORAGE] 清理旧偏好失败：$error',
      logLevel: LogLevel.warning,
    );
  }
}

String? _preferenceValueType(Object value) {
  if (value is bool) return 'Bool';
  if (value is int) return 'Int';
  if (value is double) return 'Double';
  if (value is String) return 'String';
  if (value is List) return 'StringList';
  return null;
}

/// Stands in for the platform stores: same file and format, but each save
/// replaces it with a flushed sibling (flutter/flutter#89211), and the whole
/// JSON is encrypted before it reaches the disk.
///
/// 2026-11-20：以前只在 Windows / Linux 注册。macOS（NSUserDefaults）和
/// Android（SharedPreferences.xml）走插件默认实现，文件是明文；现在四个平台
/// 统一走这里，旧数据由 [migrateLegacyPreferences] 搬迁。
class AtomicFilePreferencesStore extends SharedPreferencesStorePlatform {
  AtomicFilePreferencesStore(this._path);

  final Future<String> _path;
  Future<Map<String, Object>>? _values;
  Future<bool> _lastWrite = Future.value(true);

  Future<Map<String, Object>> _read() {
    return _values ??= _load().catchError((Object error, StackTrace stack) {
      _values = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<Map<String, Object>> _load() async {
    final file = File(await _path);
    if (!await file.exists()) {
      return {};
    }
    final content = await file.readAsString();
    if (content.isEmpty) {
      return {};
    }
    // 2026-11-20：整份 prefs 落盘加密（enc1:）。这里用 decrypt 兜兼容：
    // 升级前留下的明文 JSON 会原样返回，下一次写入自动转密文。
    final data = json.decode(SensitiveCipher.decrypt(content) ?? content);
    return data is Map ? Map<String, Object>.from(data) : {};
  }

  Future<bool> _update(void Function(Map<String, Object> values) change) async {
    final values = await _read();
    change(values);
    // 整个文件加密：prefs 里混着 OSS/API 地址、订阅链接、设备列表（含 IP），
    // 逐键处理容易漏；在存储层统一做，任何新键默认就是密文。
    final raw = json.encode(values);
    final content = SensitiveCipher.encrypt(raw) ?? raw;
    return _lastWrite = _lastWrite.then((_) => _write(content));
  }

  Future<bool> _write(String content) async {
    final file = File(await _path);
    try {
      await file.writeAsStringAtomically(content);
      return true;
    } catch (error) {
      commonPrint.log(
        'Save preferences failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }


  /// 旧版本（含 Windows/Linux 上未接入加密前的版本）留下的明文 JSON：
  /// 启动时读一次并立刻重写成 `enc1:`，不必等下一次业务写入。
  Future<void> encryptPlaintextFile() async {
    try {
      final file = File(await _path);
      if (!await file.exists()) {
        return;
      }
      final content = await file.readAsString();
      if (content.isEmpty || content.startsWith('enc1:')) {
        return;
      }
      final values = await _read();
      await _update((_) {});
      commonPrint.log(
        '[STORAGE] 已把明文的 shared_preferences.json 转成密文（${values.length} 项）',
      );
    } catch (error) {
      commonPrint.log(
        '[STORAGE] 明文 prefs 转密文失败：$error',
        logLevel: LogLevel.warning,
      );
    }
  }

  @override
  Future<Map<String, Object>> getAll() {
    return getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
    );
  }

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final filter = parameters.filter;
    final values = await _read();
    return {
      for (final entry in values.entries)
        if (_matches(filter, entry.key)) entry.key: entry.value,
    };
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    return _update((values) => values[key] = value);
  }

  @override
  Future<bool> remove(String key) {
    return _update((values) => values.remove(key));
  }

  @override
  Future<bool> clear() {
    return clearWithParameters(
      ClearParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
    );
  }

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) {
    return _update(
      (values) =>
          values.removeWhere((key, _) => _matches(parameters.filter, key)),
    );
  }

  bool _matches(PreferencesFilter filter, String key) {
    return key.startsWith(filter.prefix) &&
        (filter.allowList?.contains(key) ?? true);
  }
}
