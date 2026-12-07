// gen-l10n 生成的 l10n_*.dart 在每个 getter 前带 @override；部分 Flutter
// 版本的 kernel 编译器会把它判成「Not a constant expression」（3.47/3.50
// 实测都复现），导致 build/test 失败。@override 只是注解，去掉不影响行为。
// 用法：flutter gen-l10n && dart run tool/fix_l10n.dart
import 'dart:io';

void main() {
  final dir = Directory('lib/l10n');
  var count = 0;
  for (final f in dir.listSync().whereType<File>()) {
    if (!f.path.endsWith('.dart')) {
      continue;
    }
    final text = f.readAsStringSync();
    if (!text.contains('@override')) {
      continue;
    }
    f.writeAsStringSync(text.replaceAll('@override', ''));
    count++;
  }
  print('fix_l10n: stripped @override from $count files');
}
