import 'package:fl_clash/views/support/html_doc_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('注释掉的整节 HTML 不渲染', (tester) async {
    const html = '''
<div class="tutorial-section">
<h1>正常标题</h1>
<p>正常正文</p>
<!-- <div class="tutorial-section"><h1>审计规则</h1>
<iframe src="https://example.com"></iframe></div> -->
</div>''';
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: Builder(
          builder: (context) => wrapViewScopes(
            context,
            SingleChildScrollView(child: HtmlDocView(html: html)),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('正常标题'), findsOneWidget);
    expect(find.textContaining('审计规则'), findsNothing);
  });
}
