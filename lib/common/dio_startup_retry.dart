/// 启动窗口内对 `connectionError` 的退避重试（2026-10-27，自 iOS 线逐字搬入）。
///
/// **真机形状**（iOS 线 2026-10-27 02:24:44 诊断包 app.log 取证；桌面同构，判据两边一致）：
/// 内核刚起来、`isStart` 已经是 true，
/// `AppHttpOverrides.handleFindProxy`（`lib/common/http.dart:18`）于是把 App 自己的请求
/// （面板登录 / 取订阅链接 / getSubscribe）一律指到内核的 mixed 端口
/// `PROXY localhost:<mixedPort>`，可那会儿监听器还没开始 accept —— 结果每个请求都在 **~3 毫秒**内
/// 抛 `connectionError`（日志里就是连排十几条 `find http://… proxy: true` 后面紧跟
/// `panel panel http://… err=connectionError`），整条订阅拉取当场失败并报
/// 「订阅拉取失败：获取订阅链接失败：无法连接站点服务器，请检查面板配置」。用户侧看到的就是
/// 订阅页/节点页那几张卡是空的或旧的，**而且不会自动重试**：下一轮定时器进来还会撞在同一件事上。
///
/// **处置**：只在"我们的流量确实被指到内核代理"（`isStart` 且没 suspend）时、**且只针对连接层
/// 失败**（`connectionError` ⇒ 请求根本没发出去，重发不会重复提交任何东西）做有限退避重试：
/// 最多 3 次、间隔 0.5 / 1.5 / 3 秒（总共最多搭进去 5 秒，外面那层 90 秒硬超时不受影响）。
/// VPN 没开时 findProxy 走 DIRECT，那时的 `connectionError` 是真网络问题，不在这里兜，
/// 免得把本来该立刻报错的情况拖成 5 秒。
library;

import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/http.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:dio/dio.dart';

const _attemptKey = 'lfStartupRetryAttempt';

/// 重试间隔表：第 1 次 500ms、第 2 次 1.5s、第 3 次 3s。
const List<Duration> startupRetryDelays = [
  Duration(milliseconds: 500),
  Duration(milliseconds: 1500),
  Duration(seconds: 3),
];

/// 这次该不该重试、该等多久；返回 null 表示不再重试。
///
/// `attempt` 是"第几次重试"，从 1 起。
Duration? startupRetryDelay({
  required int attempt,
  required DioExceptionType type,
  required bool viaCoreProxy,
}) {
  if (!viaCoreProxy) return null;
  if (type != DioExceptionType.connectionError) return null;
  if (attempt < 1 || attempt > startupRetryDelays.length) return null;
  return startupRetryDelays[attempt - 1];
}

/// 当前 App 自己的流量是不是被指到内核代理（跟 `handleFindProxy` 同一个判据）。
bool viaCoreProxy() {
  final container = globalState.container;
  return container.read(isStartProvider) && !container.read(suspendProvider);
}

/// 内核代理健康上报拦截器（熔断器数据源，2026-10-31 二轮审读）。
/// 只统计「确实尝试走内核代理」的请求：连接层失败（被拒/超时）报失败，
/// 成功响应报成功。直连请求（熔断打开/VPN 关闭）不上报，避免自愈流量
/// 重置熔断或把直连网络问题算到内核代理头上。
InterceptorsWrapper proxyHealthInterceptor() {
  const viaProxyKey = '_lfViaCoreProxy';
  return InterceptorsWrapper(
    onRequest: (options, handler) {
      options.extra[viaProxyKey] =
          viaCoreProxy() && !AppHttpOverrides.proxyBreakerOpen;
      handler.next(options);
    },
    onResponse: (response, handler) {
      if (response.requestOptions.extra[viaProxyKey] == true) {
        AppHttpOverrides.reportProxySuccess();
      }
      handler.next(response);
    },
    onError: (e, handler) {
      if (e.requestOptions.extra[viaProxyKey] == true &&
          (e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout)) {
        AppHttpOverrides.reportProxyFailure();
      }
      handler.next(e);
    },
  );
}

/// 挂到共享 Dio 上：连接层失败时按 [startupRetryDelay] 退避重发。
///
/// 加在这个位置是有意的：Dio 的 `onError` 是**后加的拦截器先跑**，所以这里重发成功的话，
/// 外面那条"面板错误必须落日志"的拦截器就不会再把同一次失败重复写一遍；第一次失败由这里
/// 自己记一行，日志里看得出重试了几次。
void attachStartupRetry(Dio dio) {
  dio.interceptors.add(proxyHealthInterceptor());
  dio.interceptors.add(
    InterceptorsWrapper(
      onError: (e, handler) async {
        final options = e.requestOptions;
        final done = (options.extra[_attemptKey] as int?) ?? 0;
        final delay = startupRetryDelay(
          attempt: done + 1,
          type: e.type,
          viaCoreProxy: viaCoreProxy(),
        );
        if (delay == null) {
          handler.next(e);
          return;
        }
        options.extra[_attemptKey] = done + 1;
        commonPrint.log(
          'startup retry：${options.path} 连接失败（第 ${done + 1} 次重试，'
          '等 ${delay.inMilliseconds}ms，走内核代理 ${options.uri.host}）',
          logLevel: LogLevel.warning,
        );
        await Future.delayed(delay);
        try {
          handler.resolve(await dio.fetch<dynamic>(options));
        } on DioException catch (e2) {
          handler.next(e2);
        } on Exception catch (_) {
          handler.next(e);
        }
      },
    ),
  );
}
