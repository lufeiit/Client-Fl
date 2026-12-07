import 'dart:convert';

/// 订阅明文内存缓存（2026-10-26 真机取证后加）。
///
/// 订阅在磁盘上始终是密文（X-IV + AES-CBC + X-Content-Sha）；只有下载成功那一刻
/// 手里有一份明文。此前这份明文用完就丢：之后「切换节点」的本地解析、以及下发给
/// 内核的配置，都要靠 profile 元数据里的 `subscribeEncrypted / subscribeIv` 重新解密。
/// 一旦标记与文件内容不一致（历史上解密失败被静默当明文存下来过），就再也解不开：
/// 内核报 `cannot unmarshal !!str ... into config.RawConfig`，本地兜底报
/// 「订阅 YAML 解析为空」，表现就是「订阅下载成功，但切换节点里没有节点」。
///
/// 这里按 profile id 缓存解密成功的那份明文（只在内存，不落盘、不进日志），
/// 让「本地解析」和「下发内核」两条路都不再依赖磁盘上那个可能失配的标记。
class SubscribePlain {
  SubscribePlain._();

  static final Map<String, String> _byProfileId = {};

  static final RegExp _base64Only = RegExp(r'^[A-Za-z0-9+/=$]+$');

  static void put(String profileId, String yaml) {
    if (profileId.isEmpty || yaml.isEmpty) return;
    _byProfileId[profileId] = yaml;
  }

  static String? get(String profileId) {
    final v = _byProfileId[profileId];
    return (v == null || v.isEmpty) ? null : v;
  }

  static void remove(String profileId) {
    _byProfileId.remove(profileId);
  }

  static void clear() {
    _byProfileId.clear();
  }

  /// 诊断用：缓存条目数与总字节（只报数量，不报内容）。
  static int get count => _byProfileId.length;

  static int get bytes {
    var total = 0;
    for (final v in _byProfileId.values) {
      total += utf8.encode(v).length;
    }
    return total;
  }

  /// 按内容本身判断是不是密文（标记不可靠时用）。
  ///
  /// 订阅明文 YAML 必然多行、且含 `proxies` / `proxy-groups` / `mixed-port` 之类的键；
  /// openssl 的输出是单行纯 base64 字符集，两者一眼可分。
  static bool looksLikeCiphertext(String content) {
    if (content.length < 256) return false;
    if (content.contains('proxies') ||
        content.contains('proxy-groups') ||
        content.contains('mixed-port')) {
      return false;
    }
    final trimmed = content.trim();
    if (trimmed.contains('\n')) return false;
    return _base64Only.hasMatch(trimmed);
  }
}
