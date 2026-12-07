import 'dart:io';

import 'package:flutter/foundation.dart';

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);

extension NetworkInterfaceExt on NetworkInterface {
  bool get isWifi {
    final nameLowCase = name.toLowerCase();
    if (nameLowCase.contains('wlan') ||
        nameLowCase.contains('wi-fi') ||
        nameLowCase == 'en0' ||
        nameLowCase == 'eth0') {
      return true;
    }

    return false;
  }

  bool get includesIPv4 {
    return addresses.any((addr) => addr.isIPv4);
  }
}

extension InternetAddressExt on InternetAddress {
  bool get isIPv4 {
    return type == InternetAddressType.IPv4;
  }
}

/// 虚拟网桥/隧道不是「内网 IP」：docker、br-*、veth、tun 这些接口上的地址
/// 对用户没有意义，还会把真正的网卡挤到后面。
bool _isVirtualInterface(String name) {
  final lower = name.toLowerCase();
  if (Platform.isWindows) {
    // 开了 Hyper-V 的 Windows 上，真实网卡也叫 "vEthernet (wan)" —— 它刚好以
    // "veth" 开头，会被下面的 Linux 判据误伤，整机于是取不到内网地址
    // （仪表盘一直显示「无网络」）。这里只排掉明确属于虚拟交换机的名字。
    return lower.contains('wsl') ||
        lower.contains('default switch') ||
        lower.contains('hyper-v') ||
        lower.startsWith('clash') ||
        lower.startsWith('flclash') ||
        lower.startsWith('tap');
  }
  return lower.startsWith('br-') ||
      lower.startsWith('docker') ||
      lower.startsWith('veth') ||
      lower.startsWith('virbr') ||
      lower.startsWith('tun') ||
      lower.startsWith('utun') ||
      lower.startsWith('tap') ||
      lower.startsWith('meta') ||
      lower.startsWith('clash') ||
      lower.startsWith('flclash');
}

Future<String?> getLocalIpAddress() async {
  final List<NetworkInterface> interfaces =
      (await listNetworkInterfaces(
          includeLoopback: false,
        )).where((interface) => !_isVirtualInterface(interface.name)).toList()
        ..sort((a, b) {
          if (a.isWifi && !b.isWifi) return -1;
          if (!a.isWifi && b.isWifi) return 1;
          if (a.includesIPv4 && !b.includesIPv4) return -1;
          if (!a.includesIPv4 && b.includesIPv4) return 1;
          return 0;
        });
  for (final interface in interfaces) {
    final addresses = interface.addresses;
    if (addresses.isEmpty) {
      continue;
    }
    addresses.sort((a, b) {
      if (a.isIPv4 && !b.isIPv4) return -1;
      if (!a.isIPv4 && b.isIPv4) return 1;
      return 0;
    });
    return addresses.first.address;
  }
  return '';
}
