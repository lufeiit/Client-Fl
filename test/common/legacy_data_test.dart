import 'dart:io';

import 'package:fl_clash/common/legacy_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../helpers/app_paths.dart';

Future<Directory> _tempRoot() async {
  final root = await Directory.systemTemp.createTemp('legacy-data-test');
  addTearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
    LegacyDataCleanup.cleaned = false;
  });
  await useAppPaths(root);
  return root;
}

void main() {
  test('旧客户端数据库（schema 更小）会被自动清理', () async {
    final root = await _tempRoot();
    final databaseFile = File(p.join(root.path, 'database.sqlite'));
    final database = sqlite3.open(databaseFile.path);
    database.execute('PRAGMA user_version = 24');
    database.dispose();
    File(p.join(root.path, 'settings.json')).writeAsStringSync('{}');

    await LegacyDataCleanup.cleanIfNeeded();

    expect(LegacyDataCleanup.cleaned, isTrue);
    expect(databaseFile.existsSync(), isFalse);
    expect(Directory(root.path).existsSync(), isTrue);
  });

  test('本版 schema 或空库不清理', () async {
    final root = await _tempRoot();
    final databaseFile = File(p.join(root.path, 'database.sqlite'));
    final database = sqlite3.open(databaseFile.path);
    database.execute('PRAGMA user_version = 26');
    database.dispose();

    await LegacyDataCleanup.cleanIfNeeded();

    expect(LegacyDataCleanup.cleaned, isFalse);
    expect(databaseFile.existsSync(), isTrue);
  });
}
