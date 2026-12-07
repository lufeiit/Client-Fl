/// TLS 校验策略：自签证书靠「信任锚 + 颁发者身份」，**不靠 host 白名单**。
///
/// 为什么不要白名单：面板 API 地址（oss-config 的 `domain`）我随时会改，任何
/// 「按 host 跳过校验」的名单都会跟着漂移——漏了就静默不校验（安全倒退），
/// 多放了就等于给不该放行的地址开了洞。现口径两条：
///   1) `assets/data/LF.PEM`（**双根 bundle**：LF-V1 Root CA + LFExp DoT CA）装进
///      HttpClient 的 SecurityContext（保留系统根）⇒ LF 自签目标走**完整链校验**
///      （含主机名/SAN 校验），公共 CA 目标走系统根；换地址/换端口都不用改代码。
///   2) 只有当平台拒绝装载自定义根（降级路径）时，才退化成「按**颁发者**判定」：
///      证书 issuer 必须是这两把 LF 根之一，其它一律拒——判据是证书身份，不是 host。
///
/// 换 CA（换根/加根）：见 `docs/oss-config-fields.md` §四；换了必须同步改下面
/// 的 [lfCaSubjectNames]，否则降级路径会认不出新根（严格模式下不受影响）。
library;

import 'dart:io';

/// LF 自有根证书的 DN 名（与 assets/data/LF.PEM 里的两把根一一对应）。
/// 顺序无关，判定只做大小写不敏感的包含匹配。
const List<String> lfCaSubjectNames = ['LF-V1 Root CA', 'LFExp DoT CA'];

/// 判定核心（纯函数、可单测）：这张证书是不是 LF 自有根签的。
/// [issuer] 取 `X509Certificate.issuer`（形如 `CN=LFExp DoT CA`）。
bool isIssuedByLfCaIssuer(String? issuer) {
  if (issuer == null || issuer.isEmpty) {
    return false;
  }
  final lower = issuer.toLowerCase();
  return lfCaSubjectNames.any((name) => lower.contains(name.toLowerCase()));
}

/// [HttpClient.badCertificateCallback] / [SecureSocket.startConnect] 的
/// `onBadCertificate` 判定。只在「信任锚没装上」的降级路径才会被问到：
/// 锚装上了就走正常链校验，公共 CA 目标根本不会回调到这里。
bool isIssuedByLfCa(X509Certificate cert) {
  return isIssuedByLfCaIssuer(cert.issuer);
}
