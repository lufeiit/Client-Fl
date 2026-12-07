import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/package.dart';
import 'package:fl_clash/common/release_asset.dart';
import 'package:fl_clash/custom/http/panel_http.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' show join;

/// 订阅被拒绝（面板 LFExp 版本控制 403 + X-LFExp-Update）
class SubscriptionBlockedException implements Exception {
  final String minVersion;
  final String currentVersion;
  SubscriptionBlockedException(this.minVersion, this.currentVersion);

  @override
  String toString() => 'SubscriptionBlockedException(minVersion: $minVersion)';
}

class Request {
  late final Dio dio;
  late final Dio _clashDio;
  late final Dio _directDio;

  /// Refuses an untrusted certificate even with the certificate check turned
  /// off, because what it fetches is installed, on Windows as administrator.
  @visibleForTesting
  late final Dio releaseDio;
  String? userAgent;

  /// The Core's user agent, or the browser one before the app boots (tests).
  String get _userAgent {
    try {
      return globalState.ua;
    } catch (_) {
      return browserUa;
    }
  }

  ProviderReader? _read;

  void attach(ProviderReader read) {
    _read = read;
  }

  Request() {
    dio = Dio(BaseOptions(headers: {'User-Agent': browserUa}));
    _directDio = Dio();
    // 全局 HttpOverrides 会把每个 HttpClient 都挂上 findProxy（走内核），
    // 这里显式覆盖成 DIRECT：订阅/OSS 是内核的前置条件，必须真直连。
    _directDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (uri) => 'DIRECT';
        client.connectionFactory = (uri, proxyHost, proxyPort) =>
            connectPanelV4(uri, proxyHost, proxyPort);
        return client;
      },
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.connectionFactory = (uri, proxyHost, proxyPort) =>
            connectPanelV4(uri, proxyHost, proxyPort);
        return client;
      },
    );
    _clashDio = Dio();
    _clashDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (Uri uri) {
          client.userAgent = globalState.ua;
          return _findProxy(uri);
        };
        return client;
      },
    );
    releaseDio = Dio(BaseOptions(headers: {'User-Agent': browserUa}));
    releaseDio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        return HttpClient()
          ..badCertificateCallback = ((_, _, _) => false)
          ..findProxy = _findProxy;
      },
    );
  }

  String _findProxy(Uri uri) {
    final read = _read;
    if (read == null) {
      return 'DIRECT';
    }
    return AppHttpOverrides.findProxyForReader(read, uri);
  }

/// 指定 Dio 的下载：订阅/OSS 这类控制面流量优先用直连的 [_directDio]，
/// 避免「拉订阅先要走内核、内核又等订阅」的循环依赖。
Future<Response<T>> _downloadWith<T>(Dio dio, String url, Options options) {
  final target = downloadTarget(url);
  final cancelToken = CancelToken();
  return dio
      .getUri<T>(
        target.uri,
        options: options.copyWith(
          headers: {...target.headers, ...?options.headers},
        ),
        cancelToken: cancelToken,
      )
      .timeout(
        downloadTimeoutDuration,
        onTimeout: () {
          cancelToken.cancel();
          throw DioException.receiveTimeout(
            timeout: downloadTimeoutDuration,
            requestOptions: RequestOptions(path: url),
          );
        },
      );
}

Future<Response<T>> _download<T>(
  String url,
  ResponseType responseType, {
  Map<String, String>? headers,
}) {
  final target = downloadTarget(url);
  final cancelToken = CancelToken();
  return _clashDio
      .getUri<T>(
        target.uri,
        options: Options(
          responseType: responseType,
          headers: {...target.headers, ...?headers},
        ),
        cancelToken: cancelToken,
      )
      .timeout(
        downloadTimeoutDuration,
        onTimeout: () {
          cancelToken.cancel();
          throw DioException.receiveTimeout(
            timeout: downloadTimeoutDuration,
            requestOptions: RequestOptions(path: url),
          );
        },
      );
}

  Future<Response<Uint8List>> getFileResponseForUrl(
    String url, {
    Map<String, String>? headers,
  }) async {
    final options = Options(
      responseType: ResponseType.bytes,
      headers: {...?headers, 'User-Agent': _userAgent},
    );
    try {
      // 优先直连：订阅本身就是内核启动的前置条件，不能反过来依赖隧道。
      return await _downloadWith<Uint8List>(_directDio, url, options);
    } on DioException catch (directErr) {
      final retriable =
          directErr.type == DioExceptionType.connectionError ||
          directErr.type == DioExceptionType.connectionTimeout;
      if (!retriable) {
        commonPrint.log(
          'getFileResponseForUrl error ${compactError(directErr)} '
          'body=${directErr.response?.data}',
          logLevel: LogLevel.warning,
        );
        rethrow;
      }
      commonPrint.log(
        'getFileResponseForUrl 直连失败(${directErr.type.name})，回落内核代理重试',
        logLevel: LogLevel.warning,
      );
      return await _downloadWith<Uint8List>(_clashDio, url, options);
    }
  }

  Future<Response<String>> getTextResponseForUrl(String url) async {
    try {
      return await _download<String>(url, ResponseType.plain);
    } catch (e) {
      commonPrint.log(
        'getTextResponseForUrl error ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
      rethrow;
    }
  }

  /// Null when this build is current; throws when GitHub cannot be asked.
  /// 软件更新检查：走**面板下发**的版本（`/client/app/getVersion`），
  /// 面板不可用时回退站点 OSS 配置。不再查 GitHub 官方仓库 —— 二开如果拿
  /// 官方版本会让用户装回官方客户端。
  ///
  /// 返回 {version, build, download, notes, force}，与面板字段一一对应。
  Future<Map<String, dynamic>?> checkForUpdate() async {
    final version = globalState.packageInfo.version;
    final localBuild = globalState.packageInfo.buildNumber;
    bool buildIsNewer(String? remoteBuild) {
      final r = int.tryParse((remoteBuild ?? '').trim());
      final l = int.tryParse(localBuild.trim());
      return r != null && l != null && r > l;
    }

    final platformKey = system.isWindows
        ? 'windows'
        : system.isMacOS
        ? 'macos'
        : system.isAndroid
        ? 'android'
        : system.isLinux
        ? 'linux'
        : 'ios';
    try {
      final panel = await SiteApi.appVersion();
      if (panel != null && panel.isNotEmpty) {
        final remoteVersion =
            (panel['${platformKey}_version'] ?? panel['version'])?.toString();
        final download =
            (panel['${platformKey}_download_url'] ??
                    panel['download'] ??
                    panel['download_url'])
                ?.toString();
        final minSupported =
            (panel['${platformKey}_min_version'] ??
                    panel['min_version'] ??
                    panel['lfexp_min_version'])
                ?.toString();
        final remoteBuild = panel['${platformKey}_build']?.toString();
        final minBuild = panel['${platformKey}_min_build']?.toString();
        final notes = (panel['notes'] ?? currentSite.notes)?.toString();
        final forceByVersion =
            minSupported != null &&
            minSupported.isNotEmpty &&
            compareVersions(minSupported, version) > 0;
        final forceByBuild =
            (minSupported == null ||
                minSupported.isEmpty ||
                compareVersions(minSupported, version) == 0) &&
            buildIsNewer(minBuild);
        final force = forceByVersion || forceByBuild;
        final remote = remoteVersion ?? '';
        final versionCmp = remote.isEmpty
            ? -1
            : compareVersions(remote, version);
        final hasUpdate =
            versionCmp > 0 ||
            (versionCmp == 0 && buildIsNewer(remoteBuild)) ||
            force;
        if (!hasUpdate) return null;
        final displayVersion = remote.isNotEmpty
            ? remote
            : (minSupported ?? version);
        return {
          'version': displayVersion,
          'build': remoteBuild ?? '',
          'download': (download != null && download.isNotEmpty)
              ? download
              : (currentSite.website ?? ''),
          'notes': notes ?? '',
          'force': force,
        };
      }
    } catch (e) {
      commonPrint.log(
        'checkForUpdate(panel) failed: $e',
        logLevel: LogLevel.warning,
      );
    }
    // 兜底：远程站点配置（OSS）
    final remoteVersions = currentSite.version;
    if (remoteVersions == null) return null;
    final remoteVersion = remoteVersions[platformKey];
    if (remoteVersion == null || remoteVersion.isEmpty) return null;
    if (compareVersions(remoteVersion, version) <= 0) return null;
    final minSupported = currentSite.minSupportedVersion;
    final force =
        minSupported != null &&
        minSupported.isNotEmpty &&
        compareVersions(minSupported, version) > 0;
    final download = currentSite.download;
    return {
      'version': remoteVersion,
      'download': (download != null && download.isNotEmpty)
          ? download
          : (currentSite.website ?? ''),
      'notes': currentSite.notes ?? '',
      'force': force,
    };
  }

  /// The release page redirect still answers once the hourly API quota is spent.
  Future<Map<String, dynamic>> latestRelease() async {
    // 本产品不走 GitHub 自更新（repository 为空），不要拼出 repos// 这种地址。
    if (repository.isEmpty) {
      throw UnsupportedError('self-update is disabled for this build');
    }
    try {
      final response = await dio.get<Map<String, dynamic>>(
        'https://api.github.com/repos/$repository/releases/latest',
        options: Options(responseType: ResponseType.json),
      );
      return response.data!;
    } on DioException catch (error) {
      commonPrint.log(
        'latest release API failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    final response = await dio.get<void>(
      'https://github.com/$repository/releases/latest',
      options: Options(
        followRedirects: false,
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    final location = response.headers.value(HttpHeaders.locationHeader);
    final segments = Uri.tryParse(location ?? '')?.pathSegments ?? const [];
    final tagIndex = segments.indexOf('tag') + 1;
    if (tagIndex == 0 || tagIndex >= segments.length) {
      throw FormatException('No release tag in the redirect', location);
    }
    return {'tag_name': segments[tagIndex]};
  }

  Future<String> downloadVerifiedRelease({
    required String tag,
    required String name,
    required String directory,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final checksums = updateChecksumsName(tag);
    final sums = await _releaseFile(
      checksums,
      () => releaseDio.getUri<String>(
        releaseAssetUri(tag, checksums),
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      ),
    );
    final expected = releaseChecksum(sums.data ?? '', name);
    if (expected == null) {
      throw ReleaseFileMissingException(name);
    }
    final path = join(directory, name);
    final uri = releaseAssetUri(tag, name);
    await _releaseFile(name, () async {
      if (app case final android?) {
        await android.downloadFile(
          uri,
          path,
          title: name,
          onReceiveProgress: onReceiveProgress ?? (_, _) {},
          cancelToken: cancelToken ?? CancelToken(),
        );
      } else {
        await releaseDio.downloadUri(
          uri,
          path,
          onReceiveProgress: onReceiveProgress,
          cancelToken: cancelToken,
        );
      }
    });
    if (await fileSha256(path) != expected) {
      throw ReleaseNotVerifiedException(name);
    }
    return path;
  }
}

// DownloadManager reports an HTTP failure by its status code.
Future<T> _releaseFile<T>(String name, Future<T> Function() fetch) async {
  try {
    return await fetch();
  } on DioException catch (error) {
    if (error.response?.statusCode == HttpStatus.notFound) {
      throw ReleaseFileMissingException(name);
    }
    rethrow;
  } on SystemDownloadException catch (error) {
    if (error.reason == HttpStatus.notFound) {
      throw ReleaseFileMissingException(name);
    }
    rethrow;
  }
}

final request = Request();

/// Some subscription servers send a gzip or zlib body without saying so in
/// Content-Encoding, which is the only signal dart:io decompresses on.
Uint8List decompressUnlabeled(Uint8List bytes) {
  final codec = switch (bytes) {
    [0x1f, 0x8b, ...] => gzip,
    [0x78, final flags, ...] when (0x78 << 8 | flags) % 31 == 0 => zlib,
    _ => null,
  };
  if (codec == null) {
    return bytes;
  }
  try {
    return Uint8List.fromList(codec.decode(bytes));
  } on FormatException {
    return bytes;
  }
}

/// dart:io turns [Uri.userInfo] into Basic credentials still percent-encoded.
@visibleForTesting
({Uri uri, Map<String, Object> headers}) downloadTarget(String url) {
  final uri = url.webUri ?? Uri.parse(url);
  if (uri.userInfo.isEmpty) {
    return (uri: uri, headers: const {});
  }
  final credentials = uri.userInfo.split(':').map(_decodeUserInfo).join(':');
  return (
    uri: uri.replace(userInfo: ''),
    headers: {
      HttpHeaders.authorizationHeader:
          'Basic ${base64.encode(utf8.encode(credentials))}',
    },
  );
}

String _decodeUserInfo(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return value;
  }
}

String? getFileNameForDisposition(String? disposition) {
  if (disposition == null) return null;
  final parseValue = HeaderValue.parse(disposition);
  final parameters = parseValue.parameters;
  final fileNamePointKey = parameters.keys.firstWhere(
    (key) => key == 'filename*',
    orElse: () => '',
  );
  if (fileNamePointKey.isNotEmpty) {
    final res = parameters[fileNamePointKey]?.split("''") ?? [];
    if (res.length >= 2) {
      return Uri.decodeComponent(res[1]);
    }
  }
  final fileNameKey = parameters.keys.firstWhere(
    (key) => key == 'filename',
    orElse: () => '',
  );
  if (fileNameKey.isEmpty) return null;
  return parameters[fileNameKey];
}
