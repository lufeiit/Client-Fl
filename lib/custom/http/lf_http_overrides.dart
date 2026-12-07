import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/http.dart';
import 'package:fl_clash/common/lf_ca.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 在官方 [AppHttpOverrides] 之上加一层：把 LF.PEM 双根装进
/// SecurityContext 作为附加信任锚（系统根保留），LF 自签目标走完整链校验。
///
/// 只有锚装载失败时才退回「按颁发者放行」的降级判定，避免更加宽松。
class LfHttpOverrides extends AppHttpOverrides {
  LfHttpOverrides(this._container) : super(_container);

  final ProviderContainer _container;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final pem = LfCa.bytes;
    if (pem == null) {
      return super.createHttpClient(context);
    }
    try {
      final anchored = SecurityContext(withTrustedRoots: true)
        ..setTrustedCertificatesBytes(pem);
      // 必须走父类（HttpOverrides 默认实现）创建：直接 HttpClient(context:)
      // 会再次命中 HttpOverrides.current，递归到栈溢出。
      final client = super.createHttpClient(anchored);
      client.badCertificateCallback = (certificate, host, port) =>
          isIssuedByLfCa(certificate);
      client.findProxy = (url) =>
          AppHttpOverrides.findProxyFor(_container, url);
      return client;
    } catch (e) {
      commonPrint.log('[CA] 信任锚装载失败，降级判定：$e');
      return super.createHttpClient(context);
    }
  }
}
