/// 订阅状态判定（用户中心按钮显示 / 全平台强提醒 共用，阈值单一来源）
/// 阈值与网站 DASHBOARD_CONFIG 规则一致：
/// 续费 = 到期前 7 天内；重置流量 = 剩余流量 <=10% 或耗尽。
///
/// 到期提醒分两档（业主 2026-10-30，方案 C）：
/// - 强档 = 剩余 ≤ [expiringThresholdDays] 天（绝对值，弹窗，与续费按钮/网站同口径）；
/// - 弱档 = 剩余 ≤ [earlyExpiringThresholdDays]（按套餐周期比例，轻提示）。
///   年卡原来要等全年 1.9%（最后 7 天）才第一次被提醒，弱档补上提前量；
///   周期拿不到的订阅弱档自动关闭，行为退回纯 7 天。
library;

/// 续费提醒阈值（天）：强档弹窗 + 用户中心续费按钮，两处共用，
/// 与网站 DASHBOARD_CONFIG 一致——**改动前先对齐网站，别单独动这里**
const int expiringThresholdDays = 7;

/// 低流量阈值（剩余百分比）
const int lowTrafficThresholdPct = 10;

/// 弱档到期提醒的提前量 = 套餐周期（天）的百分比，
/// 并夹在 [earlyExpiringMinDays, earlyExpiringMaxDays] 之间：
/// 月卡 9 天 / 季卡 27 天 / 半年 54 天 / 年卡封顶 110 天。
const double earlyExpiringRatioPct = 30;

/// 弱档提前量下限（天）：周期极短的套餐也不早于此值提醒
const int earlyExpiringMinDays = 8;

/// 弱档提前量上限（天）：年卡最多提前 ~110 天，再早有打扰
const int earlyExpiringMaxDays = 110;

/// 套餐周期字段名 → 天数。`period` 字段值与面板价格键同名
/// （month_price / quarter_price ...），见 user_pages 订单列表的 `_periodName`。
const Map<String, int> subscribePeriodDays = {
  'month_price': 30,
  'quarter_price': 90,
  'half_year_price': 180,
  'year_price': 365,
  'two_year_price': 730,
  'three_year_price': 1095,
};

/// 弱档阈值（天）：阈值 = clamp(周期天数 × [earlyExpiringRatioPct]%,
/// [earlyExpiringMinDays], [earlyExpiringMaxDays])，且不低于强档
/// [expiringThresholdDays]（周期比例再小也不能比弹窗档更晚）。
/// 周期 ≤0（未知/永久）返回 0 = 弱档关闭。
int earlyExpiringThresholdDays(int periodDays) {
  if (periodDays <= 0) return 0;
  final raw = (periodDays * earlyExpiringRatioPct / 100).round();
  return raw.clamp(earlyExpiringMinDays, earlyExpiringMaxDays);
}

/// 从订阅数据（优先）与订单列表（兜底）推断当前套餐周期（天），0 = 未知。
///
/// 前提：面板 `getSubscribe` 目前**不下发**周期字段；`sub` 里出现
/// `period_days`（数字天数）或 `period`（价格键名）时自动采用（服务端补字段
/// 后客户端零改动）。兜底用最近一笔已完成订单：`/user/order/fetch` 的每条
/// 订单带 `period`，但订单与「当前生效订阅」可能错位（改套餐、退款、赠送），
/// 所以只做**有证据的推断**——候选周期要能让「下单时刻 + 周期」的套餐窗口
/// 覆盖实际到期日（±[subscribePeriodMatchTol] 容差），对不上就当未知，
/// 弱档自动关闭。绝不回退成「假设月卡」：猜错的提前量会骚扰不该被提醒的用户。
/// 判据钉在 test/common/reminder_policy_test.dart。
int inferPeriodDays({
  required Map<String, dynamic> sub,
  List<Map<String, dynamic>>? orders,
  int? nowSec,
}) {
  final direct = sub['period_days'];
  if (direct is num && direct.toInt() > 0) return direct.toInt();
  final key = sub['period'];
  if (key is String) {
    final mapped = subscribePeriodDays[key];
    if (mapped != null) return mapped;
  }
  if (orders == null || orders.isEmpty) return 0;
  final periodOf = inferPeriodFromOrders(
    orders,
    expiredAt: sub['expired_at'] is num
        ? (sub['expired_at'] as num).toInt()
        : null,
    nowSec: nowSec,
  );
  return subscribePeriodDays[periodOf] ?? 0;
}

/// 已完成订单 → 周期字段名（弱档推断的兜底路径），推不出返回 null。
///
/// 只信 status==3（已完成）且 [subscribeOrderFreshDays] 天内的订单
/// （面板列表按时间倒序返回，这里仍按 created_at 显式排序、不信服务端顺序）；
/// 从最新往旧取**第一条**「名义周期与套餐窗口吻合」的订单，吻合定义：
/// 下单至今 elapsed + 剩余天数 ≈ 名义周期（±[subscribePeriodMatchTol] 比例容差，
/// 吸收时区/取整/补单误差）。窗口对不上（改套餐、退款后重购、赠送）就继续
/// 找更旧的订单；全部对不上返回 null → 弱档关闭。
String? inferPeriodFromOrders(
  List<Map<String, dynamic>> orders, {
  required int? expiredAt,
  int? nowSec,
}) {
  final expired = expiredAt;
  if (expired == null || expired <= 0) return null;
  final now = nowSec ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final remainingDays = ((expired - now) / 86400).ceil();
  if (remainingDays <= 0) return null;
  final fresh = <Map<String, dynamic>>[];
  for (final o in orders) {
    if ((o['status'] as num?)?.toInt() != 3) continue;
    final period = o['period'];
    if (period is! String || !subscribePeriodDays.containsKey(period)) {
      continue;
    }
    final createdAt = (o['created_at'] as num?)?.toInt() ?? 0;
    if (createdAt <= 0 || now - createdAt > subscribeOrderFreshDays * 86400) {
      continue;
    }
    fresh.add(o);
  }
  fresh.sort(
    (a, b) => ((b['created_at'] as num?) ?? 0).compareTo(
      (a['created_at'] as num?) ?? 0,
    ),
  );
  for (final o in fresh) {
    final period = o['period'] as String;
    final nominal = subscribePeriodDays[period]!;
    final elapsedDays = ((now - ((o['created_at'] as num).toInt())) / 86400)
        .floor();
    // 套餐窗口 = 下单时刻 + 名义周期，应落在到期日附近（±比例容差）
    final implied = elapsedDays + remainingDays;
    final lo = nominal * (1 - subscribePeriodMatchTol);
    final hi = nominal * (1 + subscribePeriodMatchTol);
    if (implied >= lo && implied <= hi) return period;
  }
  return null;
}

/// 弱档兜底推断只信 [subscribeOrderFreshDays] 天内的已完成订单
/// （年卡周期 365 天，窗口必须容纳最旧一笔合法下单）
const int subscribeOrderFreshDays = 400;

/// 套餐窗口吻合判据的比例容差（15%：吸收时区、取整、面板补单误差；
/// 相邻周期 30/90/180/365 彼此相差 >50%，15% 不会把月卡误判成季卡）
const double subscribePeriodMatchTol = 0.15;

/// 由 getSubscribe 返回的订阅数据计算出的状态
class SubscriptionStatus {
  /// 是否有套餐（无订阅时 false）
  final bool hasPlan;

  /// 永久套餐/无到期时间（不触发续费提醒）
  final bool permanent;

  /// 剩余天数（仅 hasPlan && !permanent 时有意义，向上取整）
  final int remainingDays;

  /// 已过期
  final bool expired;

  /// 快到期（强档：0 < 剩余天数 <= expiringThresholdDays，弹窗档；
  /// 用户中心续费按钮与此同口径）
  final bool expiring;

  /// 弱档提前提醒（周期已知且 expiringThresholdDays < 剩余天数 <=
  /// earlyExpiringThresholdDays(periodDays)；轻提示，周期未知恒 false）
  final bool expiringEarly;

  /// 当前套餐周期（天，0 = 未知），见 [inferPeriodDays]
  final int periodDays;

  /// 剩余流量百分比（0-100；total<=0 时 0）
  final double remainingPct;

  /// 流量耗尽
  final bool trafficDepleted;

  /// 低流量（0 < 剩余百分比 <= lowTrafficThresholdPct）
  final bool lowTraffic;

  const SubscriptionStatus({
    required this.hasPlan,
    required this.permanent,
    required this.remainingDays,
    required this.expired,
    required this.expiring,
    this.expiringEarly = false,
    this.periodDays = 0,
    required this.remainingPct,
    required this.trafficDepleted,
    required this.lowTraffic,
  });

  static SubscriptionStatus from(
    Map<String, dynamic> sub, {
    List<Map<String, dynamic>>? orders,
  }) {
    final planId = (sub['plan_id'] as num?)?.toInt();
    final expiredAt = sub['expired_at'] as num?;
    final transferEnable = (sub['transfer_enable'] as num?) ?? 0;
    final used = ((sub['u'] as num?) ?? 0) + ((sub['d'] as num?) ?? 0);
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final hasPlan = planId != null && planId > 0;
    final permanent = expiredAt == null || expiredAt <= 0;
    final remainingDays = hasPlan && !permanent
        ? ((expiredAt - nowSec) / 86400).ceil()
        : 0;
    final expired = hasPlan && !permanent && expiredAt < nowSec;
    final expiring =
        hasPlan &&
        !permanent &&
        remainingDays > 0 &&
        remainingDays <= expiringThresholdDays;
    final periodDays = hasPlan && !permanent
        ? inferPeriodDays(sub: sub, orders: orders)
        : 0;
    final earlyThreshold = earlyExpiringThresholdDays(periodDays);
    final expiringEarly =
        hasPlan &&
        !permanent &&
        earlyThreshold > expiringThresholdDays &&
        remainingDays > expiringThresholdDays &&
        remainingDays <= earlyThreshold;

    final totalBytes = transferEnable;
    final remainingBytes = (transferEnable - used).clamp(0, 1 << 62);
    final double percentage = totalBytes > 0
        ? remainingBytes / totalBytes * 100
        : 0.0;
    final trafficDepleted = totalBytes > 0 && remainingBytes <= 0;
    final lowTraffic =
        !trafficDepleted &&
        percentage > 0 &&
        percentage <= lowTrafficThresholdPct;

    return SubscriptionStatus(
      hasPlan: hasPlan,
      permanent: permanent,
      remainingDays: remainingDays,
      expired: expired,
      expiring: expiring,
      expiringEarly: expiringEarly,
      periodDays: periodDays,
      remainingPct: percentage,
      trafficDepleted: trafficDepleted,
      lowTraffic: lowTraffic,
    );
  }
}

/// 设备绑定状态（deviceBindings 返回）
class DeviceBindStatus {
  /// 已绑定数量
  final int count;

  /// 上限（0 = 不限）
  final int limit;

  /// 剩余可解绑次数
  final int remainingUnbind;

  /// 是否达到/超过绑定上限（无法再绑定新设备）
  final bool reachedLimit;

  /// 已绑定数是否超过上限（后端会拒绝订阅与节点拉取，必须解绑才能恢复）
  bool get overQuota => limit > 0 && count > limit;

  const DeviceBindStatus({
    required this.count,
    required this.limit,
    required this.remainingUnbind,
    required this.reachedLimit,
  });

  static DeviceBindStatus parse(Map<String, dynamic>? data) {
    if (data == null) {
      return const DeviceBindStatus(
        count: 0,
        limit: 0,
        remainingUnbind: 0,
        reachedLimit: false,
      );
    }
    final count = (data['devices'] as List?)?.length ?? 0;
    final limit = (data['device_limit'] as num?)?.toInt() ?? 0;
    final remaining = (data['remaining_unbind'] as num?)?.toInt() ?? 0;
    return DeviceBindStatus(
      count: count,
      limit: limit,
      remainingUnbind: remaining,
      // 达到或超过上限 且 无剩余解绑次数 → 无法再绑定/换绑
      reachedLimit: limit > 0 && count >= limit && remaining <= 0,
    );
  }
}
