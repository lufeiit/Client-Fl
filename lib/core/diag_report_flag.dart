/// 桌面端的整包上报开关（2026-10-26）。
///
/// iOS 那侧诊断有三层（编译期 `IOS_DIAG` / oss-config 的 `diag-logs` / 面板账号级），
/// 因为 iOS 的「逐包落盘」是要花钱的——扩展内存上限 50 MB。桌面没有那层约束：日志
/// 一直在内存环里、导出时才写文件，所以**这一层只管上报**，不决定采不采。
///
/// 开关值来自面板用户列 `lfexp_diag_report`，随 `/user/getSubscribe` 以布尔
/// `diag_report` 下发；语义是「常开到我手动关」（没有到期、没有采样天数）。
/// 本地存一份副本（prefs key 与 iOS 同名）纯粹为了对齐与排障，上报本身必须有登录态，
/// 没登录时副本也派不上用场。
/// 2026-10-29 回流（iOS 线 → 桌面线）补三件机制，仍然只有这一个上报入口，不另起炉灶：
///  * **租约**：同一台设备同一时间只有一个上报在途（[_withLease]）。桌面的上报触发点有
///    三个（订阅刷新 / 导出顺手报 / 5 分钟心跳），会并发，必须显式占坑；
///  * **频控**：自动上报先过 `DiagPace.nextDelay()`（common/diag_pace.dart，面板随
///    getSubscribe 下发 `diag_report_gap`），刚被收下一份就不打、吃了 429 等空档，
///    不再像以前那样每次刷新订阅都白撞一次 429；
///  * **补传**：自动上报失败就把正文攒进 `DiagPending`（common/diag_pending.dart），
///    订阅刷新那一趟与 5 分钟心跳先 `retryOnce()` 把攒着的补出去。
library;

import 'dart:async';

import 'package:fl_clash/common/diag_pace.dart';
import 'package:fl_clash/common/diag_pending.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/site_api.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 谁来攒「整包」正文：日志环在哪层，哪层就把取正文的口子注册进来。
/// 参数是本次上报的触发来源（`export` / `subscribe` / `run`），正文头部要写同一个值。
typedef DiagBundleBuilder = Future<String> Function(String source);

/// 真正发请求的那口子（生产 = [SiteApi.uploadDiagReport]）。测试缝：单测里换成假上传，
/// 免得断言上报逻辑时真往面板发 POST（与 DiagPending.dirProvider 同一套测试缝做法）。
typedef DiagUploader =
    Future<bool> Function({required String text, required String source});

class DiagReport {
  DiagReport._();

  /// 与 iOS 用同一个 prefs key，两边状态可对照。
  static const String kUserFlagKey = 'lfexp_diag_report';

  /// 同一份内容面板会按 sha 去重，这里再加一道本地节流，省得每次刷新订阅都去读日志环。
  static const Duration kMinInterval = Duration(minutes: 5);

  /// 心跳间隔：采集开着（账号级开关开着）时每 5 分钟自动提交一份（iOS `_diagHeartbeatEvery`
  /// 同值）。挂在 pages/auth_gate.dart:52 那个 1 分钟登录态检查定时器上，到这里收成 5 分钟一跳。
  static const Duration kHeartbeatEvery = Duration(minutes: 5);

  static bool _user = false;
  static DiagBundleBuilder? _builder;
  static DateTime? _lastReportAt;
  static bool _leaseHeld = false;
  static DateTime? _lastHeartbeatAt;

  /// 测试缝：换掉真正发请求的上传口（生产不动）。
  @visibleForTesting
  static DiagUploader? uploaderForTest;

  /// 面板账号级开关当前值。
  static bool get userEnabled => _user;

  /// 采集租约：面板说「开」时写到 now + 7 天，每次面板再说「还开」就续期，
  /// 到期自动关。解决「面板关掉了，但用户再也不联网，指令传不过去」——
  /// 最多 7 天自己熄火，不会永远采下去。
  static const Duration kCollectLease = Duration(days: 7);

  /// 新装引导窗口：首启 30 分钟内、**且面板从没就这个开关回答过**。
  ///
  /// 覆盖「装完就连不上面板」——那种情况下 getSubscribe 也失败，开关永远
  /// 下发不到设备，正是最需要日志却一条都采不到的场景。
  /// 面板一旦给过答复（开或关都算），窗口立即失效，不再靠猜。
  static const Duration kBootstrapWindow = Duration(minutes: 30);

  static const String kUntilKey = 'lfexp_diag_until_ms';
  static const String kFirstSeenKey = 'lfexp_diag_first_seen_ms';
  static const String kPanelAnsweredKey = 'lfexp_diag_panel_answered';

  static DateTime? _until;
  static int? _firstSeenMs;
  static bool _panelAnswered = false;

  /// 引导窗口是否还在生效。
  static bool get bootstrapActive {
    final first = _firstSeenMs;
    if (first == null || _panelAnswered) return false;
    return DateTime.now().millisecondsSinceEpoch - first <
        kBootstrapWindow.inMilliseconds;
  }

  /// 采集/上报是否应当开着：面板开关（且在租约内）或引导窗口。
  static bool get active {
    if (_user) {
      final until = _until;
      // 说「开着」却没有租约 ⇒ 按没开处理，绝不因状态残缺无限写下去。
      return until != null && DateTime.now().isBefore(until);
    }
    return bootstrapActive;
  }

  /// 当前是谁让它开着的（写进日志，便于与面板状态对照）。
  static String get collectReason {
    if (active && _user) return 'user';
    if (bootstrapActive) return 'bootstrap';
    return 'none';
  }

  /// 攒正文的口子注册好了、采集也开着，才可能上报（缺一个都是空转）。
  static bool get uploadable => active && _builder != null;

  /// 面板字段类型随时会变（bool / 数字 / 字符串），一律宽松收口：
  /// true / 1 / "1" / "true" 为开，其余（含缺省 null）为关——与 iOS 同一套判定。
  static bool _truthy(Object? value) =>
      value == true || value == 1 || value == '1' || value == 'true';

  /// 应用面板随 getSubscribe 下发的 `diag_report`。
  ///
  /// 字段缺失即按关：这台面板还没这个功能，本地副本也清掉，别留着「开」空转。
  static void applyUser(Object? value) {
    _user = _truthy(value);
    // 面板就这个开关给过答复（开或关都算）⇒ 引导窗口失效，不再靠猜。
    _panelAnswered = true;
    // 说「开」就续租约；说「关」就清掉，立刻停止采集与上报。
    _until = _user ? DateTime.now().add(kCollectLease) : null;
    final was = CommonPrint.isFileLogEnabled;
    // 同一个开关顺带决定「本地日志落盘」：后台给某人打开 → 他那台设备开始逐条
    // 写 app.log（可直接 tail），关掉的瞬间起不再写。
    CommonPrint.applyRemoteDebugLog(active);
    if (was != active) {
      commonPrint.log('diag 采集开关：$was -> $active（reason=$collectReason）');
    }
  }

  /// 存本地副本（关掉时删 key，不留 false）。
  static Future<void> saveUserFlag(bool on) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (on) {
        await prefs.setBool(kUserFlagKey, true);
      } else {
        await prefs.remove(kUserFlagKey);
      }
      final until = _until;
      if (until == null) {
        await prefs.remove(kUntilKey);
      } else {
        await prefs.setInt(kUntilKey, until.millisecondsSinceEpoch);
      }
      final first = _firstSeenMs;
      if (first != null) await prefs.setInt(kFirstSeenKey, first);
      if (_panelAnswered) await prefs.setBool(kPanelAnsweredKey, true);
    } catch (_) {
      // 存不下就算了：下一次 getSubscribe 还会再下发。
    }
  }

  /// 读回本地副本（登录态之后才有意义；拿不到就保持当前值，不猜成开）。
  static Future<bool> restoreUserFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _user = prefs.getBool(kUserFlagKey) == true;
      _panelAnswered = prefs.getBool(kPanelAnsweredKey) == true;
      final untilMs = prefs.getInt(kUntilKey);
      _until = untilMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(untilMs);
      // 首启标记：没有就是这台设备第一次跑（卸载重装会重置 —— 正是想要的）
      var first = prefs.getInt(kFirstSeenKey);
      if (first == null) {
        first = DateTime.now().millisecondsSinceEpoch;
        await prefs.setInt(kFirstSeenKey, first);
      }
      _firstSeenMs = first;
    } catch (_) {}
    // 启动时先把落盘开关按上次的面板值（含租约）恢复：否则要等这次
    // getSubscribe 回来才写文件，启动早期（helper 安装、内核拉起）的日志会漏掉。
    CommonPrint.applyRemoteDebugLog(active);
    return _user;
  }

  /// 注册「取整包正文」的口子（由攒日志的那层调用）。
  static void register(DiagBundleBuilder builder) {
    _builder = builder;
  }

  /// 上报租约：同一台设备同一时间只有一个上报在途。iOS 靠「同一时刻只留一个定时器」
  /// 达成同一效果（ios 侧 `_scheduleDiagReport`），桌面的上报入口有仨，必须显式占坑。
  static bool get leaseHeld => _leaseHeld;

  static Future<bool> _withLease(Future<bool> Function() job) async {
    if (_leaseHeld) return false;
    _leaseHeld = true;
    try {
      return await job();
    } finally {
      _leaseHeld = false;
    }
  }

  static Future<bool> _upload({required String text, required String source}) {
    final uploader = uploaderForTest;
    if (uploader != null) return uploader(text: text, source: source);
    return SiteApi.uploadDiagReport(text: text, source: source);
  }

  /// 报一份整包。[force] 为用户主动导出那一类（不受节流、不受频控）；自动触发受
  /// [kMinInterval] 节流 + DiagPace 频控 + 租约三道闸。
  ///
  /// 一律静默：不弹窗、不影响导出与连接；成功/失败都由 SiteApi 与请求拦截器落日志。
  /// 失败就攒进 DiagPending 等补传（连不上面板的时候往往正是需要这份日志的时候）。
  static Future<bool> report({
    required String source,
    bool force = false,
  }) async {
    final builder = _builder;
    // 采集开着（面板开关在租约内，或处于新装引导窗口）才上报
    if (!active || builder == null) {
      commonPrint.log(
        '[DIAG] 跳过上报：active=$active builder=${builder != null} '
        'user=$_user until=$_until',
      );
      return false;
    }
    final now = DateTime.now();
    if (!force &&
        _lastReportAt != null &&
        now.difference(_lastReportAt!) < kMinInterval) {
      commonPrint.log('[DIAG] 跳过上报：节流中（上次 ${_lastReportAt!}）');
      return false;
    }
    // 面板频控：没到空档就不打（业主：App 和网站的频控要同步，不能老吃 429）。
    // 下一分钟那一拍心跳还会再来，不用自己排定时器。
    final paceDelay = force ? null : DiagPace.nextDelay();
    if (paceDelay != null) {
      commonPrint.log('[DIAG] 跳过上报：面板频控还需 ${paceDelay.inSeconds}s');
      return false;
    }
    return _withLease(() async {
      _lastReportAt = now;
      String? text;
      try {
        text = await builder(source);
        if (await _upload(text: text, source: source)) return true;
      } catch (e) {
        commonPrint.log('diag-report 组装/上报异常：$e');
      }
      // 攒下最新一份：心跳那一拍会先补它（retryPending）。
      if (text != null) await DiagPending.save(text, source: source);
      return false;
    });
  }

  /// 补传攒着的那份（占租约）。订阅刷新那一趟与心跳都走这里，别在别处直接调
  /// DiagPending.retryOnce —— 那条路不占租约，会跟在途上报并发。
  static Future<bool> retryPending() => _withLease(DiagPending.retryOnce);

  /// 已经攒好的整包直接上报（导出诊断包那一类）：同样占租约；传不出去就攒着补传。
  static Future<bool> uploadText({
    required String text,
    required String source,
  }) {
    return _withLease(() async {
      try {
        if (await _upload(text: text, source: source)) return true;
      } catch (_) {}
      await DiagPending.save(text, source: source);
      return false;
    });
  }

  /// 5 分钟心跳：由 pages/auth_gate.dart 的 1 分钟定时器每分钟叫一次；没到 5 分钟原样返回。
  ///
  /// 为什么要有（业主 2026-10-28 在 iOS 侧提的同一句「是不是只有启动或下载订阅才推日志」）：
  /// 之前上报只有订阅刷新那一次（外加导出顺手报），传成功之后设备上继续写的日志再也交不上来。
  static void heartbeatTick() {
    if (!uploadable) return;
    final DateTime? at = _lastHeartbeatAt;
    if (at != null && DateTime.now().difference(at) < kHeartbeatEvery) {
      return;
    }
    // 先记时刻再干活：面板不可达时不会变成每分钟重试一趟。
    _lastHeartbeatAt = DateTime.now();
    unawaited(_heartbeat());
  }

  /// 心跳这一趟：先把排队着的那份补出去，再按频控传新的；传不出去就攒着
  /// （[report] 里已经攒，这里只管补）。
  static Future<void> _heartbeat() async {
    await retryPending();
    await report(source: 'run');
  }

  /// 回到「没开、没注册、没租约、没心跳」的初始态（测试用，与 iOS DiagPolicy.debugReset
  /// 同一套做法）。
  @visibleForTesting
  static void resetForTest() {
    _user = false;
    _builder = null;
    _lastReportAt = null;
    _leaseHeld = false;
    _lastHeartbeatAt = null;
    uploaderForTest = null;
  }
}
