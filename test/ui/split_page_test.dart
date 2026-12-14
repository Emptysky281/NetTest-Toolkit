// Function page layout: collapsible options with a one-line summary, and
// draggable heights for the options and the list/log split, remembered per page.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/core/runner.dart';
import 'package:nettest/ui/app_state.dart';
import 'package:nettest/ui/run_pages.dart';
import 'package:nettest/ui/widgets.dart';

const _optionsBar = ValueKey('options-bar-multi');
const _splitBar = ValueKey('split-bar-multi');
const _list = ValueKey('multi-rows');

AppState _state(Directory dir) => AppState(settingsDir: dir.path)
  ..replaceMultiUrls(List.filled(30, 'http://127.0.0.1:1/data.bin'))
  ..mConc = 5
  ..setLayout('multi.columns', 0); // Exercise the adjustable stacked layout.

/// Disposes AppState inside the body: its 100 ms timer must be gone before
/// the test binding checks for pending timers.
void _desktopTest(
  String name,
  Future<void> Function(WidgetTester tester, AppState st, Directory dir) body,
) => testWidgets(name, (tester) async {
  await tester.binding.setSurfaceSize(const Size(1180, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final dir = Directory.systemTemp.createTempSync('nettest-split-page-');
  final st = _state(dir);
  try {
    for (var i = 1; i <= 30; i++) {
      st.rows[i] = RowData(i)
        ..cid = i
        ..status = '完成'
        ..url = st.mUrlAt(0);
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MultiPage(st))));
    await _frames(tester);
    await body(tester, st, dir);
  } finally {
    st.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}, variant: TargetPlatformVariant.only(TargetPlatform.windows));

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

double _top(WidgetTester tester, Key key) =>
    tester.getTopLeft(find.byKey(key)).dy;
double _height(WidgetTester tester, Key key) =>
    tester.getSize(find.byKey(key)).height;

Finder _grip(Key bar) =>
    find.descendant(of: find.byKey(bar), matching: find.byType(Tooltip));

Future<void> _doubleTap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(f);
  await tester.pump(const Duration(milliseconds: 400));
  await _frames(tester);
}

void main() {
  _desktopTest(
    'collapsing the options leaves a summary line and gives the list the room',
    (tester, st, dir) async {
      expect(find.text('连接总数'), findsOneWidget);
      final listBefore = _height(tester, _list);

      await tester.tap(find.text('收起参数'));
      await _frames(tester);
      expect(find.text('连接总数'), findsNothing);
      expect(
        find.text('GET http://127.0.0.1:1/data.bin · 30 个连接 · 并发 5 · keep-alive'),
        findsOneWidget,
      );
      expect(_height(tester, _list), greaterThan(listBefore + 150));
      expect(find.text('开始'), findsOneWidget, reason: 'actions stay visible');
      expect(st.collapsedPanels, {'multi'});

      await tester.tap(find.text('展开参数'));
      await _frames(tester);
      expect(find.text('连接总数'), findsOneWidget);
      expect(_height(tester, _list), moreOrLessEquals(listBefore, epsilon: 1));
      expect(st.collapsedPanels, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  _desktopTest('the list/log split is dragged, remembered and reset', (
    tester,
    st,
    dir,
  ) async {
    final listBefore = _height(tester, _list);
    final barBefore = _top(tester, _splitBar);
    await tester.drag(find.byKey(_splitBar), const Offset(0, 60));
    await _frames(tester);
    expect(_top(tester, _splitBar), moreOrLessEquals(barBefore + 60, epsilon: 2));
    expect(_height(tester, _list), moreOrLessEquals(listBefore + 60, epsilon: 2));
    final share = st.layout['multi.mid']!;
    expect(share, greaterThan(SplitPage.midDefault));

    // Never squeezes the log (or the list) away entirely.
    await tester.drag(find.byKey(_splitBar), const Offset(0, 2000));
    await _frames(tester);
    expect(st.layout['multi.mid'], lessThanOrEqualTo(0.9));

    st.savePrefs();
    // Real file IO: outside the fake-async test zone.
    final restored = await tester.runAsync(() async {
      final again = AppState(settingsDir: dir.path);
      await again.loadPrefs();
      await again.flushHistory();
      again.dispose();
      return again.layout['multi.mid'];
    });
    expect(restored, st.layout['multi.mid']);

    await _doubleTap(tester, _grip(_splitBar));
    expect(st.layout.containsKey('multi.mid'), isFalse);
    expect(_top(tester, _splitBar), moreOrLessEquals(barBefore, epsilon: 1));
  });

  _desktopTest('the options height is dragged; dragging it shut collapses', (
    tester,
    st,
    dir,
  ) async {
    final barBefore = _top(tester, _optionsBar);
    expect(barBefore, greaterThan(200));
    await tester.drag(find.byKey(_optionsBar), const Offset(0, -100));
    await _frames(tester);
    final smaller = _top(tester, _optionsBar);
    expect(smaller, moreOrLessEquals(barBefore - 100, epsilon: 2));
    expect(st.layout['multi.top'], moreOrLessEquals(smaller / 800, epsilon: 0.01));

    // Not taller than the page allows: the action bar, list and log keep room.
    await tester.drag(find.byKey(_optionsBar), const Offset(0, 3000));
    await _frames(tester);
    expect(_top(tester, _optionsBar), lessThanOrEqualTo(800 - SplitPage.minRest));
    expect(find.text('开始'), findsOneWidget);
    await tester.drag(find.byKey(_optionsBar), const Offset(0, -3000));
    await _frames(tester);
    expect(find.text('展开参数'), findsOneWidget, reason: 'dragged shut = collapsed');
    expect(_top(tester, _optionsBar), 0);

    await tester.tap(find.text('展开参数'));
    await _frames(tester);
    expect(
      _top(tester, _optionsBar),
      greaterThan(200),
      reason: 'reopens at the height it had before it was dragged shut',
    );

    // Dragging down from collapsed opens it, following the pointer.
    await tester.tap(find.text('收起参数'));
    await _frames(tester);
    await tester.drag(find.byKey(_optionsBar), const Offset(0, 150));
    await _frames(tester);
    expect(st.collapsedPanels, isEmpty);
    expect(_top(tester, _optionsBar), moreOrLessEquals(150, epsilon: 2));

    await _doubleTap(tester, _grip(_optionsBar));
    expect(st.layout.containsKey('multi.top'), isFalse);
    expect(_top(tester, _optionsBar), moreOrLessEquals(barBefore, epsilon: 1));
    expect(tester.takeException(), isNull);
  });

  _desktopTest('the last run shows one line, the full summary on request', (
    tester,
    st,
    dir,
  ) async {
    st.lastSummary = {
      'text': '批量完成：30 个连接，建连成功 30\n    TCP 握手: avg=1.0ms\n    TTFB    : avg=2.0ms',
      'short': '30/30 成功，TCP p50=1.0ms，TTFB p50=2.0ms，吞吐 1.0MB/s',
    };
    st.status.value++;
    await _frames(tester);
    expect(find.textContaining('30/30 成功'), findsOneWidget);
    expect(find.textContaining('TCP 握手: avg'), findsNothing);
    await tester.tap(find.text('完整汇总'));
    await _frames(tester);
    expect(find.textContaining('TCP 握手: avg'), findsOneWidget);
    await tester.tap(find.text('收起汇总'));
    await _frames(tester);
    expect(find.textContaining('TCP 握手: avg'), findsNothing);
  });
}
