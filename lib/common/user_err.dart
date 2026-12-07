import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/l10n/l10n.dart';

/// 客户端**用户可见失败**的统一编号与文案（三族）。
///
/// 设计口径（2026-11-01 业主评审后定稿）：
///  * 编号**不对用户可见** —— 只进日志、测试与文档；屏上只有人话文案；
///  * 文案禁止出现：站点名 / 服务器 / 接口 / API / HTTP / 状态码 / 超时 / 面板 / code；
///  * 归因默认在本机（网络、设备、账号状态），绝不写「站点故障」这类甩锅句；
///  * 每条必须给一个本机就能做的动作（重启、换网络、重新登录、去用户中心解绑、校时）。
///
/// 编号是对外契约：**只增不改不复用** —— 改了老截图就对不上日志。
///
/// 三族：
///   S** 客户端自身（我们这一侧）
///   P** 面板返回（账号 P1x / 订阅 P2x / 订单 P3x / 登录会话 P4x）
///   D** 设备与网络
enum UserErr {
  // ---------- S 族：客户端自身 ----------
  subTimeout('S01'),
  subDecrypt('S02'),
  noNetwork('S03'),
  subLink('S04'),
  subNoNodes('S05'),
  needUpdate('S06'),
  vpnPermission('S07'),

  // ---------- P 族：账号 ----------
  deviceFull('P11'),
  accountSuspended('P12'),
  accountRestricted('P13'),
  securityReview('P15'),
  abuseBanned('P16'),
  userNotFound('P14'),

  // ---------- P 族：订阅 ----------
  subscriptionExpired('P21'),
  subscriptionSoldOut('P22'),
  subscriptionNotRenewable('P23'),
  periodUnavailable('P24'),
  productSoldOut('P25'),
  planNotFound('P26'),
  subscriptionUnavailable('P27'),
  trafficExhausted('P29'),
  subUpdateFailed('P28'),

  // ---------- P 族：订单/余额 ----------
  unpaidOrderExists('P31'),
  insufficientBalance('P32'),
  orderNotFound('P33'),
  orderCreateFailed('P34'),

  // ---------- P 族：操作类（续费/重置流量/表单） ----------
  renewalTimeNotEnough('P51'),
  renewalNotAllowed('P52'),
  resetTrafficNearExpiry('P53'),
  resetTrafficNoSubscription('P54'),
  saveFailed('P55'),
  invalidParameter('P56'),
  requestFailed('P57'),
  ticketMessageTooShort('P58'),

  // ---------- P 族：登录/会话 ----------
  wrongCredentials('P41'),
  authExpired('P42'),
  forceUpdate('P43'),
  deviceBlocked('P44'),
  linkExpired('P45'),
  loginThrottled('P46'),

  // ---------- D 族：设备与网络 ----------
  noInternet('D01'),
  dnsFailed('D02'),
  connectTimeout('D03');

  const UserErr(this.code);

  /// 内部编号（**不显示给用户**，只进日志/测试/文档）。
  final String code;

  /// 这条失败用户能不能自己重试就解决（用于决定要不要给「重试」按钮）。
  bool get retryable => switch (this) {
    UserErr.subTimeout ||
    UserErr.noNetwork ||
    UserErr.subLink ||
    UserErr.subUpdateFailed ||
    UserErr.subscriptionUnavailable ||
    UserErr.noInternet ||
    UserErr.dnsFailed ||
    UserErr.connectTimeout => true,
    _ => false,
  };
}

/// 编号 → 屏上文案（人话，含「怎么办」）。
///
/// 文案在 l10n 里，四种语言同步维护；ja/ru 暂用英文兜底。
String userErrMessage(AppLocalizations l10n, UserErr err) => switch (err) {
  // S 族
  UserErr.subTimeout => l10n.errSubTimeout,
  UserErr.subDecrypt => l10n.errSubDecrypt,
  UserErr.noNetwork => l10n.errNoNetwork,
  UserErr.subLink => l10n.errSubLink,
  UserErr.subNoNodes => l10n.errSubNoNodes,
  UserErr.needUpdate => l10n.errNeedUpdate,
  UserErr.vpnPermission => l10n.errVpnPermission,
  // P1x
  UserErr.deviceFull => l10n.errDeviceFull,
  UserErr.accountSuspended => l10n.errAccountSuspended,
  UserErr.accountRestricted => l10n.errAccountRestricted,
  UserErr.securityReview => l10n.errSecurityReview,
  UserErr.abuseBanned => l10n.errAbuseBanned,
  UserErr.userNotFound => l10n.errUserNotFound,
  // P2x
  UserErr.subscriptionExpired => l10n.errSubscriptionExpired,
  UserErr.subscriptionSoldOut => l10n.errSubscriptionSoldOut,
  UserErr.subscriptionNotRenewable => l10n.errSubscriptionNotRenewable,
  UserErr.periodUnavailable => l10n.errPeriodUnavailable,
  UserErr.productSoldOut => l10n.errProductSoldOut,
  UserErr.planNotFound => l10n.errPlanNotFound,
  UserErr.subscriptionUnavailable => l10n.errSubscriptionUnavailable,
  UserErr.trafficExhausted => l10n.errTrafficExhausted,
  UserErr.subUpdateFailed => l10n.errSubUpdateFailed,
  // P3x
  UserErr.unpaidOrderExists => l10n.errUnpaidOrderExists,
  UserErr.insufficientBalance => l10n.errInsufficientBalance,
  UserErr.orderNotFound => l10n.errOrderNotFound,
  UserErr.orderCreateFailed => l10n.errOrderCreateFailed,
  // P5x
  UserErr.renewalTimeNotEnough => l10n.earlyRenewErrTime,
  UserErr.renewalNotAllowed => l10n.earlyRenewErrNotAllow,
  UserErr.resetTrafficNearExpiry => l10n.errResetTrafficNearExpiry,
  UserErr.resetTrafficNoSubscription => l10n.errResetTrafficNoSubscription,
  UserErr.saveFailed => l10n.errSaveFailed,
  UserErr.invalidParameter => l10n.errInvalidParameter,
  UserErr.requestFailed => l10n.errRequestFailed,
  UserErr.ticketMessageTooShort => l10n.errTicketMessageTooShort,
  // P4x
  UserErr.wrongCredentials => l10n.errWrongCredentials,
  UserErr.authExpired => l10n.authExpiredReLogin,
  UserErr.forceUpdate => l10n.forceUpdateTip,
  UserErr.deviceBlocked => l10n.errDeviceBlocked,
  UserErr.linkExpired => l10n.errLinkExpired,
  UserErr.loginThrottled => l10n.errLoginThrottled,
  // D 族
  UserErr.noInternet => l10n.errNoInternet,
  UserErr.dnsFailed => l10n.errDnsFailed,
  UserErr.connectTimeout => l10n.errConnectTimeout,
};

/// 面板稳定码 → 编号。未收录的返回 null（调用方回退到「原句 + 无编号」）。
UserErr? userErrFromPanelCode(String? code) => switch (code) {
  'device_binding_limit' || 'device_name_not_allowed' => UserErr.deviceFull,
  'account_suspended' => UserErr.accountSuspended,
  'account_restricted' => UserErr.accountRestricted,
  'user_not_found' => UserErr.userNotFound,
  'subscription_expired' => UserErr.subscriptionExpired,
  'subscription_sold_out' => UserErr.subscriptionSoldOut,
  'subscription_not_renewable' => UserErr.subscriptionNotRenewable,
  'period_unavailable' => UserErr.periodUnavailable,
  'product_sold_out' => UserErr.productSoldOut,
  'plan_not_found' => UserErr.planNotFound,
  'subscription_unavailable' => UserErr.subscriptionUnavailable,
  'no_nodes_available' => UserErr.subUpdateFailed,
  'unpaid_order_exists' => UserErr.unpaidOrderExists,
  'insufficient_balance' => UserErr.insufficientBalance,
  'order_not_found' || 'order_not_found_or_paid' => UserErr.orderNotFound,
  'order_create_failed' => UserErr.orderCreateFailed,
  'invalid_credentials' || 'password_error' => UserErr.wrongCredentials,
  'renewal_time_not_enough' => UserErr.renewalTimeNotEnough,
  'renewal_not_allowed' => UserErr.renewalNotAllowed,
  'reset_traffic_near_expiry' => UserErr.resetTrafficNearExpiry,
  'reset_traffic_no_subscription' => UserErr.resetTrafficNoSubscription,
  'save_failed' => UserErr.saveFailed,
  'invalid_parameter' => UserErr.invalidParameter,
  'request_failed' => UserErr.requestFailed,
  'ticket_message_too_short' => UserErr.ticketMessageTooShort,
  'force_update' => UserErr.forceUpdate,
  'account_blocked' || 'device_blocked' => UserErr.deviceBlocked,
  'link_expired' => UserErr.linkExpired,
  // 登录锁定（2026-11-06 契约审计新增码）：屏上仍显示面板原句（带具体分钟数），
  // 这里只是让日志与排查能把「锁定」和「密码错」分开。
  'login_password_limit' => UserErr.loginThrottled,
  _ => null,
};

/// 网络异常 → 用户编号（D 族为主）。
///
/// 为什么单独拆出来：面板 API 那层会把所有网络异常包成 PanelException，
/// 如果统一给 S03「连不上网络」，用户就永远看不到「超时 / 解析失败 / 没联网」
/// 这些更准确、也更好自己排查的区分。分类放在这里，两端共用。
/// 面板订阅准入拦截的稳定 reason → 用户编号。
///
/// 来源：v2board `SubscribeAccessService` 的 `blockedResponse()`，reason 通过
/// `X-LFExp-Block` 头与 `{code, reason}` 正文同时下发。认不出来返回 null，
/// 由调用方决定原样抛出还是兜底成「账号受限」。
/// 面板「订阅不可用」的细分 reason → 用户编号。
///
/// 来源：v2board `UserService::unavailableReason()`，随 403 的
/// `{code: subscription_unavailable, reason: expired|traffic|banned|no_plan}`
/// 一起下发。老面板没有 reason 时返回 null，调用方退回通用文案。
UserErr? userErrFromSubscriptionReason(String reason) {
  return switch (reason.trim()) {
    'expired' => UserErr.subscriptionExpired,
    'traffic' => UserErr.trafficExhausted,
    'banned' => UserErr.accountSuspended,
    'no_plan' => UserErr.planNotFound,
    _ => null,
  };
}

UserErr? userErrFromBlockReason(String reason) {
  final r = reason.trim();
  if (r.isEmpty) return null;
  if (r == 'device_quota_exceeded' || r == 'device_binding_limit') {
    return UserErr.deviceFull;
  }
  if (r == 'device_name_not_allowed') return UserErr.deviceBlocked;
  if (r == 'block_ip' || r == 'block_ua') return UserErr.deviceBlocked;
  if (r == 'block_user') return UserErr.securityReview;
  if (r == 'abuse_guard') return UserErr.abuseBanned;
  if (r.startsWith('cloud_')) return UserErr.deviceBlocked;
  if (r == 'subscription_unavailable') return UserErr.subscriptionUnavailable;
  return null;
}

UserErr? userErrFromNetworkError(Object error) {
  if (error is HandshakeException) {
    // 2026-11-19：v3 协议不依赖时间，客户端不再做时间检测，握手失败按网络
    // 不通归类（证书/劫持/线路问题），不再引导用户去改系统时间。
    return UserErr.noNetwork;
  }
  if (error is TimeoutException) return UserErr.connectTimeout;
  if (error is SocketException) {
    final text = error.toString().toLowerCase();
    if (text.contains('failed host lookup') ||
        text.contains('name or service not known') ||
        text.contains('nodename nor servname') ||
        text.contains('temporary failure in name resolution')) {
      return UserErr.dnsFailed;
    }
    // 连不上但能解析：多半是本机没网（Wi-Fi 未连 / 飞行模式 / 网线没插）
    return UserErr.noInternet;
  }
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return UserErr.connectTimeout;
      case DioExceptionType.connectionError:
        return userErrFromNetworkError(error.error ?? error);
      default:
        return null;
    }
  }
  return null;
}

/// VPN 启动失败 → 用户编号。
///
/// Android/iOS 在用户拒绝「允许添加 VPN 配置」时会抛平台异常，文案各家不同
/// （NEVPNErrorConfigurationPermissionDenied / "permission denied" / "not authorized"…），
/// 统一按关键词识别成 S07，屏上给「需要授权 + 去哪里开」，而不是甩一句平台原文。
UserErr? userErrFromVpnStart(Object error) {
  final text = '$error'.toLowerCase();
  if (text.contains('permission') ||
      text.contains('denied') ||
      text.contains('not authorized') ||
      text.contains('nevpn') ||
      text.contains('user did not allow')) {
    return UserErr.vpnPermission;
  }
  return null;
}
