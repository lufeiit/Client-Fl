/// 面板（订阅/登录）错误分类（纯函数，桌面 / iOS **同源**）。
///
/// 契约 fixture：`test/fixtures/contract_panel_failure.json` +
/// `test/common/contract_panel_failure_test.dart`（两端字节一致，sha256 守卫）。
///
/// 背景：面板对**低于 `lfexp_min_version` 的客户端**直接 `response('', 403)` 并带
/// `X-LFExp-Update: 1` / `X-LFExp-Min-Version` / `X-LFExp-Version` 头（见
/// `ua_version.dart` 注释里的实测）。这个 403 **不是**普通网络错误：必须识别为
/// “强制更新”，否则用户只会看到“网络异常”，无法知道要升级。
///
/// 另：设备超限 / 风控拦截时面板返回 `403 + X-LFExp-Block: <reason>`（仅自研客户端，
/// UA 前缀 `LFExp-`；见面板 `Client.php`）——同样必须区分于普通网络错误，
/// 客户端才能给出“请解绑设备 / 被风控拦截”的准确提示。
///
/// 本模块**不 import dio**：入参 `source` 传 `DioExceptionType.name`
/// （`unknown` / `badResponse` / `connectionTimeout` / `cancel` …），`headers`
/// 的键约定为**小写**（Dio 的 `Headers.value()` 本身大小写不敏感）。
library;

/// 分类结果。
enum PanelFailureKind {
  /// 面板版本门禁：`403 + x-lfexp-update: 1` ⇒ 必须升级后才能继续。
  forceUpdate,

  /// 面板订阅准入拦截：`403 + x-lfexp-block: <reason>`（设备超限 / 风控拦截）。
  ///
  /// reason 为面板稳定 token（`device_quota_exceeded` / `block_ip` / `block_ua` /
  /// `cloud_*` / `block_user`）；仅自研客户端（UA 前缀 `LFExp-`）会收到该头。
  blocked,

  /// 面板**登录会话**失效：`401`，或 `403` + 面板话术「未登录或登陆已过期」
  /// （`app/Http/Middleware/User.php`：面板从不回 401，会话死了也是 403）。
  ///
  /// 这一类的正确处置是**回登录墙**，不是重试：会话没了，重试多少次都是同一个 403。
  /// 真机取证（2026-10-28 面板访问日志）：同一 IP 一小时内把 `getSubscribe` 的 403
  /// 撞了 9 次、全天如此，且没有任何 login/user/info —— 就是把这一类当成了网络错误，
  /// 于是每轮刷新都在白打，用户侧永远停在「网络异常」。
  authExpired,

  /// **订阅链接**失效：`403` + `token is error` / `token is null`
  /// （`app/Http/Middleware/Client.php`，阅后即焚 token 已消费 / TOTP 窗口已过）。
  ///
  /// 与 [authExpired] 的区别决定处置：**这条可以救** —— 重新调 `getSubscribe`
  /// 拿一个新 token 就能继续，所以刷新循环对它照旧重试；登录会话失效则不许重试。
  linkExpired,

  /// 普通 HTTP 错误响应（含 403 但**不是**版本门禁/准入拦截/会话失效/链接失效、
  /// 以及无状态码的情况）。
  networkError,

  /// 连接层未知错误（`DioExceptionType.unknown`），与状态码无关。
  unknownNetworkError,

  /// 其它类型（超时/取消/连接失败…）：调用方**原样 rethrow**，保持既有语义。
  rethrowException,
}

/// 分类结果载体；[minVersion]/[currentVersion] 仅在 [PanelFailureKind.forceUpdate] 时有值，
/// [blockReason] 仅在 [PanelFailureKind.blocked] 时有值。
class PanelFailure {
  const PanelFailure(
    this.kind, {
    this.minVersion = '',
    this.currentVersion = '',
    this.blockReason = '',
  });

  final PanelFailureKind kind;
  final String minVersion;
  final String currentVersion;
  final String blockReason;
}

/// 面板「会话失效」话术（`Middleware/User.php` 的 abort 文案，中英文变体一并认）。
const _authExpiredHints = [
  '未登录',
  '登陆已过期',
  '登录已过期',
  'unauthenticated',
  'not logged in',
];

/// 面板「订阅链接失效」话术（`Middleware/Client.php`：token 已消费 / 窗口已过）。
const _linkExpiredHints = ['token is error', 'token is null', 'token_error'];

bool _containsAny(String text, List<String> hints) {
  for (final hint in hints) {
    if (text.contains(hint)) return true;
  }
  return false;
}

/// 把一次面板请求失败归到 [PanelFailureKind]。
///
/// 判定顺序即契约：`unknown` 优先于状态码；`badResponse` 先看版本门禁头
/// （必须是字面 `1`），再看准入拦截头（`x-lfexp-block` 非空），然后按面板回体的
/// 话术分「会话失效 / 链接失效」（[message]：`DioException.response` 里的 message
/// 字段，拿不到就传空串）；其余类型一律 [PanelFailureKind.rethrowException]。
PanelFailure classifyPanelFailure({
  required String source,
  int? statusCode,
  Map<String, String> headers = const {},
  String message = '',
}) {
  if (source == 'unknown') {
    return const PanelFailure(PanelFailureKind.unknownNetworkError);
  }
  if (source == 'badResponse') {
    if (statusCode == 403 && (headers['x-lfexp-update'] ?? '') == '1') {
      return PanelFailure(
        PanelFailureKind.forceUpdate,
        minVersion: headers['x-lfexp-min-version'] ?? '',
        currentVersion: headers['x-lfexp-version'] ?? '',
      );
    }
    final blockReason = headers['x-lfexp-block'] ?? '';
    if (statusCode == 403 && blockReason.isNotEmpty) {
      return PanelFailure(PanelFailureKind.blocked, blockReason: blockReason);
    }
    // 会话失效：面板对会话死亡从不回 401，一律 403 +「未登录或登陆已过期」
    //（`Middleware/User.php:20/23` 实测：无 token / 坏 token / 会话已删，三种回体一字不差）。
    // 401 直接算会话失效，是给面板改用 401 语义留的位置。
    final lower = message.toLowerCase();
    if (statusCode == 401 ||
        (statusCode == 403 && _containsAny(lower, _authExpiredHints))) {
      return const PanelFailure(PanelFailureKind.authExpired);
    }
    // 订阅链接失效：与登录会话无关，重取一次 getSubscribe 即可继续。
    if (statusCode == 403 && _containsAny(lower, _linkExpiredHints)) {
      return const PanelFailure(PanelFailureKind.linkExpired);
    }
    return const PanelFailure(PanelFailureKind.networkError);
  }
  return const PanelFailure(PanelFailureKind.rethrowException);
}

/// 把 Dio 的响应头折成小写键的 `Map<String, String>`（供 [classifyPanelFailure] 使用）。
///
/// `raw` 允许为 null；多值头按 `,` 连接（与 HTTP 语义一致）。
Map<String, String> lowerCaseHeaders(Map<String, List<String>>? raw) {
  if (raw == null || raw.isEmpty) {
    return const {};
  }
  return {
    for (final entry in raw.entries)
      entry.key.toLowerCase(): entry.value.join(','),
  };
}

/// 面板稳定码（`abort_error()` 的 `code` 字段）里属于**确定性拒绝**的那一组。
///
/// 语义：这类答复换个镜像、换条一次性 token 再来一次也一模一样，重试只会白打面板。
/// 典型来源（2026-10-31 审计 P-03）：`getSubscribe` 对设备超限 / 设备名不允许 /
/// 套餐不存在 / 用户不存在回 403 或 500，客户端原先把它们一律糊成「内部错误」，
/// 于是每轮刷新按 `maxTries × 候选地址数` 空转，日志里刷满同一条 403。
const Set<String> deterministicPanelCodes = {
  'device_binding_limit',
  'device_name_not_allowed',
  'plan_not_found',
  'user_not_found',
  'subscription_unavailable',
  'no_nodes_available',
};

/// [code] 是否属于「重试无意义」的确定性拒绝（null / 未知码一律 false）。
bool isDeterministicPanelCode(String? code) =>
    code != null && deterministicPanelCodes.contains(code);
