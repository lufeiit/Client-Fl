import 'package:fl_clash/models/models.dart';

/// 出口 IP 探测源注册表（网络检测卡片用）。
///
/// 背景（2026-10-23）：内置源全是境外（ipwho.is/ipapi.co/ident.me/ipinfo.io…），
/// 国内直连（开关 OFF）全被墙 ⇒ 检测卡片显示 Timeout，用户误以为故障。
/// 对齐路由面板先例（router-lfexp internal/web/network.go：国内直连源 ipip.net
/// + zxinc，境外源走代理）：**内置列表国内源优先**，且列表可由 oss-config 的
/// `ip-sources` 字段整体替换（你们后台随时可换源，客户端代码不动）。

final _countryNameToCode = <String, String>{
  '中国': 'CN',
  '香港': 'HK',
  '澳门': 'MO',
  '台湾': 'TW',
  '美国': 'US',
  '日本': 'JP',
  '韩国': 'KR',
  '新加坡': 'SG',
  '英国': 'GB',
  '德国': 'DE',
  '法国': 'FR',
  '荷兰': 'NL',
  '俄罗斯': 'RU',
  '加拿大': 'CA',
  '澳大利亚': 'AU',
  '马来西亚': 'MY',
  '泰国': 'TH',
  '越南': 'VN',
  '菲律宾': 'PH',
  '印度尼西亚': 'ID',
  '印度': 'IN',
  '巴西': 'BR',
  '土耳其': 'TR',
  '阿联酋': 'AE',
  '沙特': 'SA',
  '阿拉伯联合酋长国': 'AE',
};

/// 从「中国 湖北 武汉 …」样式的地区文本提取国家码：
/// 取第一个词，中文名查表，两字母视为 ISO 码，否则 UNKNOWN。
///
/// 分隔符必须同时吃空白/制表符与横杠族：zxinc 同一个接口**交替**回两种写法
/// —— 命中 IPv6 时是 `中国\t湖北省\t\t武汉市 …`（制表符），命中 IPv4 时是
/// `中国–湖北–武汉 移动`（短横）。只按空白切词时后一种整体算一个词，查不到
/// 表就直接 UNKNOWN（2026-10-26 同网段实测：两种写法各占一半）。
String countryFromLocationText(String location) {
  for (final token
      in location
          .split(RegExp(r'[\s\t]+|[\-–—‐‑‒−－﹣]+'))
          .where((t) => t.trim().isNotEmpty)) {
    final code = _countryNameToCode[token];
    if (code != null) return code;
    if (token.length == 2 &&
        token.codeUnits.every(
          (u) => (u >= 65 && u <= 90) || (u >= 97 && u <= 122),
        )) {
      return token.toUpperCase();
    }
    return 'UNKNOWN';
  }
  return 'UNKNOWN';
}

/// myip.ipip.net 文本解析：`当前 IP：… 来自于：中国 湖北 武汉 移动`
///
/// 路由面板同款解析先例（network.go ipipnet 分支）。无匹配抛 FormatException，
/// 让 checkIp 计入失败而不是误报成功。
IpInfo parseIpIpText(String body) {
  final m = RegExp(r'当前 IP[：:]\s*(\S+)\s*来自于[：:]\s*(.+)').firstMatch(body);
  if (m == null) {
    throw const FormatException('invalid ipip text');
  }
  return IpInfo(
    ip: m.group(1)!,
    countryCode: countryFromLocationText(m.group(2)!),
  );
}

/// ip.zxinc.org（upaiyun）JSON 解析：`{code,data:{myip,location}}`
IpInfo parseZxincJson(Map<String, dynamic> json) {
  final data = json['data'];
  if (data is Map &&
      data['myip'] is String &&
      data['location'] is String &&
      (data['myip'] as String).isNotEmpty) {
    return IpInfo(
      ip: data['myip'] as String,
      countryCode: countryFromLocationText(data['location'] as String),
    );
  }
  throw const FormatException('invalid zxinc json');
}

/// 纯 IP 文本源（ip.3322.net 一类）：响应体可能就是 `111.60.80.133`，也可能是
/// `当前 IP：111.60.80.133 来自于：…` 样式 —— 两种都取**第一个合法 IPv4**。
///
/// 这类源**不返回地理位置**，countryCode 固定 UNKNOWN：这一级兜底要回答的是
/// 「这台设备能不能出网、出口公网 IP 是多少」，归属地交给更准的源。
/// 2026-10-26 与手机同网段实测：https 200、0.067 s、有 A 记录（强制 IPv4 可用），
/// 是候选里最快最稳的一个，所以补进二级。无合法 IP 时抛 FormatException，
/// 让 checkIp 计入失败而不是误报成功（与 parseIpIpText 同一纪律）。
IpInfo parsePlainIpText(String body) {
  final v4 = RegExp(r"\b(\d{1,3}(?:\.\d{1,3}){3})\b").firstMatch(body);
  final candidate = v4?.group(1);
  if (candidate != null && _isPlainIpv4(candidate)) {
    return IpInfo(ip: candidate, countryCode: "UNKNOWN");
  }
  // 纯 IPv6 出口（关掉强制 IPv4 的场景）：整段只可能是 hex + 冒号，按 token 校验
  for (final token in body.trim().split(RegExp(r"[\s\t]+"))) {
    if (token.contains(":") &&
        RegExp(r"^[0-9a-fA-F:]{2,45}$").hasMatch(token)) {
      return IpInfo(ip: token, countryCode: "UNKNOWN");
    }
  }
  throw const FormatException("no plain ip in body");
}

bool _isPlainIpv4(String value) {
  final parts = value.split(".");
  if (parts.length != 4) return false;
  return parts.every((p) {
    final n = int.tryParse(p);
    return n != null && n >= 0 && n <= 255 && p == n.toString();
  });
}

/// 单个探测源：URL + 解析器。`parser` 取值 json / ipip / zxinc / plain。
class IpSource {
  IpSource._({
    required this.url,
    required this.parser,
    this.ipKey = 'ip',
    this.countryKey = 'country_code',
  });

  factory IpSource.json(
    String url, {
    String ipKey = 'ip',
    String countryKey = 'country_code',
  }) => IpSource._(
    url: url,
    parser: 'json',
    ipKey: ipKey,
    countryKey: countryKey,
  );

  factory IpSource.text(String url, String parser) =>
      IpSource._(url: url, parser: parser);

  /// zxinc 专用：`info.php?type=json` 回的是 JSON（`{code,data:{myip,
  /// location}}`），必须走 [parse] → [parseZxincJson]。以前它挂在 [text] 上，
  /// 被 [isText] 判成文本源，而 [parseText] 没有 zxinc 分支 ⇒ 这条源每次都抛
  /// `not a text source`，从上线起一次都没成功过（2026-10-26 真机 app.log：
  /// `checkIp fail … zxinc … FormatException: not a text source` 无一例外），
  /// 于是国内兜底实际只剩 ipip 一条能给归属地。
  factory IpSource.zxinc(String url) => IpSource._(url: url, parser: 'zxinc');

  /// 从 oss-config `ip-sources` 条目构造；非法返回 null（调用方跳过）。
  static IpSource? tryFromRemote(Object? entry) {
    if (entry is! Map) return null;
    final url = entry['url'];
    if (url is! String || !url.startsWith('http')) return null;
    final parser = entry['parser'] is String
        ? entry['parser'] as String
        : 'json';
    switch (parser) {
      case 'json':
        final ipKey = entry['ipKey'] is String
            ? entry['ipKey'] as String
            : 'ip';
        final countryKey = entry['countryKey'] is String
            ? entry['countryKey'] as String
            : 'country_code';
        return IpSource.json(url, ipKey: ipKey, countryKey: countryKey);
      case 'ipip':
      case 'plain':
        return IpSource.text(url, parser);
      case 'zxinc':
        return IpSource.zxinc(url);
      default:
        return null; // 未知解析器：宁可不加，也不能让检测炸掉
    }
  }

  final String url;
  final String parser;
  final String ipKey;
  final String countryKey;

  /// 响应体是不是**文本**。只有 ipip / plain 两类是文本；zxinc 回的是 JSON
  /// （见 [IpSource.zxinc]），必须按 JSON 处理，否则会被送去 [parseText] 抛错。
  bool get isText => parser == 'ipip' || parser == 'plain';

  /// 这个源能不能给出归属地。plain 源只回 IP（国家固定 UNKNOWN），算作不能定位：
  /// 竞速时据此决定要不要为归属地等一会儿（2026-10-26 真机：国内检查有时显示 UNKNOWN）。
  bool get canLocate => parser != 'plain';

  IpInfo parse(Map<String, dynamic> json) {
    switch (parser) {
      case 'zxinc':
        return parseZxincJson(json);
      case 'json':
        return _parseJsonKeys(json);
      default:
        throw const FormatException('text source: use parseText');
    }
  }

  IpInfo parseText(String body) {
    switch (parser) {
      case 'ipip':
        return parseIpIpText(body);
      case 'plain':
        return parsePlainIpText(body);
      default:
        throw const FormatException('not a text source');
    }
  }

  IpInfo _parseJsonKeys(Map<String, dynamic> json) {
    final ip = json[ipKey];
    final country = json[countryKey];
    if (ip is String && ip.isNotEmpty && country is String) {
      return IpInfo(ip: ip, countryCode: country);
    }
    throw const FormatException('invalid json');
  }
}

/// 一级（默认）探测源 = **出口可见源**：全是境外域名。
///
/// 为什么不能把国内源混进这一级（2026-10-24 用户实测「开着代理仍显示国内
/// IPv6」的根因）：开代理时到 ipip.net 这类国内域名的请求按分流规则走
/// DIRECT，竞速里先回的就是“直连出口”，于是卡片永远显示国内。
/// 境外域名开代理必走代理规则 ⇒ 回来的就是**代理节点出口**；关代理时
/// 若可达，回的也是真实直连出口，两种情况语义都对。
final defaultIpSources = <IpSource>[
  IpSource.json('https://api.ip.sb/geoip'),
  IpSource.json('https://ipwho.is'),
  IpSource.json('https://ipapi.co/json', countryKey: 'country_code'),
  IpSource.json('https://ident.me/json', countryKey: 'country_code'),
  IpSource.json('http://ip-api.com/json', countryKey: 'countryCode'),
  IpSource.json('https://ipinfo.io/json', countryKey: 'country'),
];

/// 二级兜底源 = **国内可达源**：仅当一级全部失败才尝试（checkIp 里分级，
/// 不与一级竞速）。作用：国内环境**关代理**时一级被墙，兜底源仍能出结果
/// （修 2026-10-23 的 Timeout 问题，同时不再破坏“开代理显示代理出口”）。
final defaultDomesticIpSources = <IpSource>[
  IpSource.text('https://myip.ipip.net/', 'ipip'),
  // 原 v6.ip.zxinc.org **只有 AAAA 记录**，在本文件的强制 IPv4 下必然
  // "Failed host lookup … errno = 8"（2026-10-26 真机 + 同网段 dscacheutil 双证：
  // v6./4. 前缀 A 记录均为 0）。换成有 A 记录的 ip.zxinc.org，响应体结构不变
  // （{code,data:{myip,location}}）⇒ 走 zxinc 的 **JSON** 解析器（IpSource
  // .zxinc）：挂在 IpSource.text 上会被当成文本源，10-26 之前每次都抛错。
  IpSource.zxinc('https://ip.zxinc.org/info.php?type=json'),
  // 纯 IP 文本源：最后一道，也是实测最快最稳的一道（https 200 / 0.067s / 有 A 记录）。
  // 只回答「能不能出网 + 出口 IP」，国家固定 UNKNOWN，不要拿它当归属地依据。
  IpSource.text('https://ip.3322.net/', 'plain'),
];

/// 探测结果是否带可用归属地：空串与 `UNKNOWN` 都不算（plain 源固定回 UNKNOWN）。
bool hasUsableCountry(IpInfo info) {
  final code = info.countryCode.trim();
  return code.isNotEmpty && code != 'UNKNOWN';
}

/// 一层竞速的择优口径（两仓库一致）。为什么要这一层：2026-10-26 真机 ——
/// 关代理时二级兜底里最快的是只回 IP 的 plain 源（实测 0.067s），它先到就把
/// 卡片写成 `UNKNOWN`，把随后 0.2~0.6s 回来的 ipip/zxinc 归属地顶掉了；用户看到的
/// 现象是「国内检查有时显示 UNKNOWN，开代理就正常」（开代理走的是一级境外源）。
/// 规则：带归属地的结果立刻定案；只有「能出网但无归属地」的结果时等 [grace]，
/// 期内等到带归属地的就用它，等不到才采纳前者；本层压根没有可定位源时不白等。
/// 策略本身不持有计时器（等窗由 request.dart 驱动），所以可确定性单测。
class IpRacePolicy {
  IpRacePolicy({
    Duration grace = const Duration(milliseconds: 1500),
    bool hasLocatableSource = true,
  }) : _grace = grace,
       _hasLocatableSource = hasLocatableSource;

  final Duration _grace;
  final bool _hasLocatableSource;

  Duration get grace => _grace;

  /// 本层是否值得为归属地等一会儿（全是 plain 源时不等）。
  bool get waitsForLocation => _hasLocatableSource;

  IpInfo? _locationless;
  IpInfo? _decided;

  bool get decided => _decided != null;

  /// 已记下但还没定案的「无归属地」候选。
  IpInfo? get pending => _locationless;

  /// 收到一个成功结果：该定案就返回它，该再等就返回 null。
  IpInfo? accept(IpInfo info) {
    if (_decided != null) return null;
    if (hasUsableCountry(info) || !_hasLocatableSource) {
      _decided = info;
      return info;
    }
    _locationless ??= info;
    return null;
  }

  /// 等待窗到期：采纳记下的那个无归属地候选。
  IpInfo? expire() {
    if (_decided == null && _locationless != null) _decided = _locationless;
    return _decided;
  }

  /// 本层全部失败 / 全部回完时的收尾：有候选也必须交出去，不能退化成「没查到」。
  IpInfo? exhausted() => _decided ?? _locationless;
}

/// 生效列表 = oss 覆盖（若有）否则内置。与站点配置同纪律：
/// **远程为唯一覆盖来源**，拉取失败/缺字段时保持上一份（含内置默认）。
/// 两级各自独立覆盖：`ip-sources` → 一级出口源，`ip-sources-domestic` → 二级兜底源。
class IpSources {
  static List<IpSource> _override = [];
  static List<IpSource> _domesticOverride = [];

  /// 一级（出口）源。
  static List<IpSource> get effective =>
      _override.isEmpty ? defaultIpSources : _override;

  /// 二级（国内兜底）源：一级全失败时才用。
  static List<IpSource> get fallback =>
      _domesticOverride.isEmpty ? defaultDomesticIpSources : _domesticOverride;

  static List<IpSource>? _parse(Object? list) {
    if (list is! List) return null;
    final parsed = <IpSource>[];
    for (final entry in list) {
      final src = IpSource.tryFromRemote(entry);
      if (src != null) parsed.add(src);
    }
    // 空列表/全非法 = 不覆盖（坏配置不能把检测修没）
    return parsed.isEmpty ? null : parsed;
  }

  /// 应用 oss-config 的 `ip-sources` / `ip-sources-domestic` 字段。
  static void applyRemote(Object? ipSources, {Object? domestic}) {
    final primary = _parse(ipSources);
    if (primary != null) _override = primary;
    final fb = _parse(domestic);
    if (fb != null) _domesticOverride = fb;
  }

  static void resetForTest() {
    _override = [];
    _domesticOverride = [];
  }
}
