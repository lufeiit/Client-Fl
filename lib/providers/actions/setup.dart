part of '../action.dart';

enum _SetupTaskResult { completed, handoffToCoreRestart, failed }

typedef _SetupInputs = (
  SetupState,
  PatchClashConfig,
  NetworkProps,
  SetupParams,
);

typedef BuiltProfile = ({
  String yaml,
  String md5,
  ConfigCounts counts,
  SetupBase? base,
});

class _RunRequest {
  final bool running;
  final bool initialize;

  /// Adopts a run the Android service has, config and groups alike.
  final bool resume;
  final DateTime? previousStartTime;

  const _RunRequest({
    required this.running,
    required this.initialize,
    required this.resume,
    required this.previousStartTime,
  });
}

const _closestBeats = Duration(milliseconds: 500);

int _nextRunTime(int? shown, Duration elapsed) {
  final rounded = (elapsed.inMilliseconds / 1000).round() * 1000;
  if (shown == null) {
    return rounded;
  }
  final next = shown + 1000;
  return (next - elapsed.inMilliseconds).abs() > 1000 ? rounded : next;
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Timer? _runtimeTimer;
  final _setupScheduler = SerialTaskScheduler();
  final _listenerScheduler = SerialTaskScheduler();
  _RunRequest? _latestRunRequest;
  Future<void>? _initialRun;
  DateTime? _startTime;
  DateTime? _runTimeMovedAt;
  var _resumeOnRestart = false;
  ({String digest, Set<String> names})? _outboundNames;
  _SetupInputs? _appliedInputs;

  /// 内核里当前生效的是哪一套 proxy-groups / rules：`split` 套还是订阅顶层
  /// （简单、全局共用）。切档时据此决定要不要重建配置。
  bool? _appliedSplit;
  var _lastPushDuration = Duration.zero;
  var _pendingForceApply = false;

  @override
  void build() {
    ref.onDispose(_stopRuntimeTicker);
    ref.listen(appVisibleProvider, (_, _) => _syncRuntimeTicker());
    ref.listen(
      appSettingProvider.select((state) => state.showTrayTitle),
      (_, _) => _syncRuntimeTicker(),
    );
  }

  bool get _isTrafficShown =>
      ref.read(appVisibleProvider) ||
      (system.isMacOS &&
          !ref.read(safeModeProvider) &&
          ref.read(appSettingProvider).showTrayTitle);

  SetupParams get _setupParams => SetupParams(
    selectedMap: ref.read(selectedMapProvider),
    options: ref.read(coreOptionsProvider),
  );

  // The selection reaches the Core through changeProxy, not through an apply.
  SetupParams get _appliedParams =>
      _setupParams.copyWith(selectedMap: const {});

  Future<bool> fullSetup() async {
    if (!ref.read(initProvider)) return true;
    ref.read(proxiesActionProvider.notifier).cancelDelayTests();
    ref.read(delayDataSourceProvider.notifier).value = {};
    final setupResult = applyProfile(force: true);
    ref.read(logsProvider.notifier).value = FixedList(maxLogsLength);
    ref.read(requestsProvider.notifier).value = ConnectionLog(
      maxRequestsLength,
    );
    ref.read(dnsQueriesProvider.notifier).value = FixedList(
      maxDnsQueriesLength,
    );
    ref.read(dnsQueryCountProvider.notifier).value = 0;
    ref.read(requestCountProvider.notifier).value = 0;
    try {
      return await setupResult;
    } catch (e, s) {
      commonPrint.log('fullSetup ===> ${compactError(e)}, $s');
      return false;
    }
  }

  void _setLocalRunning(bool running) {
    _stopRuntimeTicker();
    if (!running) {
      _startTime = null;
      debouncer.cancel(FunctionTag.applyProfile);
      _pendingForceApply = false;
      _updateRunTime();
      return;
    }

    _startTime ??= DateTime.now();
    _updateRunTime();
    _syncRuntimeTicker();
  }

  void _syncRuntimeTicker() {
    if (_startTime == null || !_isTrafficShown) {
      _stopRuntimeTicker();
      return;
    }
    if (_runtimeTimer != null) {
      return;
    }
    _refreshRunningState();
    _runtimeTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshRunningState(),
    );
  }

  void _stopRuntimeTicker() {
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
  }

  // The runtime waits for its tick's traffic, so both redraw in one frame.
  void _refreshRunningState() {
    unawaited(
      ref
          .read(commonActionProvider.notifier)
          .updateTraffic()
          .whenComplete(_updateRunTime),
    );
  }

  void _updateRunTime() {
    final startTime = _startTime;
    final runTime = ref.read(runTimeProvider.notifier);
    if (startTime == null) {
      _runTimeMovedAt = null;
      runTime.value = null;
      return;
    }
    final now = DateTime.now();
    final movedAt = _runTimeMovedAt;
    // Starting sets it just before the first tick's read returns.
    if (movedAt != null && now.difference(movedAt) < _closestBeats) {
      return;
    }
    _runTimeMovedAt = now;
    runTime.value = _nextRunTime(runTime.value, now.difference(startTime));
  }

  @protected
  Future<DateTime?> serviceStartTime() async => service?.getRunTime();

  Future<void> initStatus() async {
    if (_initialRun == null) {
      await _restoreStatus();
    }
    Future<void>? joined;
    while (!identical(joined, _initialRun)) {
      joined = _initialRun;
      await joined;
    }
  }

  Future<void> _restoreStatus() async {
    final startTime = await serviceStartTime();
    final running = startTime?.isBeforeNow ?? false;
    final digest = running ? await preferences.getAppliedConfigMd5() : null;
    if (_initialRun != null) {
      return;
    }
    _startTime = startTime;
    if (running) {
      globalState.lastConfigMd5 = digest;
      await _run(true, initialize: true, resume: true);
    } else if (ref.read(appSettingProvider).autoRun) {
      await setRunning(true, initialize: true);
    } else {
      await globalState.safeRun(() => applyProfile(force: true));
    }
  }

  bool get wantsRunning => ref.read(isStartProvider) || _resumeOnRestart;

  /// The lost session gets no stop; work begun for the old run stops counting.
  void onCoreLost() {
    if (_startTime == null) {
      return;
    }
    _resumeOnRestart = true;
    _latestRunRequest = null;
    _setLocalRunning(false);
    ref.read(runningVpnOptionsProvider.notifier).value = null;
  }

  void resumeOnRestart() {
    _resumeOnRestart = true;
  }

  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (running && !initialize && !ref.read(initProvider)) {
      return Future.value(true);
    }
    return _run(running, initialize: running && initialize);
  }

  Future<bool> _run(
    bool running, {
    required bool initialize,
    bool resume = false,
  }) {
    final request = _RunRequest(
      running: running,
      initialize: initialize,
      resume: resume,
      previousStartTime: _startTime,
    );
    _latestRunRequest = request;
    _resumeOnRestart = false;
    _setLocalRunning(running);
    final task = running ? _start(request) : _stop(request);
    if (initialize || _initialRun != null && !ref.read(initProvider)) {
      // The caller reports the outcome. Bootstrap waits for the transition to settle.
      _initialRun = task.then<void>((_) {}, onError: (Object _) {});
    }
    return task;
  }

  Future<bool> _start(_RunRequest request) async {
    if (request.initialize) {
      var applied = false;
      try {
        applied = await applyProfile(
          force: !request.resume,
          preloadInvoke: () async {
            await _startCoreRunning(request);
            // LFEXP: 核心起来后立刻下发设备身份，保证本次配置装载就带上
            // device-id/device-name（applyProfile 顶部那次在冷启动时核心还没起）。
            await _pushDeviceIdentity();
          },
        );
      } catch (error) {
        if (_isCurrent(request)) {
          dialogs.showBanner(
            userFacingErrorMessage(error, currentAppLocalizations),
            level: BannerLevel.error,
          );
        }
      }
      if (!applied && _isCurrent(request)) {
        await globalState.safeRun(() => setRunning(false));
      }
      return applied;
    }

    try {
      await _startCoreRunning(request);
    } catch (_) {
      _rollbackRunning(request);
      rethrow;
    }
    final applied = await inputsApplied();
    if (_isCurrent(request) && !applied) {
      applyProfileDebounce(force: true, silence: true);
    }
    return true;
  }

  Future<void> _startCoreRunning(_RunRequest request) async {
    try {
      await _setCoreRunning(request);
    } catch (error) {
      if (_isCurrent(request) || !_isUnanswered(error)) {
        rethrow;
      }
    }
  }

  Future<bool> _stop(_RunRequest request) async {
    (Object, StackTrace)? unanswered;
    try {
      await _setCoreRunning(request);
    } catch (error, stackTrace) {
      if (!_isUnanswered(error)) {
        _rollbackRunning(request);
        rethrow;
      }
      unanswered = (error, stackTrace);
    }
    if (!_isCurrent(request)) {
      return true;
    }
    resetCoreTraffic();
    ref.read(trafficsProvider.notifier).clear();
    ref.read(totalTrafficProvider.notifier).value = const Traffic();
    // A silent Core is gone or hung; running again would proxy traffic to it.
    if (unanswered case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return true;
  }

  Future<void> _setCoreRunning(_RunRequest request) {
    return _listenerScheduler.run(() async {
      if (!_isCurrent(request) ||
          request.running && ref.read(suspendProvider) ||
          ref.read(safeModeProvider)) {
        return;
      }
      await _setListening(request.running);
    });
  }

  Future<void> _setListening(bool running) async {
    final vpnOptions = await ref.read(vpnOptionsProvider.future);
    try {
      await setCoreRunning(running);
    } catch (error) {
      if (_isUnanswered(error)) {
        ref.read(runningVpnOptionsProvider.notifier).value = null;
      }
      rethrow;
    }
    ref.read(runningVpnOptionsProvider.notifier).value = running
        ? vpnOptions
        : null;
  }

  bool _isUnanswered(Object error) =>
      isUnansweredCoreError(error) ||
      error is CoreMethodException && error.code == 'service_refused';

  /// An excluded SSID parks the listener without ending the run.
  void syncSuspend() {
    debouncer.call(FunctionTag.suspend, () {
      return _listenerScheduler.run(() async {
        if (!ref.read(isStartProvider) || ref.read(safeModeProvider)) {
          return;
        }
        try {
          await _setListening(!ref.read(suspendProvider));
        } catch (error) {
          if (!_isUnanswered(error)) {
            rethrow;
          }
        }
      });
    });
  }

  Future<void> restartVpn() async {
    if (!ref.read(isStartProvider)) {
      return;
    }
    await setRunning(false);
    await setRunning(true);
  }

  void _rollbackRunning(_RunRequest request) {
    if (!_isCurrent(request)) {
      return;
    }
    _startTime = request.previousStartTime;
    _setLocalRunning(!request.running);
  }

  bool _isCurrent(_RunRequest request) => identical(_latestRunRequest, request);

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, updateConfig);
  }

  @protected
  Future<void> setCoreRunning(bool running) {
    return running ? _core.startListener() : _core.stopListener();
  }

  @protected
  void resetCoreTraffic() {
    _core.resetTraffic();
  }

  @visibleForTesting
  Future<void> updateConfig() async {
    await globalState.safeRun(() async {
      final patchConfig = ref.read(patchClashConfigProvider);
      final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
      if (!shouldContinueSetup) {
        await _restartCoreAfterAuthorization();
        return;
      }
      await _core.updateConfig(
        _effectivePatchConfig(patchConfig).toUpdateParams(
          // 入站「认证」入口已删除：不再把 mixed 端口认证下发给内核。
          authentication: const [],
          options: ref.read(coreOptionsProvider),
        ),
      );
    });
  }

  @protected
  Duration get minApplyDebounce => const Duration(seconds: 2);

  /// A push held up by a rule-set download or a Core timeout says little
  /// about the load, yet would hold back every apply after it.
  @protected
  Duration get maxApplyDebounce => const Duration(seconds: 10);

  void applyProfileDebounce({bool silence = false, bool force = false}) {
    _pendingForceApply |= force;
    debouncer.call(
      FunctionTag.applyProfile,
      (silence) {
        final force = _pendingForceApply;
        _pendingForceApply = false;
        applyProfile(silence: silence, force: force);
      },
      args: [silence],
      duration: Duration(
        microseconds: _lastPushDuration.inMicroseconds.clamp(
          minApplyDebounce.inMicroseconds,
          maxApplyDebounce.inMicroseconds,
        ),
      ),
    );
  }

  void changeMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
    if (mode == Mode.global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
      unawaited(_ensureGlobalProxy());
    }
  }

  /// 出站三档：简单（simple 套）/ 分流（split 套）/ 全局（内核 GLOBAL）。
  ///
  /// 只有真正换套才重建配置。全局档由内核 mode=global 绕过 rules，套用哪套
  /// 都一样，所以进全局只下发 mode：以前为它也重载整份配置，切完节点列表
  /// 要等内核重新解析几秒。出全局时按 [_appliedSplit] 判断要不要换回目标套。
  ///
  /// 简单与分流切换要换整套 proxy-groups 与 rules，必须重载配置并等内核
  /// 应用完成，否则紧接着测节点会全部超时。
  Future<void> changeOutboundMode(OutboundModeType mode) async {
    final previous = ref.read(outboundModeProvider);
    if (previous == mode) {
      return;
    }
    final switchWatch = Stopwatch()..start();
    await ref.read(outboundModeProvider.notifier).change(mode);
    final global = mode == OutboundModeType.global;
    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(mode: global ? Mode.global : Mode.rule),
        );
    if (global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
    }
    final appliedSplit = _appliedSplit ?? (previous == OutboundModeType.split);
    final needApply =
        !global && (mode == OutboundModeType.split) != appliedSplit;
    if (needApply) {
      // 切套只改了 appSetting，不在 setup 输入里，必须 force 才会真的重建。
      await applyProfile(silence: true, force: true);
    } else {
      // 只换内核 mode：下发 patch 配置，内核改路由即可，无需重载。
      await updateConfig();
    }
    if (global) {
      await _ensureGlobalProxy();
    }
    commonPrint.log(
      '[MODE] switch=${switchWatch.elapsedMilliseconds}ms apply=$needApply',
      logLevel: LogLevel.debug,
    );
  }

  /// 全局模式必须有一个具体出站，否则所有流量无出口。
  /// 内核 GLOBAL 组默认可能停在 DIRECT，补选第一个可用节点。
  Future<void> _ensureGlobalProxy() async {
    var globalGroup = ref.read(groupsProvider).getGroup(GroupName.GLOBAL.name);
    if (globalGroup == null) {
      await ref.read(proxiesActionProvider.notifier).updateGroups();
      globalGroup = ref.read(groupsProvider).getGroup(GroupName.GLOBAL.name);
    }
    if (globalGroup == null) {
      return;
    }
    final now = globalGroup.now;
    if (now != null && now.isNotEmpty && now != 'DIRECT') {
      return;
    }
    final candidates = globalGroup.all
        .where(
          (item) => item.name != 'DIRECT' && !item.name.startsWith('REJECT'),
        )
        .toList();
    if (candidates.isEmpty) {
      return;
    }
    await ref
        .read(proxiesActionProvider.notifier)
        .changeProxy(
          groupName: GroupName.GLOBAL.name,
          proxyName: candidates.first.name,
        );
    await ref.read(proxiesActionProvider.notifier).updateGroups();
  }

  /// 节点服务器域名进脱敏池：连接、请求、DNS 列表据此把节点真实地址掩掉。
  Future<void> _refreshSensitiveDomains(int? profileId) async {
    // 面板 / OSS 地址（站点 domain 与镜像）整体进打码池：日志、连接、请求里
    // 出现这些 host 与 API 路径时一律掩掉。
    SensitiveDomains.updateApiBases(currentSite.effectiveApiSites);
    // 2026-11-19：`_runSetup` 调 `_setupConfig` 时不传 profile，这里拿到的
    // profileId 恒为 null —— 打码池因此从没被填充过（域名/字段全明文）。
    // 兜底取当前订阅。
    final targetId = profileId ?? ref.read(currentProfileIdProvider);
    if (targetId == null) {
      commonPrint.log('[MASK] 没有当前订阅，跳过打码池提取', logLevel: LogLevel.debug);
      return;
    }
    try {
      final profile = ref.read(profilesProvider).getProfile(targetId);
      final decoded = await profile?.decryptSubscribeContentDetailed();
      final plain = decoded?.plain;
      commonPrint.log(
        '[MASK] 提取 target=$targetId profile=${profile?.id} '
        'plain=${plain?.length ?? -1} reason=${decoded?.reason ?? '-'}',
        logLevel: LogLevel.debug,
      );
      final rawConfig = plain == null ? null : loadPlainYaml(plain);
      if (rawConfig is! Map<String, dynamic>) {
        commonPrint.log('[MASK] 订阅明文解析失败，打码池保持旧值', logLevel: LogLevel.warning);
        return;
      }
      final sections = SensitiveDomains.extractFromConfig(rawConfig);
      commonPrint.log(
        '[MASK] 打码池：domains=${sections.domains.length} '
        'servers=${sections.servers.length} targets=${sections.targets.length}',
        logLevel: LogLevel.debug,
      );
      SensitiveDomains.update(
        sections.domains,
        servers: sections.servers,
        targets: sections.targets,
      );
    } catch (error) {
      // 读不到就保持旧池，不影响主流程；但必须留一行，否则「打码突然不生效」
      // 根本无从定位（2026-11-19 就踩了这个：池一直是空的，日志一个字没有）。
      commonPrint.log('[MASK] 打码池提取失败：$error', logLevel: LogLevel.warning);
    }
  }

  /// For leaving an editor: a profile whose inputs match the config the Core
  /// already runs is not rebuilt, which on a large profile takes a while.
  void autoApplyProfile() {
    runAfterFrame(() async {
      if (!await inputsApplied()) {
        await applyProfile();
      }
    });
  }

  void applyIfGlobalRulesUsed() {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.type == ProfileType.custom) {
      return;
    }
    applyProfileDebounce(silence: true);
  }

  /// Whether the Core runs what the current profile and settings make now.
  Future<bool> inputsApplied() async {
    final applied = _appliedInputs;
    if (applied == null) {
      return false;
    }
    final profileId = ref.read(currentProfileIdProvider);
    final SetupState setupState;
    try {
      setupState = await ref.read(setupStateProvider(profileId).future);
    } catch (_) {
      return false;
    }
    return applied ==
        (
          setupState,
          _effectivePatchConfig(ref.read(patchClashConfigProvider)),
          ref.read(networkSettingProvider),
          _appliedParams,
        );
  }

  // False means building the profile, the config write, or the Core setup
  // step failed; a profile that fails to build is still pushed to the Core
  // as the empty config so it never keeps serving the previous one.
  // authorizeCore failures still throw.
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    // LFEXP: 配置生效前先下发设备身份，lfexp 节点才有 device-id/device-name。
    await _pushDeviceIdentity();
    final result = await _runSetup(
      force: force,
      silence: silence,
      preloadInvoke: preloadInvoke,
    );
    if (result != _SetupTaskResult.failed) {
      await _discardCoreConfigFile();
    }
    return result != _SetupTaskResult.failed;
  }

  /// 内核 apply 配置时会把完整配置写到 `<home>/config.yaml`（含节点地址与凭据）。
  ///
  /// 2026-11-20：Android 也不再保留。core 的 `loadSetupConfig` 只在
  /// `params.Base == nil` 时读这个文件；每次 apply 前 Dart 都会重写一份，
  /// 读完就没用了。always-on VPN 走 `notifyVpnStartRequested`，同样先恢复
  /// Dart 再 apply，所以删掉不会让 service 起不来。
  Future<void> _discardCoreConfigFile() async {
    try {
      final home = await appPath.homeDirPath;
      final file = File(join(home, 'config.yaml'));
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error) {
      commonPrint.log(
        '[STORAGE] 删除 config.yaml 失败：$error',
        logLevel: LogLevel.warning,
      );
    }
  }

  /// LFEXP: 把本机设备身份下发给内核（仅 lfexp 节点用）。
  Future<void> _pushDeviceIdentity() async {
    try {
      final id = await getLocalDeviceId();
      if (id.isEmpty) {
        return;
      }
      final name = await getLocalDeviceName();
      await ref.read(coreHandlerProvider).setDeviceIdentity(id, name);
    } catch (error) {
      commonPrint.log('[DEVICE] 身份下发失败：$error', logLevel: LogLevel.warning);
    }
  }

  Future<_SetupTaskResult> _runSetup({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    final result = await _setupScheduler.run(() {
      return _setupConfig(
        force: force,
        silence: silence,
        preloadInvoke: preloadInvoke,
        onUpdated: () async {
          await ref.read(proxiesActionProvider.notifier).updateGroups();
          await ref.read(providersProvider.notifier).syncProviders();
        },
      );
    });
    if (result != _SetupTaskResult.handoffToCoreRestart) {
      return result;
    }
    // Release the current serial task before restartCore reapplies the profile.
    final restarted = await _restartCoreAfterAuthorization();
    return restarted ? _SetupTaskResult.completed : _SetupTaskResult.failed;
  }

  Future<bool> _restartCoreAfterAuthorization() async {
    try {
      return await ref.read(coreActionProvider.notifier).restartCore();
    } catch (_) {
      _forgetTunAuthorization();
      rethrow;
    }
  }

  /// A restart asks first, as [_setupConfig] would before handing off to it:
  /// the apply inside the restart must not hand off to the restart it runs in.
  /// Returns whether it was granted now.
  Future<bool> _authorizeTunBeforeRestart() async {
    return !await requestAdmin(ref.read(patchClashConfigProvider).tun.enable);
  }

  void _forgetTunAuthorization() {
    ref.read(authorizedTunEnableProvider.notifier).value =
        TunAuthorizationState.none;
  }

  /// With a base, [BuiltProfile.yaml] is only the overlay the Core applies.
  Future<BuiltProfile> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
  }) async {
    final profileId = setupState.profileId;
    if (profileId == null) {
      final yaml = await encodeYamlTask(
        inboundConfigOf(
          patchConfig,
          authentication: ref
              .read(networkSettingProvider)
              .authentication
              .credentials,
        ),
      );
      return (
        yaml: yaml,
        md5: yaml.toMd5(),
        counts: configCountsOf(const {}),
        base: null,
      );
    }
    final defaultUA = globalState.packageInfo.ua;
    final networkSetting = ref.read(
      networkSettingProvider.select(
        (state) => (
          appendSystemDns: state.appendSystemDns,
          bypassPrivateRoute: state.bypassPrivateRoute,
          authentication: state.authentication,
        ),
      ),
    );
    final appendSystemDns = networkSetting.appendSystemDns;
    final isCustom = setupState.profileType == ProfileType.custom;
    final scriptContent = isCustom ? null : await setupState.script?.content;
    final hasScript = scriptContent?.isNotEmpty == true;
    // 订阅文件是密文，内核不再读它：明文在这里解一次，随 setup 参数传下去。
    final sourceProfile = ref.read(currentProfileProvider);
    final plainContent = !isCustom && sourceProfile?.id == profileId
        ? await sourceProfile?.decryptSubscribeContent()
        : null;
    final profileBase = !isCustom && !hasScript
        ? await _core.getProfileBase(profileId, content: plainContent ?? '')
        : null;
    Map<String, dynamic> rawConfig = isCustom
        ? {
            'proxies': appProxiesPayload(
              setupState.appProxies,
              dialers: setupState.proxyDialers,
              groups: setupState.proxyGroups,
            ),
          }
        : profileBase?.base.config ??
              await _core.readConfig(profileId, content: plainContent ?? '');
    final proxyGroups = isCustom ? setupState.proxyGroups : <ProxyGroup>[];
    final rules = isCustom ? setupState.rules : <Rule>[];
    if (hasScript) {
      rawConfig = await handleEvaluate(scriptContent!, rawConfig);
    }
    final directory = await appPath.profilesPath;
    final hasCustomExit =
        setupState.addedRules.any((rule) => rule.customExit) ||
        setupState.mitmModules.isNotEmpty;
    final injected = await _resolveInjectedProviders(
      setupState,
      proxyGroups: proxyGroups,
      rules: rules,
    );
    final res = await makeRealProfileTask(
      MakeRealProfileState(
        rules: rules,
        proxyGroups: proxyGroups,
        injectedProxyProviders: injected.proxies,
        injectedRuleProviders: injected.rules,
        profilesPath: directory,
        profileId: profileId,
        rawConfig: rawConfig,
        realPatchConfig: patchConfig,
        overrides: setupState.overrides,
        bypassPrivateRoute: networkSetting.bypassPrivateRoute,
        appendSystemDns: appendSystemDns,
        // sing-tun points the system resolver at the TUN by default with
        // auto-route everywhere but macOS, where native does it through a
        // dynamic store entry that configd drops when the Core exits.
        defaultTunDnsMode: system.isMacOS ? 'native' : null,
        addedRules: setupState.addedRules,
        defaultUA: defaultUA,
        outboundMode: ref.read(outboundModeProvider),
        sourceContent: plainContent ?? '',
        authentication: networkSetting.authentication.credentials,
        exitTargets: setupState.exitTargets,
        outboundNames: profileBase != null && hasCustomExit
            ? await _outboundNamesOf(profileId, profileBase.base.digest)
            : null,
        defaultExitTarget: profileBase == null
            ? null
            : lastMatchTarget(profileBase.base.matchRules),
        safeMode: ref.read(safeModeProvider),
        mitmModules: setupState.mitmModules,
      ),
    );
    if (profileBase == null) {
      return (yaml: res.yaml, md5: res.md5, counts: res.counts, base: null);
    }
    final (:base, :path) = profileBase;
    return (
      yaml: res.yaml,
      md5: '${res.md5}${base.digest}'.toMd5(),
      counts: (
        groups: res.counts.groups + base.proxyGroups,
        proxies: res.counts.proxies + base.proxies,
        rules: res.counts.rules + base.rules,
      ),
      base: SetupBase(
        path: path,
        overlay: res.yaml,
        content: plainContent ?? '',
      ),
    );
  }

  Future<Set<String>> _outboundNamesOf(int profileId, String digest) async {
    final cached = _outboundNames;
    if (cached != null && cached.digest == digest) {
      return cached.names;
    }
    final outbounds = await _core.getProfileOutbounds(profileId);
    final names = outboundNamesOf(outbounds);
    _outboundNames = (digest: digest, names: names);
    return names;
  }

  /// Only what the custom profile actually references is injected, so an
  /// app-level provider costs nothing in the profiles that never name it.
  Future<({Map<String, dynamic> proxies, Map<String, dynamic> rules})>
  _resolveInjectedProviders(
    SetupState setupState, {
    required List<ProxyGroup> proxyGroups,
    required List<Rule> rules,
  }) async {
    final usedProxyProviders = <String>{
      for (final proxyGroup in proxyGroups) ...?proxyGroup.use,
    };
    final usedRuleProviders = <String>{
      for (final rule in rules) ...rule.ruleSets,
      if (setupState.profileType == ProfileType.custom)
        ...setupState.overrides.ruleSets,
    };
    if (usedProxyProviders.isEmpty && usedRuleProviders.isEmpty) {
      return (
        proxies: const <String, dynamic>{},
        rules: const <String, dynamic>{},
      );
    }
    final options = setupState.overrides.proxyProviders;
    final proxies = <String, dynamic>{};
    for (final entry in setupState.profileProviders.entries) {
      if (!usedProxyProviders.contains(entry.key)) {
        continue;
      }
      proxies[entry.key] = {
        'type': 'file',
        'path': await appPath.getProfilePath(entry.value.toString()),
        ...?options[entry.key]?.definition,
      };
    }
    final clashProvidersAction = ref.read(
      clashProvidersActionProvider.notifier,
    );
    final ruleProviders = <String, dynamic>{};
    for (final provider in setupState.clashProviders) {
      if (!usedRuleProviders.contains(provider.label)) {
        continue;
      }
      final prepared = await clashProvidersAction.prepare(provider);
      ruleProviders[prepared.label] = prepared.definition(
        await prepared.corePath,
      );
    }
    return (proxies: proxies, rules: ruleProviders);
  }

  Future<String> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final res = await getProfile(
        setupState: setupState,
        patchConfig: patchClashConfig,
      );
      return switch (res.base) {
        final base? => await _core.buildProfile(base),
        null => res.yaml,
      };
    } catch (e) {
      dialogs.showBanner(e.toString(), level: BannerLevel.error);
    }
    return '';
  }

  PatchClashConfig _effectivePatchConfig(PatchClashConfig patchConfig) {
    if (ref.read(safeModeProvider)) {
      return patchConfig.copyWith(
        tun: patchConfig.tun.copyWith(enable: false),
        externalController: ExternalControllerStatus.close,
      );
    }
    final authorized =
        ref.read(authorizedTunEnableProvider) ==
        TunAuthorizationState.authorized;
    return patchConfig.copyWith(
      tun: patchConfig.tun.copyWith(
        enable: patchConfig.tun.enable && authorized,
      ),
      // 2026-11-19 业主口径：外部控制器入口已删除。它是内核 REST API，
      // 会绕过客户端打码把完整运行配置暴露出去，一律强制关闭。
      externalController: ExternalControllerStatus.close,
    );
  }

  @protected
  Future<AuthorizeCode> authorizeCore() {
    return system.authorizeCore();
  }

  @visibleForTesting
  Future<bool> requestAdmin(bool enableTun) async {
    if (!enableTun || ref.read(safeModeProvider)) {
      return true;
    }
    final authorizationState = ref.read(authorizedTunEnableProvider);
    if (authorizationState != TunAuthorizationState.none) {
      return true;
    }

    final authorizationNotifier = ref.read(
      authorizedTunEnableProvider.notifier,
    );
    authorizationNotifier.value = TunAuthorizationState.unauthorized;

    final code = await authorizeCore();

    switch (code) {
      case AuthorizeCode.success:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return false;
      case AuthorizeCode.none:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return true;
      case AuthorizeCode.error:
        authorizationNotifier.value = TunAuthorizationState.none;
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        dialogs.showBanner(
          currentAppLocalizations.tunAuthorizationFailed,
          level: BannerLevel.error,
        );
        return true;
    }
  }

  /// An empty profile list is left alone: it is the first-run state, and it is
  /// what the profile stream holds before its first emission.
  @visibleForTesting
  Profile? recoverMissingProfile() {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) return null;
    final profiles = ref.read(profilesProvider);
    if (profiles.isEmpty) return null;
    final fallback = profiles.first;
    commonPrint.log(
      'profile $profileId is missing, falling back to ${fallback.id}',
      logLevel: LogLevel.warning,
    );
    ref.read(currentProfileIdProvider.notifier).value = fallback.id;
    return fallback;
  }

  Future<_SetupTaskResult> _setupConfig({
    bool force = false,
    bool silence = false,
    Future<void> Function()? preloadInvoke,
    FutureOr Function()? onUpdated,
  }) async {
    var profile = ref.read(currentProfileProvider) ?? recoverMissingProfile();
    // A refresh failure is surfaced by safeRun; setup keeps the old profile.
    final nextProfile = await globalState.safeRun(
      () => profile?.checkAndUpdateAndCopy(
        validate: (path, key) => _core.validateProfile(path, key),
      ),
    );
    if (nextProfile != null) {
      profile = nextProfile;
      ref.read(profilesProvider.notifier).put(nextProfile);
    }
    commonPrint.log('setup ===> ${profile?.realLabel}');
    final patchConfig = ref.read(patchClashConfigProvider);
    final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
    if (!shouldContinueSetup) {
      return _SetupTaskResult.handoffToCoreRestart;
    }
    final pushWatch = Stopwatch()..start();
    final realPatchConfig = _effectivePatchConfig(patchConfig);
    final networkSetting = ref.read(networkSettingProvider);
    SetupState? setupState;
    final realProfile = await globalState.safeRun(() async {
      final state = await ref.read(setupStateProvider(profile?.id).future);
      setupState = state;
      return getProfile(setupState: state, patchConfig: realPatchConfig);
    }, title: 'build profile');
    final profileFailed = realProfile == null;
    commonPrint.log('[SETUP] 阶段 构建配置: ${pushWatch.elapsedMilliseconds}ms');
    // 打码池在这里刷新：放在「配置没变就提前返回」之前，否则连续刷新订阅时
    // yamlMd5 不变直接 return，池永远是空的（2026-11-19 的真实成因）。
    unawaited(_refreshSensitiveDomains(profile?.id));
    final setupParams = _setupParams.copyWith(base: realProfile?.base);
    final inputs = switch (setupState) {
      final state? when !profileFailed => (
        state,
        realPatchConfig,
        networkSetting,
        _appliedParams,
      ),
      _ => null,
    };
    final yamlString = realProfile?.yaml ?? '';
    final yamlMd5 = realProfile?.md5 ?? '';
    if (!profileFailed && yamlMd5 == globalState.lastConfigMd5 && !force) {
      _appliedInputs = inputs;
      globalState.lastConfigCounts = realProfile.counts;
      await preloadInvoke?.call();
      return _SetupTaskResult.completed;
    }
    // Go answers a config it rejects by running its built-in default, which
    // has no proxies, so until this push succeeds no applied config is known.
    _appliedInputs = null;
    globalState.lastConfigMd5 = null;
    globalState.lastConfigCounts = null;
    if (system.isAndroid) {
      await ref.read(vpnOptionsProvider.future);
      await preferences.saveShareState(ref.read(sharedStateProvider));
      await preferences.saveAppliedConfigMd5(null);
    }
    // Recaptured so _start's catch can roll back after safeRun swallows it.
    (Object, StackTrace)? handoffFailure;
    var setupFailed = false;
    await globalState.loadingRun(
      () async {
        try {
          if (setupParams.base == null) {
            final configFilePath = await appPath.configFilePath;
            await File(configFilePath).writeAsStringAtomically(yamlString);
          }
          final profileId = profile?.id;
          if (profileId != null) {
            // A Core that ran elevated may have left these root-owned; it
            // reclaims them once it runs elevated again, so the config goes on.
            try {
              await appPath.ensureProviderDirs(profileId);
            } on FileSystemException catch (error) {
              commonPrint.log(
                'provider directories unavailable: ${compactError(error)}',
                logLevel: LogLevel.warning,
              );
            }
          }
          final coreWatch = Stopwatch()..start();
          try {
            await _core.setupConfig(
              params: setupParams,
              preloadInvoke: preloadInvoke,
            );
          } on CoreMethodException catch (error) {
            if (error.code != 'config_rejected') {
              rethrow;
            }
            globalState.lastConfigCounts = configCountsOf(const {});
            await globalState.safeRun(() => onUpdated?.call());
            throw MessageException(error.message);
          } finally {
            commonPrint.log(
              '[SETUP] 阶段 内核应用: ${coreWatch.elapsedMilliseconds}ms',
            );
          }
        } catch (e, s) {
          setupFailed = true;
          if (preloadInvoke != null) {
            handoffFailure = (e, s);
          }
          rethrow;
        }
        globalState.lastConfigMd5 = yamlMd5;
        ref.invalidate(activeRulesProvider);
        globalState.lastConfigCounts =
            realProfile?.counts ?? configCountsOf(const {});
        _appliedInputs = inputs;
        _appliedSplit =
            ref.read(outboundModeProvider) == OutboundModeType.split;
        if (system.isAndroid) {
          await preferences.saveAppliedConfigMd5(yamlMd5);
        }
        await onUpdated?.call();
      },
      silence: true,
      tag: !silence ? LoadingTag.proxies : null,
    );
    _lastPushDuration = pushWatch.elapsed;
    commonPrint.log('[SETUP] 阶段 应用配置总计: ${pushWatch.elapsedMilliseconds}ms');
    if (handoffFailure != null) {
      Error.throwWithStackTrace(handoffFailure!.$1, handoffFailure!.$2);
    }
    if (setupFailed || profileFailed) {
      return _SetupTaskResult.failed;
    }
    return _SetupTaskResult.completed;
  }
}
