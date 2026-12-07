import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 订阅镜像（健康入口）选择结果的本地缓存。
///
/// 为什么需要：每次刷新都用 9 路并发探活、按**延迟**选镜像，而延迟低 ≠ 带宽好。
/// 实测同一份订阅、同一台设备（2026-09-18 真机 app.log）：
///   - 20:31 选中 156.238.x → 下载 2.7s
///   - 20:42 选中 156.238.x → 下载 6.9s
///   - 21:17 探活选中 154.219.x（探活延迟最低）→ 下载 **19.1s**
/// 即"探活最快"的镜子可能下载最慢。缓存上次**真正下载成功**的镜像并优先复用：
/// 既跳过探活（省 3~5s），又避免反复踩到"延迟低但带宽差"的镜子。
///
/// 镜像失效时由调用方清缓存并回退探活（见 `_updatePanelProfile`）。
class SubscribeHostCache {
  const SubscribeHostCache._();

  static const _prefsKey = 'subscribe_mirror_cache';

  static Future<String?> get(String profileKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final value = decoded[profileKey];
      return value is String && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> put(String profileKey, String host) async {
    if (host.isEmpty) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _decode(prefs.getString(_prefsKey));
      map[profileKey] = host;
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {
      // 缓存失败不影响主链路
    }
  }

  static Future<void> remove(String profileKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _decode(prefs.getString(_prefsKey));
      if (map.remove(profileKey) == null) {
        return;
      }
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {
      // 忽略
    }
  }

  static Map<String, Object?> _decode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return {};
      }
      return decoded.map((key, value) => MapEntry('$key', value));
    } catch (_) {
      // 存储内容损坏：当作没有缓存，并且让后续 put 能重新写回（自愈）
      return {};
    }
  }
}
