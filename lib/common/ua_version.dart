/// UA 版本占位符替换（纯函数，桌面 / iOS **同源**）。
///
/// 见 `docs/desktop-ios-diff-checklist.md` A8「平台复制型函数」——两端必须保持
/// 实现一致，改动后请同步 `lib/state.dart` 的调用方与
/// `test/common/ua_version_test.dart`（同一份单测在两端都要通过）。
///
/// 背景：OSS 远程配置下发的 UA 预设形如 `LFExp-<slug>/<version>`
/// （品牌英文名 + 版本占位符）。若原样发出，面板 `LFExp.php` 的版本门禁正则
/// 只认数字版本 ⇒ 解析不出 `x.y.z` ⇒ 判成 0.0.0 < `lfexp_min_version`
/// ⇒ 403 + `X-LFExp-Update` ⇒ 订阅/登录全部失败（2026-09-13 iOS 实测根因）。
///
/// 规则（与原 `state.dart: _withRealVersion` 1:1）：
///   1. 含 `<version>`    → 替换为真实客户端版本
///   2. 含 `${version}`   → 同上
///   3. `前缀/x.y.z后缀`  → 替换版本号，保留前缀与后缀
///   4. 其他              → 原样返回
String resolveUaVersion(String userAgent, String version) {
  if (userAgent.contains('<version>')) {
    return userAgent.replaceAll('<version>', version);
  }
  if (userAgent.contains('\${version}')) {
    return userAgent.replaceAll('\${version}', version);
  }
  final re = RegExp(r'^(.+?)/(\d+\.\d+\.\d+)(.*)$');
  final m = re.firstMatch(userAgent);
  if (m == null || m.group(1) == null) return userAgent;
  return '${m.group(1)}/$version${m.group(3) ?? ''}';
}
