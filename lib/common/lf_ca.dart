import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/print.dart';
import 'package:flutter/services.dart';

/// LFExp 自签根证书 bundle（双根：LF-V1 Root CA + LFExp DoT CA）。
///
/// 面板下发的节点里 `ca: LF.PEM` 是相对路径，内核与 App 都从家目录找它；
/// 这份文件随包发布，启动时落到家目录，内容变化（换根/加根）才覆盖。
class LfCa {
  LfCa._();

  static const String assetPath = 'assets/data/LF.PEM';
  static const String bundleName = 'LF.PEM';

  static Uint8List? _bytes;

  /// 已加载的信任锚字节；未加载完为 null。
  static Uint8List? get bytes => _bytes;

  /// 把 LF.PEM 落到家目录（与 geo 数据同目录，内核 `ca:` 相对路径从这里解析）。
  static Future<void> install() async {
    try {
      final data = await rootBundle.load(assetPath);
      final content = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      _bytes = content;
      final home = await appPath.homeDirPath;
      final file = File('$home/$bundleName');
      if (await file.exists()) {
        final current = await file.readAsBytes();
        if (current.length == content.length) {
          var same = true;
          for (var i = 0; i < current.length; i++) {
            if (current[i] != content[i]) {
              same = false;
              break;
            }
          }
          if (same) {
            return;
          }
        }
      }
      await Directory(home).create(recursive: true);
      await file.writeAsBytes(content, flush: true);
      commonPrint.log('[CA] $bundleName 已落盘 ${content.length}B');
    } catch (e) {
      commonPrint.log('[CA] $bundleName 装载失败：$e');
    }
  }
}
