import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

/// 强制 IPv4 连接（OSS / 面板探测用：订阅/OSS 会在内核起来之前请求）。
Future<ConnectionTask<Socket>> connectPanelV4(
  Uri uri,
  String? proxyHost,
  int? proxyPort,
) async {
  final host = (proxyHost != null && proxyHost.isNotEmpty)
      ? proxyHost
      : uri.host;
  final port = proxyPort ?? uri.port;
  final watch = Stopwatch()..start();
  final addrs = await InternetAddress.lookup(
    host,
    type: InternetAddressType.IPv4,
  ).timeout(const Duration(seconds: 5));
  final lookupMs = watch.elapsedMilliseconds;
  if (addrs.isEmpty) {
    throw Exception('IPv4 lookup failed for $host');
  }
  // LFEXP: 把 DNS 与建连拆开记（面板请求慢时用来区分「解析慢」还是「等响应」）。
  final task =
      ((proxyHost == null || proxyHost.isEmpty) && uri.isScheme('https'))
      ? await SecureSocket.startConnect(
          addrs.first,
          port,
          onBadCertificate: isIssuedByLfCa,
        )
      : await Socket.startConnect(addrs.first, port);
  final connectMs = watch.elapsedMilliseconds - lookupMs;
  if (lookupMs + connectMs >= 300) {
    commonPrint.log(
      '[NET] $host:$port lookup=${lookupMs}ms connect=${connectMs}ms',
      logLevel: LogLevel.debug,
    );
  }
  return task;
}

/// 面板相关的网络探活：订阅入口探测与 API 地址探测。
///
/// 放在 `lib/custom/http/` 里，官方 `common/request.dart` 只保留调用点，
/// 升级时不用逐行冲突。
extension PanelHttpProbe on Request {
  Future<int?> probeSubscribeHost(String url, {int timeoutMs = 3000}) async {
    // 探活 URI 走纯模块（与 iOS 同源）：只替换 path+query，保留 scheme/host/port；
    // 解析不出 host（空串/相对地址）返回 null ⇒ 调用方判为不可达。
    final probeUri = SubscribeHosts.buildProbeUri(url);
    if (probeUri == null) return null;
    final sw = Stopwatch()..start();
    try {
      await dio
          .get<Uint8List>(
            probeUri.toString(),
            options: Options(
              responseType: ResponseType.bytes,
              connectTimeout: Duration(milliseconds: timeoutMs),
              receiveTimeout: Duration(milliseconds: timeoutMs),
              sendTimeout: Duration(milliseconds: timeoutMs),
              // 只探测：HEAD 不一定被所有入口支持，用短超时 GET 并丢弃 body
              headers: {'User-Agent': 'LFExp-Probe/1.0'},
            ),
          )
          // 兜底超时（2026-10-26 审核）：域名解析发生在我们自己的 connectionFactory
          // （connectV4 里的 InternetAddress.lookup）里，上面三个超时都管不到它；
          // 调用方是 Future.wait，没有这层 .timeout 时一个 DNS/SYN 黑洞就会让
          // 「选最快入口」永远不返回（不是慢，是卡死）。
          .timeout(Duration(milliseconds: timeoutMs * 2 + 500));
      return sw.elapsedMilliseconds;
    } on DioException catch (e) {
      // 无 token 探活端点返回 4xx（400/403）属正常——已拿到响应即链路通
      if (e.response != null) return sw.elapsedMilliseconds;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// API 地址的**直连**探活：通的返回往返毫秒，不通返回 null。
  ///
  /// 跟 [probeSubscribeHost] 最大的区别是**判据更严**：那里「有 HTTP 响应就算通」，
  /// 这里不行 —— 地址前缀配错时 nginx 会在 0.1s 内丢回一个 401 的 HTML（本机对现网
  /// 地址实测），算活就会把一个根本打不通 API 的地址排到最前面。所以要求
  /// 状态码 200 **且** body 是 `{"data":{...}}`（判据在 [ApiHosts.isPanelAppResponse]）。
  ///
  /// 用 `ResponseType.plain` 自己解析：内容类型不可信（中间层可能把 JSON 报成 text/html），
  /// 交给 dio 的 json 转换反而会歪掉。
  Future<int?> probeApiBase(String probeUrl, {int timeoutMs = 3000}) async {
    final sw = Stopwatch()..start();
    try {
      final response = await dio
          .get<String>(
            probeUrl,
            options: Options(
              responseType: ResponseType.plain,
              connectTimeout: Duration(milliseconds: timeoutMs),
              receiveTimeout: Duration(milliseconds: timeoutMs),
              sendTimeout: Duration(milliseconds: timeoutMs),
              headers: {'User-Agent': ApiHosts.probeUserAgent},
              // 非 2xx 也把响应拿回来，由判据决定算不算活（401/404/502 都是「不通」）
              validateStatus: (_) => true,
            ),
          )
          // 兜底超时：跟订阅探活同样的理由 —— 域名解析发生在我们自己的
          // connectionFactory 里，上面三个超时管不到它，没有这层就会卡死整轮
          // （调用方是 Future.wait）。
          .timeout(Duration(milliseconds: timeoutMs * 2 + 500));
      Object? body;
      try {
        body = jsonDecode(response.data ?? '');
      } catch (_) {
        body = null;
      }
      return ApiHosts.isPanelAppResponse(response.statusCode, body)
          ? sw.elapsedMilliseconds
          : null;
    } catch (_) {
      // 连接层失败、DNS 黑洞、兜底超时、body 解析不出：都算不可用
      return null;
    }
  }
}
