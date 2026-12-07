import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 开发者模式密码（2026-11-19，对齐二开但换成更硬的哈希）。
///
/// 为什么要密码：开发者模式会露出日志、请求、连接、外部控制器这些排障入口，
/// 普通用户误开既看不懂，也会把节点的真实信息暴露在屏幕上。
///
/// 存储设计：
/// - **不存明文**，存 PBKDF2-HMAC-SHA256（50 000 轮 + 16 字节随机盐）的结果；
/// - 每条记录自带盐与轮数（`pbkdf2$轮数$盐$哈希`），将来提高强度不需要迁移；
/// - 首次运行写入默认密码 `52823471` 的哈希（与二开一致，业主已有的习惯密码）；
/// - 校验用常量时间比较，避免按字节比较泄漏前缀。
class DevMode {
  DevMode._();

  static const _kKey = 'developer_password_hash_v2';
  static const _kDefaultPassword = '52823471';
  static const _iterations = 50000;
  static const _saltLength = 16;

  /// 新建/修改密码时的最小长度（默认密码 8 位）。
  static const int minLength = 8;

  static final _random = Random.secure();

  static List<int> _randomSalt() =>
      List<int>.generate(_saltLength, (_) => _random.nextInt(256));

  static String _derive(String password, List<int> salt, int iterations) {
    final key = utf8.encode(password);
    final hmac = Hmac(sha256, key);
    var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = List<int>.from(block);
    for (var i = 1; i < iterations; i++) {
      block = hmac.convert(block).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= block[j];
      }
    }
    return base64.encode(out);
  }

  static String _encode(String hash, List<int> salt, int iterations) =>
      'pbkdf2\$$iterations\$${base64.encode(salt)}\$$hash';

  static ({int iterations, List<int> salt, String hash})? _decode(String raw) {
    final parts = raw.split(r'$');
    if (parts.length != 4 || parts.first != 'pbkdf2') return null;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0) return null;
    try {
      return (
        iterations: iterations,
        salt: base64.decode(parts[2]),
        hash: parts[3],
      );
    } catch (_) {
      return null;
    }
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// 读回记录；首次运行时写入默认密码的哈希（盐每次随机）。
  static Future<String> _loadOrInit() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_kKey);
    if (existing != null && _decode(existing) != null) return existing;
    final salt = _randomSalt();
    final record = _encode(
      await compute(_deriveTask, (
        password: _kDefaultPassword,
        salt: salt,
        iterations: _iterations,
      )),
      salt,
      _iterations,
    );
    await prefs.setString(_kKey, record);
    return record;
  }

  static Future<bool> verify(String input) async {
    if (input.isEmpty) return false;
    final record = _decode(await _loadOrInit());
    if (record == null) return false;
    // 50k 轮 HMAC 放到 isolate：验证期间 UI 不能卡住（debug 构建尤其明显）。
    return compute(_verifyTask, (
      password: input,
      salt: record.salt,
      hash: record.hash,
      iterations: record.iterations,
    ));
  }

  /// 修改密码（开发者页可用）。
  static Future<void> savePassword(String password) async {
    final salt = _randomSalt();
    final record = _encode(
      await compute(_deriveTask, (
        password: password,
        salt: salt,
        iterations: _iterations,
      )),
      salt,
      _iterations,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKey, record);
  }

  /// 打开开发者模式前的验证：弹一次密码框，输对返回 true。
  ///
  /// 返回 false 覆盖「用户取消」与「密码不对」，调用方只决定是否放行。
  static Future<bool> verifyDevModePassword(BuildContext context) async {
    final l10n = currentAppLocalizations;
    final input = await showFloatingDialog<String>(
      context: Navigator.of(context, rootNavigator: true).context,
      child: InputDialog(
        title: l10n.developerMode,
        value: '',
        obscureText: true,
        hintText: l10n.enterPassword,
        validator: (value) =>
            (value == null || value.isEmpty) ? l10n.enterPassword : null,
      ),
    );
    if (input == null || input.isEmpty) return false;
    final ok = await verify(input);
    if (!ok) {
      commonPrint.log('[DEV] 开发者模式密码错误', logLevel: LogLevel.warning);
    }
    return ok;
  }
}

String _deriveTask(({String password, List<int> salt, int iterations}) args) =>
    DevMode._derive(args.password, args.salt, args.iterations);

bool _verifyTask(
  ({String password, List<int> salt, String hash, int iterations}) args,
) {
  final candidate = DevMode._derive(args.password, args.salt, args.iterations);
  return DevMode._constantTimeEquals(candidate, args.hash);
}
