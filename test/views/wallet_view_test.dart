import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/user/wallet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  Future<ProviderContainer> pumpWallet(
    WidgetTester tester, {
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) => GestureDetector(
              key: const ValueKey('open-wallet'),
              behavior: HitTestBehavior.opaque,
              onTap: () => showWalletPage(context),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-wallet')));
    await tester.pumpAndSettle();
    return container;
  }

  for (final size in const [
    Size(1400, 1000),
    Size(900, 1000),
    Size(390, 844),
  ]) {
    testWidgets('钱包页在 $size 下能打开且返回后不会自动重开', (tester) async {
      await pumpWallet(tester, size: size);

      expect(find.byType(WalletView), findsOneWidget);

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.byType(WalletView), findsNothing);
    });
  }
}
