import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/scaffold/scaffold.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

/// 「运行中 / 最近请求 / DNS 查询」三页的标题必须落在页面水平中线，
/// 不受左侧返回、右侧搜索/清空/更多按钮宽度的影响。
void main() {
  Future<double> centerOfTitle(
    WidgetTester tester, {
    required String title,
    required bool withWideActions,
  }) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: Scaffold(
          title: title,
          centerTitle: true,
          leading: const SizedBox(width: 56, child: SizedBox.expand()),
          searchState: AppBarSearchState(onSearch: (_) {}),
          iconActions: [
            IconButtonData(glyph: AppGlyphs.search, onPressed: () {}),
            if (withWideActions)
              IconButtonData(glyph: AppGlyphs.broom, onPressed: () {}),
          ],
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text(title).first);
    return rect.center.dx;
  }

  testWidgets('标题居中：右侧操作数量不影响位置', (tester) async {
    final narrow = await centerOfTitle(
      tester,
      title: '运行中',
      withWideActions: false,
    );
    final wide = await centerOfTitle(
      tester,
      title: '最近请求',
      withWideActions: true,
    );
    expect(narrow, closeTo(600, 1));
    expect(wide, closeTo(600, 1));
  });
}
