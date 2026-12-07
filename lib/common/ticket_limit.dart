/// 工单内容最小长度（后台可配置，用户中心 /user/info 刷新时更新）
/// 默认 30；后台未配置/未下发时保持默认
class TicketLimit {
  TicketLimit._();

  static int value = 30;

  /// 面板 `v2board.ticket_min_length`（管理端可设，范围 1–1000，默认 30）
  /// 随 `/user/info` 下发（`UserController::info` 注入 `ticket_min_length`）。
  /// 缺失/非法/越界时保持原值；两端（桌面 / iOS）实现必须一致。
  static void syncFromUserInfo(Map<String, dynamic>? info) {
    final raw = info?['ticket_min_length'];
    final parsed = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (parsed == null || parsed < 1 || parsed > 1000) {
      return;
    }
    value = parsed;
  }
}
