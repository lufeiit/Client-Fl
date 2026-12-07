import 'dart:io';

import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' hide Database;

import 'file.dart';
import 'path.dart';
import 'print.dart';

/// 旧客户端（2.0.0 / main 分支，schema 24）的数据清理。
///
/// 本版 schema 是 26，直接让 drift 在旧表结构上跑迁移会把数据写坏；按既有
/// 口径「老版本数据不迁移，重新登录即可」，启动前把整个数据目录删掉，从空
/// 目录开始，首帧后提示一次。
class LegacyDataCleanup {
  LegacyDataCleanup._();

  /// 本次启动是否清理过旧数据，界面据此提示一次。
  static bool cleaned = false;

  static Future<void> cleanIfNeeded() async {
    final databaseFile = File(await appPath.databasePath);
    if (!await databaseFile.exists()) {
      return;
    }
    final version = _readUserVersion(databaseFile);
    if (version == null ||
        version <= 0 ||
        version >= Database.currentSchemaVersion) {
      return;
    }
    final dataDir = Directory(p.dirname(databaseFile.path));
    try {
      await dataDir.safeDelete(recursive: true);
      await dataDir.create(recursive: true);
      cleaned = true;
      commonPrint.log(
        '[STORAGE] 已清理旧版本数据（schema $version）',
        logLevel: LogLevel.warning,
      );
    } catch (error) {
      commonPrint.log(
        'clean legacy data failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  static int? _readUserVersion(File file) {
    try {
      final database = sqlite3.open(file.path);
      try {
        final rows = database.select('PRAGMA user_version');
        if (rows.isEmpty) {
          return null;
        }
        return rows.first.values.first as int;
      } finally {
        database.dispose();
      }
    } catch (_) {
      return null;
    }
  }
}
