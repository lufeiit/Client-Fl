import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/site_configs.g.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

/// Apple 设备标识库（identifier → 可读型号名，含 iPhone/iPad/Mac/Apple TV/Vision Pro 等）：
/// - 内置 assets 兜底（约 9KB，发版时随包更新）
/// - 本地缓存 + 低频后台刷新（默认 7 天一次，避免频繁请求被 API 屏蔽）
/// - 刷新失败静默降级（缓存/内置表），无网络依赖即可正常工作
class AppleDeviceDb {
  AppleDeviceDb._();

  static final AppleDeviceDb instance = AppleDeviceDb._();

  static const _kCache = 'apple_devices_map_cache';
  static const _kUpdated = 'apple_devices_map_updated_at';
  static const _refreshInterval = Duration(days: 7);
  static const _apiUrl = 'https://api.ipsw.me/v4/devices';
  static const _assetsPath = 'assets/apple_devices.json';

  Map<String, String> _map = {};
  bool _loaded = false;

  /// 当前映射（已加载：缓存 → assets 兜底；未加载时为空）
  Map<String, String> get map => _map;

  /// 应用启动时调用一次：加载缓存/内置表，并按 TTL 后台刷新
  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    // 1. 本地缓存优先（上次刷新结果）
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_kCache);
      if (cached != null && cached.isNotEmpty) {
        _map = _parse(cached);
      }
    } catch (_) {}
    // 2. 无缓存 → 内置 assets
    if (_map.isEmpty) {
      try {
        final raw = await rootBundle.loadString(_assetsPath);
        _map = _parse(raw);
      } catch (_) {}
    }
    // 3. 低频后台刷新（只在 TTL 过期时请求一次）
    unawaited(_refreshIfStale());
  }

  /// 同步查询（machine → 名称，未命中返回 null）
  String? lookup(String machine) => _map[machine];

  Future<void> _refreshIfStale() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final updated = prefs.getInt(_kUpdated) ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - updated <
          _refreshInterval.inMilliseconds) {
        return;
      }
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 15),
          headers: {'User-Agent': '$genSiteDisplayNameEn/1.0'},
        ),
      );
      final res = await dio.get<dynamic>(_apiUrl);
      final data = res.data;
      if (data is List && data.isNotEmpty) {
        final m = <String, String>{};
        for (final item in data) {
          if (item is Map) {
            final id = item['identifier']?.toString() ?? '';
            final name = item['name']?.toString() ?? '';
            if (_isAppleIdentifier(id) && name.isNotEmpty) {
              m[id] = name;
            }
          }
        }
        if (m.isNotEmpty) {
          _map = m;
          await prefs.setString(_kCache, jsonEncode(m));
          await prefs.setInt(_kUpdated, DateTime.now().millisecondsSinceEpoch);
        }
      }
    } catch (_) {
      // 刷新失败静默：继续用缓存/内置表
    }
  }

  /// Apple 设备 identifier 前缀（含 iPhone/iPad/iPod/Mac/iMac/AppleTV/Vision Pro）
  static bool _isAppleIdentifier(String id) =>
      id.startsWith('iPhone') ||
      id.startsWith('iPad') ||
      id.startsWith('iPod') ||
      id.startsWith('Mac') ||
      id.startsWith('iMac') ||
      id.startsWith('AppleTV') ||
      id.startsWith('RealityDevice');

  Map<String, String> _parse(String raw) {
    try {
      final d = jsonDecode(raw);
      final m = <String, String>{};
      if (d is Map) {
        d.forEach((k, v) => m[k.toString()] = v.toString());
      } else if (d is List) {
        for (final item in d) {
          if (item is Map) {
            final id = item['identifier']?.toString() ?? '';
            final name = item['name']?.toString() ?? '';
            if (id.isNotEmpty && name.isNotEmpty) m[id] = name;
          }
        }
      }
      return m;
    } catch (_) {
      return {};
    }
  }
}
