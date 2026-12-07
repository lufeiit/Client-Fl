import 'dart:io';

import 'package:fl_clash/common/path.dart';

/// Resolves every directory [appPath] hands out to [root].
Future<void> useAppPaths(Directory root) {
  Future<Directory> resolve() async => root;
  AppPath.supportDirectory = resolve;
  AppPath.temporaryDirectory = resolve;
  AppPath.cacheDirectory = resolve;
  AppPath.downloadDirectory = resolve;
  // 品牌目录（<基目录>/<slug>）在测试里没有意义，还可能写到宿主机真实目录。
  AppPath.useBrandDataDir = false;
  return appPath.rebind();
}
