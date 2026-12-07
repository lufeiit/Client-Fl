/// API 地址测活的**纯逻辑**：拼探测地址、判「这真是面板应用在答」、按延迟排序、判缓存还新不新。
///
/// 规矩跟 `subscribe_hosts.dart` 一样：这个文件不碰网络、不碰存储、不碰 UI，所以能离线
/// 喂 fixture 测（`test/common/api_hosts_test.dart`）。真正发请求的那层在
/// `api_host_probe.dart`，它把测到的延迟写回这里（[ApiHosts.recordProbe]），这样
/// `site_api._bases` 这类**同步**取值的地方也能免费用上最近一次测量。
///
/// 为什么要加这件事（2026-10-29，用户视角取证）：OSS 下发的 `domain` 列表过去是**按顺序**
/// 硬试的，而现网出现过「TCP 连得上、HTTP 永不应答」的地址（154.219.117.160 的 18181/18182，
/// 从面板机和从本机分别试都不应答，换个视角连 TCP 都连不上）。它排在列表前面时，用户要先吃满
/// 一次 10s 连接 / 15s 接收超时才轮到下一个地址 —— 「打开开关后转圈十几秒才连上」就是这么来的。
class ApiHosts {
  /// 探测路径后缀。列表里的每一项本身就是完整基地址、**已经带品牌前缀**（现网形如
  /// `http://1.2.3.4:18182/lufei`），所以这里只往后接路径，不去猜前缀。
  ///
  /// 这跟 [SubscribeHosts.buildProbeUri] 不一样，那里是整段替换 path（订阅入口的 path 本身
  /// 是内容的一部分）；这里的 path 是 API 前缀，**丢掉就打到别的应用上去了**。
  ///
  /// 选 `/client/app/getVersion` 而不是 `/guest/comm/config`：本机实测前者 ~0.54s、后者
  /// ~0.9-1.1s，两者都是免登录的 GET、都回 `{"data":{...}}`，取快的那个。
  ///
  /// 为什么不取 `ApiPaths.defaults.appVersion`：main 分支的 ApiPaths 有这个字段、ios 分支
  /// 没有（那边写死在 `site_api.appVersion`）。常量写在这里，两个分支才能保持一字不差。
  static const String probePath = '/client/app/getVersion';

  /// 探活专用的 UA：不带用户凭据、不带订阅 token，也不冒充订阅客户端。
  static const String probeUserAgent = 'LFExp-Probe/1.0';

  /// 单个地址的探活超时。
  ///
  /// 2026-11-19：3000 → 1500。并发探活是整轮结束才排序的，一个死地址就会让
  /// 「刷新订阅」白等满 3 秒（实测登录段 4.1s 里有 3.4s 耗在这）。现网最快入口
  /// 通常 600~700ms，1.5s 足够分出快慢；真慢到 1.5s 以上的地址只是被垫到最后，
  /// 不会被删，仍然可用。
  static const int probeTimeoutMs = 1500;

  /// 一轮测量的有效期。
  ///
  /// 2026-11-19：60 → 300。刷新订阅通常隔几分钟以上才点一次，60 秒等于每次都重探；
  /// 5 分钟内复用上一轮结果，站点真挂了最多耽误 5 分钟（探活只决定先后顺序，
  /// 打不通仍会按顺序回退到下一个地址）。
  static const int cacheTtlSeconds = 300;

  /// base + 探测后缀。列表项可能带尾斜杠、可能是 `http`/`https`、也可能被远程配歪了
  /// （空串、没有 scheme）。拼不出来就返回 null，调用方按「不可用」处理。
  static String? buildProbeUrl(String base) {
    var s = base.trim();
    // 尾斜杠和它后面露出来的空白一起清：远程配的 base 常有 `http://x.test/lufei / ` 这种。
    for (;;) {
      final t = s.trimRight();
      if (!t.endsWith('/')) {
        s = t;
        break;
      }
      s = t.substring(0, t.length - 1);
    }
    if (s.isEmpty) return null;
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return '$s$probePath';
  }

  /// 「这真的是面板应用在答」的判据：成功响应必须是 200 + `{"data":{...}}`。
  ///
  /// 光看「有没有 HTTP 响应」在这里不够 —— 地址前缀配错时 nginx 会在 0.1s 内丢回一个
  /// 401 的 HTML（本机对现网地址实测）。订阅镜像那层可以「有响应即通」（那边有 token
  /// 校验兜着，且 4xx 就说明入口活着），这层要是照抄，就会把根本打不通 API 的地址排到最前。
  static bool isPanelAppResponse(int? statusCode, Object? body) {
    if (statusCode != 200) return false;
    final data = body is Map ? body['data'] : null;
    return data is Map;
  }

  /// 按实测延迟排序：**通的排前面（快的更前）**，没测过的保持原序跟在后面，
  /// 探过但不通的**垫到最后**。
  ///
  /// 垫最后而不是删掉，是刻意的：万一这批地址只剩一个是通的、而它刚好在抖动，
  /// 删掉了就连「撞运气」的地方都没有了；全都不通时列表保持原样，等于没测活。
  /// 并列时按列表里原有的先后（不做二次裁决）。
  static List<String> orderByLatency(
    List<String> candidates,
    Map<String, int?> latency,
  ) {
    // (base, ms, 首次出现的下标)。带上标是为了让「并列取先出现者」确定、可测。
    final firstSeen = <String, int>{};
    final alive = <_TimedBase>[];
    final unknown = <String>[];
    final dead = <String>[];
    for (var i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      if (!latency.containsKey(base)) {
        unknown.add(base);
        continue;
      }
      final ms = latency[base];
      if (ms == null) {
        dead.add(base);
        continue;
      }
      final seen = firstSeen.putIfAbsent(base, () => alive.length);
      if (seen >= alive.length) {
        alive.add(_TimedBase(base: base, ms: ms, index: alive.length));
      }
    }
    alive.sort((a, b) {
      final byMs = a.ms.compareTo(b.ms);
      return byMs != 0 ? byMs : a.index.compareTo(b.index);
    });
    return [...alive.map((e) => e.base), ...unknown, ...dead];
  }

  static List<String> _measuredBases = const [];
  static Map<String, int?> _latency = const {};
  static DateTime? _measuredAt;

  /// 记下这一轮实测结果（由 `api_host_probe.dart` 写）。[at] 可以注入，测试里用它造「过期」。
  static void recordProbe(
    List<String> bases,
    Map<String, int?> latency, {
    DateTime? at,
  }) {
    _measuredBases = List<String>.unmodifiable(bases);
    _latency = Map<String, int?>.unmodifiable(latency);
    _measuredAt = at ?? DateTime.now();
  }

  /// 清掉测量（测试之间互不串味，以及地址列表换掉时用）。
  static void clearProbeState() {
    _measuredBases = const [];
    _latency = const {};
    _measuredAt = null;
  }

  /// 这批地址的测量还在有效期内吗？要求**测的就是这一批**：地址集合不一样就重测。
  /// 集合相同、只是顺序不同算有效 —— 登录记住的那个地址被挪到最前，不该让整轮测量作废。
  static bool hasFreshProbe(List<String> bases, {DateTime? now}) {
    final at = _measuredAt;
    if (at == null || bases.isEmpty) return false;
    final ageSeconds = (now ?? DateTime.now()).difference(at).inSeconds;
    if (ageSeconds > cacheTtlSeconds) return false;
    final measured = _measuredBases.toSet();
    final wanted = bases.toSet();
    return measured.length == wanted.length && measured.containsAll(wanted);
  }

  /// 用最近一次测量把这批地址排好；**没有新鲜测量就原样返回**。
  ///
  /// 这条是给同步路径用的（面板请求取地址列表的地方）。原样返回等于今天的行为，
  /// 所以「还没测过」既不会更慢也不会变空。
  static List<String> orderWithLastProbe(List<String> bases) {
    if (bases.isEmpty) return bases;
    if (!hasFreshProbe(bases)) return bases;
    return orderByLatency(bases, _latency);
  }
}

class _TimedBase {
  const _TimedBase({required this.base, required this.ms, required this.index});

  final String base;
  final int ms;

  /// 在列表里首次出现的下标，用来让并列有个确定的结果。
  final int index;
}
