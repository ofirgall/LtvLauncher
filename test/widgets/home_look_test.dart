import 'package:flauncher/widgets/idle_screensaver.dart';
import 'package:flauncher/widgets/low_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('idle screensaver', () {
    late int started;
    Future<void> pump(WidgetTester tester, Duration after) {
      started = 0;
      return tester.pumpWidget(MaterialApp(
          home: IdleScreensaver(after: after, onIdle: () => started++, child: const Focus(autofocus: true, child: Text('home')))));
    }

    testWidgets('starts after the time, and only once', (tester) async {
      await pump(tester, const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 59));
      expect(started, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(started, 1);
      await tester.pump(const Duration(minutes: 10));
      expect(started, 1);
    });

    testWidgets('a button press restarts the time', (tester) async {
      await pump(tester, const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 50));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 50));
      expect(started, 0);
      await tester.pump(const Duration(seconds: 11));
      expect(started, 1);
    });

    testWidgets('waits while a dialog is open', (tester) async {
      await pump(tester, const Duration(seconds: 60));
      final context = tester.element(find.text('home'));
      showDialog(context: context, builder: (_) => const Text('menu'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 3));
      expect(started, 0);
      Navigator.of(context).pop();
      await tester.pump(const Duration(seconds: 61));
      expect(started, 1);
    });

    testWidgets("doesn't start while another app is open", (tester) async {
      await pump(tester, const Duration(seconds: 60));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(minutes: 3));
      expect(started, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 61));
      expect(started, 1);
    });

    testWidgets('zero turns it off', (tester) async {
      await pump(tester, Duration.zero);
      await tester.pump(const Duration(hours: 1));
      expect(started, 0);
    });
  });

  group('low rows', () {
    // Five rows on a 960x540 screen, like the TV's.
    Future<List<FocusNode>> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(960, 504);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final nodes = List.generate(5, (_) => FocusNode());
      final selected = ValueNotifier(0);
      await tester.pumpWidget(MaterialApp(
          home: ListView(
        padding: EdgeInsets.only(top: lowRowTopPadding(504, 110), bottom: 24),
        cacheExtent: 400,
        children: [
          for (var i = 0; i < 5; i++)
            DimmedRow(
              selected: selected, index: i, opacity: 0.35,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(height: 36, child: Text('row $i')),
                Builder(builder: (context) => Focus(
                    focusNode: nodes[i],
                    onFocusChange: (focused) {
                      if (focused) {
                        centerSelected(context, vertical: lowRowAlignment, curve: Curves.linear, duration: const Duration(milliseconds: 10));
                      }
                    },
                    child: SizedBox(key: Key('tile $i'), height: 110, width: 170))),
                const SizedBox(height: 16),
              ]),
            ),
        ],
      )));
      return nodes;
    }

    double opacity(WidgetTester tester, int row) {
      final hidden = find.ancestor(of: find.text('row $row'), matching: find.byType(Opacity));
      return tester.widget<Opacity>(hidden.first).opacity == 0 ? 0 : RowOpacity.of(tester.element(find.text('row $row')))!.value;
    }

    testWidgets('the first row starts low, and the last one is fully visible', (tester) async {
      final nodes = await pump(tester);
      nodes[0].requestFocus();
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const Key('tile 0'))).top, inInclusiveRange(220, 260));
      for (var i = 1; i < 5; i++) {
        nodes[i].requestFocus();
        await tester.pumpAndSettle();
      }
      expect(tester.getRect(find.byKey(const Key('tile 4'))).bottom, lessThanOrEqualTo(504));
    });

    testWidgets('only the selected row is bright, and stays so when the focus leaves the rows', (tester) async {
      final nodes = await pump(tester);
      expect([opacity(tester, 0), opacity(tester, 1)], [1, 0.35]);
      nodes[1].requestFocus();
      await tester.pumpAndSettle();
      expect([opacity(tester, 0), opacity(tester, 1), opacity(tester, 2)], [0.35, 1, 0.35]);
      nodes[2].requestFocus();
      await tester.pumpAndSettle();
      expect([opacity(tester, 0), opacity(tester, 1), opacity(tester, 2)], [0, 0.35, 1]);
      nodes[2].unfocus();
      await tester.pumpAndSettle();
      expect(opacity(tester, 2), 1);
    });
  });
}
