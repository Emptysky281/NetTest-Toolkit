import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/ui/app_state.dart';

/// A URL write started by a widget may cross several real file operations.
/// Drain both clocks before releasing the temporary Windows profile.
Future<void> drainHistory(WidgetTester tester, AppState state) async {
  var flushed = false;
  state.flushHistory().then((_) => flushed = true);
  for (var i = 0; i < 100 && !flushed; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(flushed, isTrue);
}
