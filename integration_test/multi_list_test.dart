// Desktop check in a real window: the 多连接 connection list follows new
// connections during a real run against a local server.
//   flutter test integration_test/multi_list_test.dart -d windows
// Uses a temporary settings directory; it does not read or clean the user's
// settings, history or multi-instance folders.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nettest/main.dart';
import 'package:nettest/ui/app_state.dart';

import '../test/support/mock_servers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('connection list follows a real run in the app window', (
    tester,
  ) async {
    final mock = MockServers();
    await mock.start();
    final dir = Directory.systemTemp.createTempSync('nettest-it-multi-');
    final st = AppState(settingsDir: dir.path)
      // Each connection receives part of the body, then waits: rows stay put.
      ..replaceMultiUrls(List.filled(120, 'http://127.0.0.1:${mock.httpPort}/stall'))
      ..multi.keepAlive = false
      ..mConc = 120
      ..mStagger = 0.03;
    st.settings
      ..saveOn = false
      ..bindOn = false;
    try {
      await tester.pumpWidget(NetTestApp(st));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('多连接'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始'));

      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('multi-rows')),
              matching: find.byType(Scrollable),
            ),
          )
          .position;

      var checks = 0, behind = 0;
      final stopAt = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(stopAt)) {
        await tester.pump(const Duration(milliseconds: 250));
        if (find.byKey(const ValueKey('multi-rows')).evaluate().isEmpty) {
          continue;
        }
        final p = position();
        if (p.maxScrollExtent <= 0) continue; // still fits, nothing to follow
        checks++;
        // Allow one batch in flight (rows arrive every 100 ms).
        if (p.extentAfter > 200) behind++;
        if (st.rows.length >= 120) break;
      }
      await tester.pump(const Duration(milliseconds: 500));
      final newest = st.rows.keys.reduce((a, b) => a > b ? a : b);
      final p = position();
      // ignore: avoid_print
      print(
        'rows ${st.rows.length}, checks $checks, behind $behind, '
        'pixels ${p.pixels.toStringAsFixed(1)} / max ${p.maxScrollExtent.toStringAsFixed(1)}',
      );
      expect(checks, greaterThan(5), reason: 'the list must have overflowed');
      expect(behind, 0, reason: 'never left behind while connections were added');
      expect(p.extentAfter, lessThanOrEqualTo(1));
      expect(find.text('#$newest'), findsOneWidget);

      await tester.tap(find.text('停止'));
      await tester.pump(const Duration(seconds: 1));
    } finally {
      st.dispose();
      await mock.stop();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });
}
