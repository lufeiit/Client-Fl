import 'dart:async';

import 'package:fl_clash/common/api_hosts.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/custom/http/panel_http.dart';
import 'package:fl_clash/common/sensitive_domain.dart';
import 'package:fl_clash/enum/enum.dart';

/// 探一个 API 地址：通的返回往返毫秒，不通/超时返回 null。
typedef ApiBaseProbe = Future<int?> Function(String probeUrl);

/// API 地址测活的调度层：并发探一遍这批地址，把结果写回 [ApiHosts]，返回排好序的列表。
///
/// - **一轮只探一次**：60s 内再调用直接用上一轮的测量（[ApiHosts.hasFreshProbe]），
///   所以「打开开关 → 登录 → 拉订阅 → 拉用户信息」这条链上最多探一轮；
/// - 探活不带 Authorization、不带订阅 token（判据见 [ApiHosts.isPanelAppResponse]）；
/// - 整轮探活另有一个总超时（比单个地址的超时略长）：到点就**放弃这一轮、原样返回列表**，
///   绝不比「没有测活」更慢 —— DNS 卡死、六台一起挂都只多花四秒半；
/// - 探不通的地址垫到最后，不删（理由见 [ApiHosts.orderByLatency]）。
class ApiHostProbe {
  /// 这批地址按实测延迟排好序的候选列表。空列表原样返回。
  ///
  /// [probe] 可以注入（离线测试喂假延迟）；默认走 app 自己的 dio 直连探活 ——
  /// 用的是同一个 connectionFactory，测的就是「从这个客户端出发能不能到它」。
  static Future<List<String>> order(
    List<String> bases, {
    ApiBaseProbe? probe,
    int timeoutMs = ApiHosts.probeTimeoutMs,
  }) async {
    if (bases.isEmpty) return bases;
    if (ApiHosts.hasFreshProbe(bases))
      return ApiHosts.orderWithLastProbe(bases);

    final fn =
        probe ??
        ((String url) => request.probeApiBase(url, timeoutMs: timeoutMs));
    final Map<String, int?> measured;
    try {
      // 2026-11-19：不等全部探完。最快入口回来后再给一个很短的宽限期，够第二三
      // 名补齐排序就行；死地址不再把整轮拖到超时（实测一个死地址让刷新白等 1.7s）。
      final results = List<int?>.filled(bases.length, null);
      final done = Completer<void>();
      var remaining = bases.length;
      var sawSuccess = false;
      Timer? grace;
      for (var i = 0; i < bases.length; i++) {
        final url = ApiHosts.buildProbeUrl(bases[i]);
        unawaited(() async {
          int? ms;
          try {
            ms = url == null ? null : await fn(url);
          } catch (_) {
            ms = null;
          }
          results[i] = ms;
          remaining--;
          if (ms != null && !sawSuccess) {
            sawSuccess = true;
            grace = Timer(const Duration(milliseconds: 400), () {
              if (!done.isCompleted) done.complete();
            });
          }
          if (remaining == 0 && !done.isCompleted) done.complete();
        }());
      }
      // 整轮总超时兜底：DNS 卡死、全部黑洞时按「没测过」处理（不比今天更慢）。
      await done.future.timeout(
        Duration(milliseconds: timeoutMs + 1500),
        onTimeout: () {},
      );
      grace?.cancel();
      measured = <String, int?>{};
      for (var i = 0; i < bases.length; i++) {
        measured[bases[i]] = results[i];
      }
    } catch (_) {
      // 整轮没在总超时内回来：当这一轮没测过，按原顺序去打（不比今天更慢）。
      return bases;
    }
    ApiHosts.recordProbe(bases, measured);
    final ordered = ApiHosts.orderByLatency(bases, measured);
    final dead = measured.values.where((ms) => ms == null).length;
    if (dead > 0 || !_sameOrder(bases, ordered)) {
      final best = ordered.first;
      // 这条日志发生在第一次请求之前，而 addApiBase 要等请求发出才调用，
      // 所以此前 `[APIHOST] … 先打 http://<面板IP>:<端口>/…` 一直是明文。
      // 这批地址本来就是要打的面板地址，直接进池，再按池里的规则掩一次。
      for (final base in bases) {
        SensitiveDomains.addApiBase(base);
      }
      commonPrint.log(
        '[APIHOST] 测活 ${bases.length} 个 API 地址：不通 $dead 个（垫到最后、不删），'
        '先打 ${SensitiveDomains.maskEndpoint(best)}（${measured[best]}ms）',
        logLevel: LogLevel.debug,
      );
    }
    return ordered;
  }

  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
