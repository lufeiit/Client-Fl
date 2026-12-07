import 'dart:convert';
import 'dart:typed_data';

import 'site_configs.g.dart';

/// 健康订阅入口（面板 `/client/subscribe-hosts`）的**纯逻辑**：
/// 解析响应 / 拼接订阅 URL / 从探活结果里选最快。
///
/// 为什么单独成文件：这三步不碰网络与 UI，可以离线 fixture 测试
/// （空列表、非法 JSON、base 尾斜杠、fallback 带不带 path/query、全部超时、
/// 并列最快……），不必依赖真面板与真节点。
///
/// 链路：`panelGetSubscribeHosts()` 拿到加密的入口列表 → `Request.probeSubscribeHost()`
/// 逐条并发探活 → 这里的 [pickFastest] 选最快 → `_downloadPanelSubscribe(best)`。
/// 任何一步失败都由调用方回退到 `getSubscribe` 返回的原始 URL。
class SubscribeHosts {
  const SubscribeHosts._();

  /// 探活端点（只换 path+query，保留入口的 scheme/host/port）。
  ///
  /// 该端点**不需要 token**：无 token 时会返回 4xx，但"已经拿到响应"就说明
  /// 链路是通的，探活据此判定可达（见 `Request.probeSubscribeHost`）。
  ///
  /// 路径前缀按品牌走（`site_brands.yaml` 的 `mirrorProbePath`）：写死某一个
  /// 品牌的前缀，另一个品牌的包里就会带出别人的标识（铁律：包内只有自己）。
  static const probePath = genSiteMirrorProbePath;
  static const probeQuery = 'name=lfexp-probe';

  /// 解析 `/client/subscribe-hosts` 的**明文**响应体：`{"hosts":["https://host:port",...]}`。
  ///
  /// - 非 JSON 对象 / 缺 hosts / hosts 不是数组 ⇒ 空列表（网关未配置时的正常形态）；
  /// - 逐项过滤非字符串、去空白、丢弃空串；
  /// - JSON 本身非法会抛 [FormatException]：调用方在 `try` 里，视作"拿不到列表"回退。
  static List<String> parse(Uint8List data) {
    final decoded = jsonDecode(utf8.decode(data));
    if (decoded is! Map) {
      return const [];
    }
    final hosts = decoded['hosts'];
    if (hosts is! List) {
      return const [];
    }
    return hosts
        .whereType<String>()
        .map((host) => host.trim())
        .where((host) => host.isNotEmpty)
        .toList();
  }

  /// 把入口基础地址与 [fallbackUrl] 的 path+query 拼成完整订阅 URL。
  ///
  /// 列表项只有 `scheme://host:port`，订阅路径与一次性 token 从
  /// `getSubscribe` 返回的 URL 上取（同 host 的 path/token 复用）。
  /// 与桌面实现逐字一致：path 非空时输出 `path?query`（query 为空则留下一个
  /// 无害的 `?`），path 为空时只输出 query。
  ///
  /// ⚠️ 2026-09-22 契约测试修正：fallback **非法/相对地址**（无 host）时不能把它的
  /// path 当订阅路径——`Uri.tryParse('not a url')` 在 Dart 里**不返回 null**
  /// （会解析成空格被编码的相对引用），旧写法会拼出
  /// `https://hostnot%20a%20url?` 这种垃圾 URL。判据改为"解析成功 **且带 host**"。
  /// （桌面端内联副本需同步，见 `test/common/contract_ua_subscribe_hosts_test.dart`）
  static String joinPathAndQuery(String base, String fallbackUrl) {
    final uri = Uri.tryParse(fallbackUrl);
    final usable = uri != null && uri.host.isNotEmpty;
    final pathAndQuery = !usable
        ? ''
        : uri.path.isNotEmpty
        ? '${uri.path}?${uri.query}'
        : '${uri.query.isNotEmpty ? '?' : ''}${uri.query}';
    return '${_baseOrigin(base)}$pathAndQuery';
  }

  /// 入口串归一化成 `scheme://host[:port]`（2026-10-31 审计 P-16）。
  ///
  /// 面板下发的入口本应只有 origin，但 `v2board.subscribe_url` 是人工配置项，
  /// 写成 `https://x/lufei` 时旧实现会把 fallback 的 path 直接续在后面，
  /// 拼出 `/lufei/lufei-d1?token=…` 这种必然 404 的地址。这里只取 origin。
  /// 解析不出 host 时退回原串（去掉尾斜杠），保持旧行为。
  static String _baseOrigin(String base) {
    final trimmed = base.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) {
      return _trimTrailingSlash(trimmed);
    }
    return uri.hasPort
        ? '${uri.scheme}://${uri.host}:${uri.port}'
        : '${uri.scheme}://${uri.host}';
  }

  /// 探活用的 URI：**只替换 path 与 query**，scheme/host/port 原样保留。
  /// 解析不出 host（空串、相对地址等）返回 null，调用方据此判为不可达。
  static Uri? buildProbeUri(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }
    return uri.replace(path: probePath, query: probeQuery);
  }

  /// 从探活结果里选最快的；[ProbeResult.ms] 为 null 表示不可达，全部不可达返回 null。
  ///
  /// 并列时保留**先出现**的那个（列表顺序 = 面板下发顺序，面板侧已把更优入口排在前面）。
  static String? pickFastest(List<ProbeResult> results) =>
      pickFastestResult(results)?.url;

  /// 同 [pickFastest]，但返回整个结果（调用方需要拿到原始入口串做缓存）。
  static ProbeResult? pickFastestResult(List<ProbeResult> results) {
    ProbeResult? best;
    int? bestMs;
    for (final result in results) {
      final ms = result.ms;
      if (ms == null) {
        continue;
      }
      if (bestMs == null || ms < bestMs) {
        bestMs = ms;
        best = result;
      }
    }
    return best;
  }

  static String _trimTrailingSlash(String base) =>
      base.endsWith('/') ? base.substring(0, base.length - 1) : base;
}

/// 单个入口的探活结果：[ms] 为 null 表示超时/不可达。
class ProbeResult {
  const ProbeResult({required this.url, required this.ms, this.host});

  final String url;
  final int? ms;

  /// 面板下发的**原始入口串**（`scheme://host:port`）。订阅 URL 里的 token 是
  /// 一次性的、不可复用，因此缓存只存入口串（见 `SubscribeHostCache`）。
  final String? host;
}
