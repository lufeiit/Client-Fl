import 'dart:convert';

import 'package:fl_clash/common/sensitive_cipher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上次**真正下载订阅成功**的完整链接（含 token）与拿到它的时刻。
///
/// 用途只有一条：面板会话已经死了（[PanelFailureKind.authExpired]）而这条链接还在有效期时，
/// 客户端可以**不靠会话**把订阅刷出来 —— 订阅端点只认链接里的 token，不认登录会话。
/// 这让他 later 的调整（订阅地址改回长效 token / 有效期拉长）在客户端侧立刻生效：
/// 链接越长效，"会话死了但订阅照常更新"的时间窗就越长。
///
/// 有效期保守取 120 秒：现网面板跑 `show_subscribe_method=2`（TOTP）且
/// `show_subscribe_expire=3`（分钟），120 秒必定落在窗口内；若站点跑阅后即焚
/// （method=1，token 一次性），这次复用会被订阅端点回 `403 token is error`，
/// 调用方按"链接也已过期"处理，不会多打一次、也不会覆盖会话失效这条结论。
///
/// 明文只在需要时读出来，与订阅链接同级别看待（链接本身就是 bearer 凭证）。
class SubscribeLinkCache {
  const SubscribeLinkCache._();

  static const _prefsKey = 'subscribe_link_cache';

  /// 可复用的最大链接年龄（秒），见类注释。
  static const reuseMaxAgeSeconds = 120;

  /// 读出仍在有效期内的上次链接；没有 / 已过期 ⇒ null。
  static Future<String?> getFresh(String profileKey, {int? nowSeconds}) async {
    final entry = await _get(profileKey);
    if (entry == null) return null;
    final now = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (now - entry.ts > reuseMaxAgeSeconds) return null;
    // 2026-11-20：链接含订阅 token，是 bearer 凭证，落 prefs 必须密文；
    // 旧版本留下的明文由 decrypt 原样返回，读取端两种都认。
    return SensitiveCipher.decrypt(entry.url) ?? entry.url;
  }

  static Future<void> put(String profileKey, String url) async {
    if (url.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _decode(prefs.getString(_prefsKey));
      map[profileKey] = {
        'url': SensitiveCipher.encrypt(url) ?? url,
        'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      };
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {
      // 缓存失败不影响主链路
    }
  }

  static Future<void> remove(String profileKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _decode(prefs.getString(_prefsKey));
      if (map.remove(profileKey) == null) return;
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {
      // 忽略
    }
  }

  static Future<_Entry?> _get(String profileKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entry = _decode(prefs.getString(_prefsKey))[profileKey];
      if (entry is! Map) return null;
      final url = entry['url'];
      final ts = entry['ts'];
      if (url is! String || url.isEmpty || ts is! int) return null;
      return _Entry(url, ts);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }
}

class _Entry {
  const _Entry(this.url, this.ts);
  final String url;
  final int ts;
}
