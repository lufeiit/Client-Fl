import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/site_configs.g.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

class AppPath {
  static AppPath? _instance;
  late ResolveOnce<Directory> _dataDir;
  late ResolveOnce<Directory?> _downloadDir;
  late ResolveOnce<Directory> _tempDir;
  Completer<Directory> cacheDir = Completer();

  @visibleForTesting
  static Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory;

  @visibleForTesting
  static Future<Directory> Function() temporaryDirectory =
      getTemporaryDirectory;

  @visibleForTesting
  static Future<Directory> Function() cacheDirectory =
      getApplicationCacheDirectory;

  @visibleForTesting
  static Future<Directory?> Function() downloadDirectory =
      getDownloadsDirectory;

  AppPath._internal() {
    _bind();
  }

  @visibleForTesting
  Future<void> rebind() async {
    cacheDir = Completer();
    _bind();
    await Future.wait([_dataDir.value, _downloadDir.value, _tempDir.value]);
  }

  void _bind() {
    _dataDir = ResolveOnce(_resolveDataDir);
    _downloadDir = ResolveOnce(downloadDirectory);
    _tempDir = ResolveOnce(temporaryDirectory);
    cacheDirectory().then(cacheDir.complete);
  }

  /// debug 构建使用独立的数据子目录。
  ///
  /// 同机的 release 包把安装密钥放在系统安全存储（Keychain / DPAPI），macOS
  /// debug 因为 ad-hoc 重签名必须回退 0600 文件；两边共用同一目录时，谁的密钥
  /// 生效取决于最后启动的是哪个包，另一边的 `enc1:` 数据就会解不开（表现为
  /// 登录态、订阅、加密列全部丢失，并留下 `.ciphertext-orphan-*.json`）。
  static bool get isolateDebugDataDir =>
      kDebugMode &&
      Platform.environment['FLUTTER_TEST'] != 'true' &&
      (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// 桌面数据目录统一为品牌名（小写 slug），与 path_provider 的默认命名解耦：
  /// Windows 的 ProductName、macOS 的 bundle id、Linux 的 GApplication id 各不
  /// 相同，同一产品在三个平台会落到三种目录名。多品牌时每个品牌一个目录，
  /// 改包名/改 bundle id 也不再搬数据目录。
  ///
  /// Linux 保留 `<slug>.app`：path_provider_linux 用 GApplication id 作目录
  /// 名，shared_preferences.json、缓存也要落在同一处，否则数据被拆成两份。
  @visibleForTesting
  static bool useBrandDataDir = true;

  /// 品牌目录 slug：小写、跨平台一致；构建期可用 BRAND_SLUG 覆盖。
  static String get brandSlug {
    const envSlug = String.fromEnvironment('BRAND_SLUG');
    if (envSlug.isNotEmpty) {
      return envSlug;
    }
    return genSiteNameEn.toLowerCase();
  }

  static String get brandDirName =>
      system.isLinux ? '$brandSlug.app' : brandSlug;

  static Future<Directory> _resolveDataDir() async {
    var directory = await supportDirectory();
    if (system.isDesktop && useBrandDataDir) {
      directory = await _brandDataDir(directory);
    }
    if (!isolateDebugDataDir) {
      return directory;
    }
    final debugDirectory = Directory(join(directory.path, 'debug'));
    await debugDirectory.create(recursive: true);
    return debugDirectory;
  }

  static Future<Directory> _brandDataDir(Directory support) async {
    final base = dirname(support.path);
    final target = Directory(join(base, brandDirName));
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    return target;
  }

  factory AppPath() {
    _instance ??= AppPath._internal();
    return _instance!;
  }

  String get executableExtension {
    return system.isWindows ? '.exe' : '';
  }

  String get executableDirPath {
    final currentExecutablePath = Platform.resolvedExecutable;
    return dirname(currentExecutablePath);
  }

  String get corePath {
    return join(executableDirPath, 'core$executableExtension');
  }

  String get helperPath {
    return join(executableDirPath, '$appHelperService$executableExtension');
  }

  Future<String> get downloadDirPath async {
    final directory = await _downloadDir.value;
    return directory?.path ?? await homeDirPath;
  }

  Future<String> get homeDirPath async {
    final directory = await _dataDir.value;
    return directory.path;
  }

  Future<String> get databasePath async {
    final mHomeDirPath = await homeDirPath;
    return join(mHomeDirPath, 'database.sqlite');
  }

  Future<String> get tempFilePath async {
    final mTempDir = await _tempDir.value;
    return join(mTempDir.path, 'temp$uniqueId');
  }

  /// On Android the app's external downloads directory, the one the system
  /// download manager can write to.
  Future<String> get updateDirPath async {
    final directory = system.isAndroid
        ? await downloadDirPath
        : (await cacheDir.future).path;
    return join(directory, 'update');
  }

  Future<String> get lockFilePath async {
    final homeDirPath = await appPath.homeDirPath;
    return join(homeDirPath, '${genSiteNameEn}.lock');
  }

  Future<String> getProfileEnvelopePath(String fileName) async {
    final path = await getProfilePath(fileName);
    return '$path.enc.json';
  }

  Future<String> get configFilePath async {
    final mHomeDirPath = await homeDirPath;
    return join(mHomeDirPath, 'config.yaml');
  }

  Future<String> get sharedPreferencesPath async {
    final directory = await _dataDir.value;
    return join(directory.path, 'shared_preferences.json');
  }

  Future<String> get profilesPath async {
    final directory = await _dataDir.value;
    return join(directory.path, profilesDirectoryName);
  }

  Future<String> getProfilePath(String fileName) async {
    return join(await profilesPath, '$fileName.yaml');
  }

  Future<String> get scriptsDirPath async {
    final path = await homeDirPath;
    return join(path, 'scripts');
  }

  Future<String> getScriptPath(String fileName) async {
    return scriptPathIn(await scriptsDirPath, fileName);
  }

  static String scriptPathIn(String scriptsDir, String fileName) {
    return join(scriptsDir, '$fileName.js');
  }

  Future<String> get mitmModulesDirPath async {
    return join(await homeDirPath, mitmDirectoryName, mitmModulesDirectoryName);
  }

  Future<String> get mitmResourcesDirPath async {
    return join(
      await homeDirPath,
      mitmDirectoryName,
      mitmResourcesDirectoryName,
    );
  }

  Future<String> get providerCacheRootPath async {
    final directory = await homeDirPath;
    return join(directory, providersDirectoryName);
  }

  Future<String> get ruleProviderCacheDirPath async {
    return join(await providerCacheRootPath, rulesProviderDirectoryName);
  }

  Future<String> getProviderCachePath(String fileName) async {
    return join(await ruleProviderCacheDirPath, fileName);
  }

  Future<String> getProvidersRootPath() async {
    final directory = await profilesPath;
    return join(directory, providersDirectoryName);
  }

  Future<String> getProviderDirPath(int profileId, String type) async {
    final directory = await getProvidersRootPath();
    return join(directory, profileId.toString(), type);
  }

  Future<void> ensureProviderDirs(int profileId) async {
    for (final type in const [
      proxiesProviderDirectoryName,
      rulesProviderDirectoryName,
    ]) {
      final directory = Directory(await getProviderDirPath(profileId, type));
      if (await directory.exists()) {
        continue;
      }
      await directory.create(recursive: true);
    }
  }

  Future<String> get tempPath async {
    final directory = await _tempDir.value;
    return directory.path;
  }
}

final appPath = AppPath();

String getBackupFileName() {
  return '${appName}_backup_${DateTime.now().show}.zip';
}

String get logFileName {
  return '${appName}_${DateTime.now().show}.log';
}
