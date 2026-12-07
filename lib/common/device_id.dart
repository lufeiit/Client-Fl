import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/app.dart' show app;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

// LFExp 设备标识（硬件指纹派生 + 指纹绑定持久化）：
// - device-id：sha256('lfexp-device-v1|' + 硬件指纹) 前 32 位 hex。
//   Windows=MachineGuid；Linux=/etc/machine-id（fallback dbus machine-id/product_uuid）；
//   macOS=IOPlatformUUID；Android=ANDROID_ID（Settings.Secure，经 AppPlugin
//   'getAndroidId' 通道获取）；iOS=IdentifierForVendor。
// - device-id.json：{v, hw, id} 指纹绑定持久化。为什么不纯实时计算：桌面端硬件
//   查询偶发失败（reg/ioreg 超时、权限受限），旧实现失败即走随机回退 ID，硬件
//   恢复后又切回指纹 ID ⇒ 服务端把同一台机器记成 2 台设备（设备超限误伤）。
//   现在：指纹可用 → 计算并落盘绑定（幂等）；查询失败 → 沿用上次绑定身份；
//   文件含 hw 绑定，复制到正常机器会因指纹不一致被覆写，防伪属性保留。
// - device-name：系统名称 + 版本（如 macOS 15.0 / Windows 11 / Linux 6.1.0），持久化

/// 硬件指纹哈希（前 32 位 hex）＝ 指纹可用时的最终设备 ID
String _hardwareDigest(String hw) => sha256
    .convert(utf8.encode('lfexp-device-v1|$hw'))
    .toString()
    .substring(0, 32);

/// 面板代际迁移记账用：桌面/安卓只有 v1 一条口径（iOS 才有 Keychain 第二锚点），
/// 设备 ID 不会因换代漂移 ⇒ 恒报 v1，也不送 device_id_legacy。
String deviceIdDerivationSource() => 'v1';

/// device-id.json 绑定记录（{v, hw, id}）
@visibleForTesting
class DeviceIdBinding {
  const DeviceIdBinding({required this.hw, required this.id});

  /// 硬件指纹哈希（[_hardwareDigest]）；null = 随机回退身份
  final String? hw;

  /// 最终设备 ID
  final String id;

  factory DeviceIdBinding.fromJson(Map<String, dynamic> json) =>
      DeviceIdBinding(
        hw: json['hw'] is String && (json['hw'] as String).isNotEmpty
            ? json['hw'] as String
            : null,
        id: json['id'] is String ? json['id'] as String : '',
      );

  Map<String, dynamic> toJson() => {'v': 1, 'hw': hw, 'id': id};
}

/// 设备身份决策（纯函数，单测入口；getLocalDeviceId 的核心逻辑）：
/// - 指纹可用：绑定 hw 与当前指纹一致 → 幂等复用原 id（同机永远同 id）；
///   不一致（指纹变化 / 首次绑定 / 伪造复制文件）→ 重算并覆写；
/// - 指纹查询失败（hw=null）：沿用上次绑定身份（防硬件查询抖动把同一台机器
///   拆成两台设备）；无绑定才随机回退（hw=null 落盘，仅无指纹环境持久）。
@visibleForTesting
DeviceIdBinding resolveDeviceIdBinding({
  required String? hw,
  DeviceIdBinding? bound,
}) {
  if (hw != null) {
    final digest = _hardwareDigest(hw);
    if (bound != null && bound.hw == digest && bound.id.isNotEmpty) {
      return DeviceIdBinding(hw: digest, id: bound.id);
    }
    return DeviceIdBinding(hw: digest, id: digest);
  }
  if (bound != null && bound.id.isNotEmpty) {
    return DeviceIdBinding(hw: bound.hw, id: bound.id);
  }
  final rand = Random.secure();
  final id = List<int>.generate(
    16,
    (_) => rand.nextInt(256),
  ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return DeviceIdBinding(hw: null, id: id);
}

/// LFEXP: 系统级锚点集合（哈希后逗号分隔），面板用它做「设备 ID 变了但同一台机器」的容错。
///
/// 与 device-id 的区别：device-id 是单一稳定标识（重装系统会变）；锚点是
/// 「重装系统后仍在」的硬件/系统值（SMBIOS UUID、product_uuid、IOPlatformUUID、
/// MediaDrm）。面板按交集匹配，命中就复用旧绑定，不占新设备名额。
/// 原始值不上传，只传 sha256 前 16 位。
Future<String> getDeviceAnchor() async {
  final tokens = <String>{};
  void add(String kind, String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return;
    final digest = sha256
        .convert(utf8.encode(value))
        .toString()
        .substring(0, 16);
    tokens.add('$kind:$digest');
  }

  try {
    if (system.isWindows) {
      add('machine', await _windowsMachineGuid());
      add('smbios', await _windowsSmbiosUuid());
    } else if (system.isLinux) {
      add(
        'machine',
        await _readFirstOf(['/etc/machine-id', '/var/lib/dbus/machine-id']),
      );
      add('product', await _readFirstOf(['/sys/class/dmi/id/product_uuid']));
    } else if (system.isMacOS) {
      add('platform', await _macPlatformUuid());
    } else if (system.isAndroid) {
      add('drm', await app?.getMediaDrmId());
      add(
        'android',
        (await DeviceInfoPlugin().androidInfo).data['androidId'] as String?,
      );
    } else if (system.isIOS) {
      add('idfv', (await DeviceInfoPlugin().iosInfo).identifierForVendor);
    }
  } catch (_) {}
  return tokens.join(',');
}

Future<String?> _windowsMachineGuid() async {
  try {
    final r = await Process.run('reg', [
      'query',
      r'HKLM\SOFTWARE\Microsoft\Cryptography',
      '/v',
      'MachineGuid',
    ]);
    if (r.exitCode != 0) return null;
    final m = RegExp(
      r'MachineGuid\s+REG_SZ\s+(\S+)',
    ).firstMatch(r.stdout.toString());
    return m?.group(1);
  } catch (_) {
    return null;
  }
}

Future<String?> _windowsSmbiosUuid() async {
  try {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      '(Get-CimInstance Win32_ComputerSystemProduct).UUID',
    ]);
    if (r.exitCode != 0) return null;
    final value = r.stdout.toString().trim();
    if (value.isEmpty ||
        value == 'FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF' ||
        value == '00000000-0000-0000-0000-000000000000') {
      return null;
    }
    return value;
  } catch (_) {
    return null;
  }
}

Future<String?> _readFirstOf(List<String> paths) async {
  for (final path in paths) {
    try {
      final file = File(path);
      if (!await file.exists()) continue;
      final value = (await file.readAsString()).trim();
      if (value.isNotEmpty) return value;
    } catch (_) {}
  }
  return null;
}

Future<String?> _macPlatformUuid() async {
  try {
    final r = await Process.run('ioreg', [
      '-rd1',
      '-c',
      'IOPlatformExpertDevice',
    ]);
    final m = RegExp(
      r'"IOPlatformUUID"\s*=\s*"([^"]+)"',
    ).firstMatch(r.stdout.toString());
    return m?.group(1);
  } catch (_) {
    return null;
  }
}

/// 采集平台硬件标识（无权限/异常返回 null）
Future<String?> _hardwareId() async {
  try {
    if (system.isAndroid) {
      // ANDROID_ID（Settings.Secure，Kotlin 侧 'getAndroidId' 通道）：按
      // 签名+用户维度隔离、恢复出厂前稳定；旧实现 info.id 是 Build.ID
      // （系统构建号，OTA 即变 ⇒ 设备身份漂移）。通道未实现/返回空时回退
      // null（沿用绑定或随机回退）。
      // LFEXP: 优先 MediaDrm（卸载重装不变，不受 debug/release 签名影响）；
      // 取不到（老设备/ROM 限制）再回退 ANDROID_ID。
      try {
        final drm = await app?.getMediaDrmId();
        if (drm != null && drm.isNotEmpty) return 'android:drm:$drm';
      } catch (_) {}
      final androidId =
          (await DeviceInfoPlugin().androidInfo).data['androidId'] as String?;
      if (androidId != null &&
          androidId.isNotEmpty &&
          // 已知坏值：Android 2.2 及部分 ROM 全设备同值，不具备唯一性
          androidId != '9774d56d682e549c') {
        return 'android:$androidId';
      }
      return null;
    }
    if (system.isIOS) {
      final info = await DeviceInfoPlugin().iosInfo;
      final vid = info.identifierForVendor;
      if (vid != null && vid.isNotEmpty) return 'ios:$vid';
      return null;
    }
    if (system.isWindows) {
      final r = await Process.run('reg', [
        'query',
        r'HKLM\SOFTWARE\Microsoft\Cryptography',
        '/v',
        'MachineGuid',
      ]);
      if (r.exitCode == 0) {
        final m = RegExp(
          r'MachineGuid\s+REG_SZ\s+(\S+)',
        ).firstMatch(r.stdout.toString());
        if (m != null && m.group(1)!.isNotEmpty) return 'win:${m.group(1)}';
      }
    }
    if (system.isLinux) {
      for (final p in [
        '/etc/machine-id',
        '/var/lib/dbus/machine-id',
        '/sys/class/dmi/id/product_uuid',
      ]) {
        try {
          final f = File(p);
          if (await f.exists()) {
            final v = (await f.readAsString()).trim();
            if (v.isNotEmpty) return 'linux:$v';
          }
        } catch (_) {}
      }
    }
    if (system.isMacOS) {
      final r = await Process.run('ioreg', [
        '-rd1',
        '-c',
        'IOPlatformExpertDevice',
      ]);
      final m = RegExp(
        r'"IOPlatformUUID"\s*=\s*"([^"]+)"',
      ).firstMatch(r.stdout.toString());
      if (m != null && m.group(1)!.isNotEmpty) return 'mac:${m.group(1)}';
    }
  } catch (_) {}
  return null;
}

/// LFEXP: 卸载不清的系统级身份副本（`id|hw`，hw 可为空）。
///
/// 应用数据目录会随卸载/改目录/清数据消失，只靠它挡不住「重装即新设备」。
/// 这里再写一份到系统级位置：
/// - Windows：注册表 HKCU\\Software\\<packageName>\\Identity
/// - Linux：$XDG_CONFIG_HOME/<packageName>/device-id（默认 ~/.config）
/// - macOS：钥匙串（security CLI，login keychain）
/// 读回时若 hw 与当前指纹不一致（文件被拷到别的机器），不采信，避免伪造同一设备。
/// 系统级副本的服务名用品牌 slug（小写英文名），避免两个品牌包共用同一路径。
/// 旧版本用的是官方包名 com.follow.clash，读取时兼容并迁移。
final String _sysCopyService = appName.toLowerCase();
const String _legacySysCopyService = packageName;

String _regPathOf(String service) => 'HKCU\\Software\\$service\\Identity';

Future<String?> _readSystemCopy() async {
  try {
    if (system.isWindows) {
      for (final service in [_sysCopyService, _legacySysCopyService]) {
        final r = await Process.run('reg', [
          'query',
          _regPathOf(service),
          '/v',
          'Data',
        ]);
        if (r.exitCode != 0) continue;
        final m = RegExp(
          r'Data\s+REG_SZ\s+(\S+)',
        ).firstMatch(r.stdout.toString());
        if (m != null) return m.group(1);
      }
      return null;
    }
    if (system.isLinux) {
      final base =
          Platform.environment['XDG_CONFIG_HOME'] ??
          join(Platform.environment['HOME'] ?? '', '.config');
      for (final service in [_sysCopyService, _legacySysCopyService]) {
        final f = File(join(base, service, 'device-id'));
        if (!await f.exists()) continue;
        final value = (await f.readAsString()).trim();
        if (value.isNotEmpty) return value;
      }
      return null;
    }
    if (system.isMacOS) {
      for (final service in [_sysCopyService, _legacySysCopyService]) {
        final r = await Process.run('security', [
          'find-generic-password',
          '-s',
          '$service.device-id',
          '-w',
        ]);
        if (r.exitCode != 0) continue;
        final value = r.stdout.toString().trim();
        if (value.isNotEmpty) return value;
      }
      return null;
    }
  } catch (_) {}
  return null;
}

Future<void> _writeSystemCopy(String payload) async {
  try {
    if (system.isWindows) {
      await Process.run('reg', [
        'add',
        _regPathOf(_sysCopyService),
        '/v',
        'Data',
        '/t',
        'REG_SZ',
        '/d',
        payload,
        '/f',
      ]);
      return;
    }
    if (system.isLinux) {
      final base =
          Platform.environment['XDG_CONFIG_HOME'] ??
          join(Platform.environment['HOME'] ?? '', '.config');
      final dir = Directory(join(base, _sysCopyService));
      await dir.create(recursive: true);
      final tmp = File(join(dir.path, 'device-id.tmp'));
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(join(dir.path, 'device-id'));
      return;
    }
    if (system.isMacOS) {
      await Process.run('security', [
        'add-generic-password',
        '-U',
        '-s',
        '$_sysCopyService.device-id',
        '-a',
        _sysCopyService,
        '-w',
        payload,
      ]);
    }
  } catch (_) {}
}

({String id, String? hw})? _parseSystemCopy(String? raw) {
  if (raw == null) return null;
  final parts = raw.split('|');
  final id = parts.isNotEmpty ? parts[0].trim() : '';
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return null;
  final hw = parts.length > 1 && parts[1].trim().isNotEmpty
      ? parts[1].trim()
      : null;
  return (id: id, hw: hw);
}

/// 设备 ID（**单一来源**，所有上报点必须经此函数；指纹绑定持久化，
/// 见文件头注释）
Future<String> getLocalDeviceId() async {
  final dir = Directory(await appPath.homeDirPath);
  final file = File(join(dir.path, 'device-id.json'));
  DeviceIdBinding? bound;
  try {
    if (await file.exists()) {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map<String, dynamic>) {
        bound = DeviceIdBinding.fromJson(raw);
      }
    }
  } catch (_) {}
  final hw = await _hardwareId();
  final hwDigest = hw == null ? null : _hardwareDigest(hw);
  // LFEXP: 系统级副本优先——卸载重装/改数据目录后仍取回同一身份。
  // hw 不一致（副本被拷到别的机器）则不采信，走指纹重算。
  final copy = _parseSystemCopy(await _readSystemCopy());
  if (copy != null &&
      (hwDigest == null || copy.hw == null || copy.hw == hwDigest)) {
    final binding = DeviceIdBinding(hw: copy.hw, id: copy.id);
    if (bound == null || bound.id != binding.id || bound.hw != binding.hw) {
      await _writeBindingAtomic(file, binding);
    }
    // LFEXP: 命中旧路径（com.follow.clash）时也回写一次当前品牌路径，
    // 完成迁移；幂等，命中新路径时只是重复写同一值。
    await _writeSystemCopy('${binding.id}|${binding.hw ?? ''}');
    return binding.id;
  }
  if (hw != null) {
    // legacy device-id（旧随机回退文件）仅在确认指纹可用后清理：
    // 旧实现无条件删 —— 指纹不可用的机器每次调用都「删了再随机生成」，
    // 身份每次启动都变（重复设备来源之一）。指纹可用后旧文件不再参与身份。
    try {
      final legacyFile = File(join(dir.path, 'device-id'));
      if (await legacyFile.exists()) {
        await legacyFile.delete();
      }
    } catch (_) {}
  } else if (bound == null) {
    // 指纹不可用且无绑定：迁移旧 legacy 随机文件的身份（沿用，不重新随机），
    // 避免升级后已上报的回退身份漂移
    try {
      final legacyFile = File(join(dir.path, 'device-id'));
      if (await legacyFile.exists()) {
        final legacyId = (await legacyFile.readAsString()).trim();
        if (legacyId.isNotEmpty && legacyId.length == 32) {
          final migrated = DeviceIdBinding(hw: null, id: legacyId);
          await _writeBindingAtomic(file, migrated);
          return legacyId;
        }
      }
    } catch (_) {}
  }
  final next = resolveDeviceIdBinding(hw: hw, bound: bound);
  if (bound == null || bound.hw != next.hw || bound.id != next.id) {
    await _writeBindingAtomic(file, next);
  }
  await _writeSystemCopy('${next.id}|${next.hw ?? ''}');
  return next.id;
}

/// 原子写绑定文件（先 .tmp 再 rename：中断不留半截文件 ⇒ 身份不漂移）
Future<void> _writeBindingAtomic(File file, DeviceIdBinding binding) async {
  try {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(binding.toJson()), flush: true);
    await tmp.rename(file.path);
  } catch (_) {
    // 落盘失败不影响本次身份返回（下次启动重试）
  }
}

// 系统名 + 版本：macOS 15.0 / Windows 11 / Linux 6.1.0 / Android 15 / iOS 18
String getSystemDeviceName() {
  final os = Platform.operatingSystem;
  final ver = Platform.operatingSystemVersion;
  String pretty;
  switch (os) {
    case 'macos':
      pretty = 'macOS ' + _extractVersion(ver);
    case 'windows':
      pretty = 'Windows ' + _windowsVersion(ver);
    case 'linux':
      pretty = 'Linux ' + _extractVersion(ver);
    case 'android':
      pretty = 'Android ' + _extractVersion(ver);
    case 'ios':
      pretty = 'iOS ' + _extractVersion(ver);
    default:
      pretty = os;
  }
  return pretty;
}

String _extractVersion(String v) {
  final m = RegExp(r'(\d+\.\d+(\.\d+)?)').firstMatch(v);
  return m?.group(1) ?? v;
}

String _windowsVersion(String v) {
  if (v.contains('10.0.22000') || v.contains('10.0.22631')) return '11';
  if (v.contains('10.0')) return '10';
  return _extractVersion(v);
}

// 本机持久化的设备名（幂等：已存在则复用；首次生成 = 系统名 版本）
Future<String> getLocalDeviceName() async {
  final dir = Directory(await appPath.homeDirPath);
  final f = File(join(dir.path, 'device-name'));
  try {
    if (await f.exists()) {
      final existing = (await f.readAsString()).trim();
      if (existing.isNotEmpty) return existing;
    }
  } catch (_) {}
  final name = getSystemDeviceName();
  try {
    await f.writeAsString(name);
  } catch (_) {}
  return name;
}
