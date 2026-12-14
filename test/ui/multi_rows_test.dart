// The 多连接 connection list (between the actions and the log) follows new
// connections while a run adds them, and pauses while the user browses.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/core/runner.dart';
import 'package:nettest/ui/app_state.dart';
import 'package:nettest/ui/run_pages.dart';

const _listKey = ValueKey('multi-rows');

class _Harness {
  _Harness(this.state, this.dir);
  final AppState state;
  final Directory dir;
  int next = 1;

  /// What the runner's sink does: a row per connection, keyed by its index.
  void add(int count, {String status = '连接中', bool error = false}) {
    for (var i = 0; i < count; i++) {
      final idx = next++;
      state.rows[idx] = RowData(idx)
        ..cid = idx
        ..status = status
        ..url = state.mUrlAt(idx - 1)
        // Mixed heights, so the lazily built list has to measure late rows.
        ..error = error && idx.isEven ? '连接 #$idx 超时\n第二行说明' : '';
    }
    state.rowsVersion.value++;
  }

  void update(int idx, String status) {
    state.rows[idx] = RowData(idx)
      ..cid = idx
      ..status = status;
    state.rowsVersion.value++;
  }

  void dispose() {
    state.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

Future<_Harness> _mount(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1180, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final dir = Directory.systemTemp.createTempSync('nettest-multi-rows-');
  final state = AppState(settingsDir: dir.path)
    ..replaceMultiUrls(List.filled(200, 'http://127.0.0.1:1/'));
  final h = _Harness(state, dir);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: MultiPage(state))),
  );
  return h;
}

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: find.byKey(_listKey), matching: find.byType(Scrollable)),
    )
    .position;

Future<void> _frames(WidgetTester tester) async {
  // Finite frames, not pumpAndSettle: AppState keeps a 100 ms timer running.
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void _expectNewestVisible(WidgetTester tester, _Harness h) {
  expect(_position(tester).extentAfter, lessThanOrEqualTo(1));
  final newest = find.text('#${h.next - 1}');
  expect(newest, findsOneWidget);
  expect(
    tester.getRect(newest).overlaps(tester.getRect(find.byKey(_listKey))),
    isTrue,
    reason: 'the newest connection must actually be on screen',
  );
}

Future<void> _wheel(WidgetTester tester, double dy) async {
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: tester.getCenter(find.byKey(_listKey)),
      scrollDelta: Offset(0, dy),
    ),
  );
  await _frames(tester);
}

/// Disposes AppState inside the body: its 100 ms timer must be gone before
/// the test binding checks for pending timers.
void _desktopTest(
  String name,
  Future<void> Function(WidgetTester tester, _Harness h) body,
) => testWidgets(name, (tester) async {
  final h = await _mount(tester);
  try {
    await body(tester, h);
  } finally {
    h.dispose();
  }
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));

void main() {
  _desktopTest('new connections scroll into view while a run adds them', (
    tester,
    h,
  ) async {
    for (var batch = 0; batch < 8; batch++) {
      h.add(9, error: true);
      await _frames(tester);
      if (batch > 1) _expectNewestVisible(tester, h);
    }
    expect(_position(tester).pixels, greaterThan(0));
    expect(find.textContaining('连接 72/200'), findsOneWidget);
    expect(find.text('连接中 72'), findsOneWidget);

    // Status changes of existing rows (keep-alive ticks) keep the view at the end.
    h.update(3, '完成');
    await _frames(tester);
    _expectNewestVisible(tester, h);
    expect(find.text('完成 1'), findsOneWidget);
    expect(find.text('连接中 71'), findsOneWidget);
  });

  _desktopTest('scrolling up pauses following; 回到最新 and the end resume it', (
    tester,
    h,
  ) async {
    h.add(60);
    await _frames(tester);
    _expectNewestVisible(tester, h);
    expect(find.text('回到最新'), findsNothing);

    await _wheel(tester, -400);
    final browsing = _position(tester).pixels;
    expect(_position(tester).extentAfter, greaterThan(100));
    expect(find.text('回到最新'), findsOneWidget);
    h.add(20);
    await _frames(tester);
    expect(
      _position(tester).pixels,
      browsing,
      reason: 'new rows must not pull the user away from what they read',
    );

    await tester.tap(find.text('回到最新'));
    await _frames(tester);
    _expectNewestVisible(tester, h);
    expect(find.text('回到最新'), findsNothing);
    h.add(10);
    await _frames(tester);
    _expectNewestVisible(tester, h);

    // Scrolling back down to the end by hand also resumes.
    await _wheel(tester, -300);
    h.add(5);
    await _frames(tester);
    expect(_position(tester).extentAfter, greaterThan(100));
    await _wheel(tester, 100000);
    h.add(5);
    await _frames(tester);
    _expectNewestVisible(tester, h);
  });

  _desktopTest('unticking 跟随最新 keeps the list still', (tester, h) async {
    h.add(40);
    await _frames(tester);
    await tester.tap(find.text('跟随最新'));
    await _frames(tester);
    final before = _position(tester).pixels;
    h.add(30);
    await _frames(tester);
    expect(_position(tester).pixels, before);
    expect(find.text('回到最新'), findsNothing);
    await tester.tap(find.text('跟随最新'));
    await _frames(tester);
    _expectNewestVisible(tester, h);
  });

  _desktopTest('a new run starts following again from its first row', (
    tester,
    h,
  ) async {
    h.add(60);
    await _frames(tester);
    await _wheel(tester, -400);
    expect(find.text('回到最新'), findsOneWidget);

    h.state.rows.clear(); // what runMulti does before a new run
    h.state.rowsVersion.value++;
    await _frames(tester);
    expect(find.text('连接列表'), findsOneWidget);
    h.next = 1;
    for (var i = 0; i < 6; i++) {
      h.add(10);
      await _frames(tester);
    }
    _expectNewestVisible(tester, h);
    expect(find.text('回到最新'), findsNothing);
  });
}
