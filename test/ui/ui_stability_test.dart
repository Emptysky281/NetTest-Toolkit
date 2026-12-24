import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/core/runner.dart';
import 'package:nettest/main.dart';
import 'package:nettest/ui/app_state.dart';
import 'package:nettest/ui/run_pages.dart';
import 'package:nettest/ui/widgets.dart';

import '../support/mock_servers.dart';
import '../support/widget_history.dart';

Future<AppState> _mount(
  WidgetTester tester, {
  Size size = const Size(1180, 900),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final dir = Directory.systemTemp.createTempSync('nettest-ui-fix-');
  final st = AppState(settingsDir: dir.path);
  st.settings
    ..bindOn = false
    ..saveOn = false;
  addTearDown(() {
    st.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  await tester.pumpWidget(NetTestApp(st));
  return st;
}

Future<void> _go(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationRail),
      matching: find.text(label),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets(
    'open history panel and payload menu track peer writes without changing drafts',
    (tester) async {
      final st = await _mount(tester);
      final peer = AppState(settingsDir: st.settings.saveDir);
      try {
        Future<void> publish(Future<void> Function() change) async {
          change();
          await drainHistory(tester, peer);
          st.refreshHistory();
          await drainHistory(tester, st);
          await tester.pumpAndSettle();
        }

        const first = 'http://localhost/old', second = 'http://localhost/new';
        await publish(() => peer.rememberUrl(first));
        await tester.tap(find.text('链接历史'));
        await tester.pumpAndSettle();
        await drainHistory(tester, st);
        await publish(() => peer.rememberUrl(second));
        expect(find.text(second), findsOneWidget);
        await tester.tap(find.text(second));
        await tester.pumpAndSettle();
        expect(st.single.url, second);
        await tester.tap(find.text('请求头与正文'));
        await tester.pumpAndSettle();
        final body = find.descendant(
          of: find.byType(PayloadField),
          matching: find.byType(TextField),
        );
        await tester.enterText(body, 'draft');
        await publish(() => peer.rememberPayload('first body'));
        await tester.tap(find.byTooltip('从载荷历史选择 (1)'));
        await tester.pumpAndSettle();
        await publish(() => peer.rememberPayload('new body'));
        expect(st.single.payload, 'draft');
        expect(find.text('new body'), findsOneWidget);
        await tester.tap(find.text('new body'));
        await tester.pumpAndSettle();
        expect(st.single.payload, 'new body');
        expect(st.single.url, second);
        expect(st.singleRunner, isNull);
      } finally {
        peer.dispose();
        st.dispose();
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'history drawer filters and fills the current form without auto-starting',
    (tester) async {
      final st = await _mount(tester);
      try {
        const a = 'http://localhost/alpha', b = 'http://localhost/beta';
        final file = File('${st.settings.saveDir}/url_history.json');
        file.writeAsStringSync('["$a","$b"]');
        await tester.runAsync(st.refreshHistory);
        await tester.pump();
        Future<void> choose(String url) async {
          await tester.tap(find.text('链接历史'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, '搜索域名或路径'),
            url.split('/').last,
          );
          await tester.pump();
          await tester.tap(
            find.descendant(of: find.byType(Drawer), matching: find.text(url)),
          );
          await tester.pumpAndSettle();
        }

        await choose(a);
        expect(st.single.url, a);
        expect(find.text(a), findsOneWidget);
        await _go(tester, '多连接');
        await choose(b);
        await choose(a);
        await choose(b);
        expect(st.effectiveMultiUrls(), [b, a, b]);
        expect(st.multiRunner, isNull);
        expect(st.singleRunner, isNull);
        expect(st.single.url, a);
        await _go(tester, '连接复用');
        await choose(a);
        expect(st.reuse.nonEmptyUrls(), [a]);
        expect(tester.takeException(), isNull);
      } finally {
        await drainHistory(tester, st);
        st.dispose();
      }
    },
  );

  testWidgets(
    'desktop layout switches and resizes without losing page inputs',
    (tester) async {
      final st = await _mount(tester);
      try {
        final input = find.descendant(
          of: find.byType(PageUrl),
          matching: find.byType(TextField),
        );
        await tester.enterText(input, 'http://localhost/draft');
        await tester.pump();
        await tester.drag(
          find.byKey(const ValueKey('width-grip-single')),
          const Offset(70, 0),
        );
        await tester.pumpAndSettle();
        expect(st.layout['single.width'], greaterThan(0.46));
        await tester.tap(find.byTooltip('上下布局'));
        await tester.pumpAndSettle();
        expect(find.text('http://localhost/draft'), findsOneWidget);
        expect(st.layout['single.columns'], 0);
        await tester.tap(find.text('左右布局'));
        await tester.pumpAndSettle();
        expect(st.layout['single.columns'], 1);
        expect(find.text('http://localhost/draft'), findsOneWidget);
        expect(find.text('实时日志'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
      }
    },
  );

  testWidgets(
    'multi starts with explicit rows, supports batch edits and locates missing URLs',
    (tester) async {
      final st = await _mount(tester);
      try {
        await _go(tester, '多连接');
        expect(find.byType(PageUrl), findsNothing);
        expect(find.byType(UrlCombo), findsNWidgets(2));
        final inputs = find.descendant(
          of: find.byType(UrlCombo),
          matching: find.byType(TextField),
        );
        await tester.enterText(inputs.first, 'http://127.0.0.1/a');
        await tester.pump();
        await tester.tap(find.text('用首行补空'));
        await tester.pumpAndSettle();
        expect(st.effectiveMultiUrls(), List.filled(2, 'http://127.0.0.1/a'));
        await tester.tap(find.text('添加链接'));
        await tester.pumpAndSettle();
        expect(st.mCount, 3);
        await tester.tap(find.text('收起参数'));
        await tester.pump();
        await tester.tap(find.text('开始'));
        await tester.pumpAndSettle();
        expect(st.multiRunner, isNull);
        expect(st.collapsedPanels, isNot(contains('multi')));
        expect(find.textContaining('连接 #3：目标 URL 不能为空'), findsWidgets);
        Future<void> paste(String text, {bool append = false}) async {
          await tester.ensureVisible(find.text('批量粘贴'));
          await tester.tap(find.text('批量粘贴'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            ),
            text,
          );
          if (append) await tester.tap(find.textContaining('追加到现有列表'));
          await tester.pump();
          await tester.tap(find.text('确定'));
          await tester.pumpAndSettle();
        }

        await paste(' http://a/1 \r\n\nhttp://b/2');
        await paste('http://a/1', append: true);
        expect(st.effectiveMultiUrls(), [
          'http://a/1',
          'http://b/2',
          'http://a/1',
        ]);
        await tester.tap(find.byTooltip('删除此行').first);
        await tester.pumpAndSettle();
        expect(st.effectiveMultiUrls(), ['http://b/2', 'http://a/1']);
        expect(st.single.url, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
      }
    },
  );

  testWidgets(
    'folded request fields keep the configured body and headers visible on reopen',
    (tester) async {
      final st = await _mount(tester);
      try {
        await tester.tap(find.text('请求头与正文'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, '附加请求头（每行一个）'),
          'X-Test: 1',
        );
        await tester.enterText(
          find.descendant(
            of: find.byType(PayloadField),
            matching: find.byType(TextField),
          ),
          'key=value',
        );
        await tester.tap(find.text('请求头与正文'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('请求头与正文 · 已设置'));
        await tester.pumpAndSettle();
        expect(find.text('key=value'), findsOneWidget);
        expect(find.text('X-Test: 1'), findsOneWidget);
        expect(st.single.payload, 'key=value');
      } finally {
        st.dispose();
      }
    },
  );

  testWidgets(
    'log source filter and clear preserve other pages and pending events',
    (tester) async {
      final st = await _mount(tester);
      try {
        st.note('keep-single', LogSrc.single);
        st.note('remove-multi', LogSrc.multi);
        await _go(tester, '日志');
        await tester.pumpAndSettle();
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('多连接').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('remove-multi'), findsOneWidget);
        expect(find.textContaining('keep-single'), findsNothing);
        st.note('pending-multi', LogSrc.multi);
        await tester.tap(find.text('清空当前来源'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(st.logsFor(LogSrc.multi), isEmpty);
        expect(st.logs.single.e.msg, 'keep-single');
        expect(st.logsFor(LogSrc.single).single.e.msg, 'keep-single');
      } finally {
        st.dispose();
      }
    },
  );

  testWidgets(
    'target fields are independent and expose shared history and outbound settings',
    (tester) async {
      final st = await _mount(tester);
      try {
        expect(find.text('链接历史'), findsOneWidget);
        expect(find.text('直连'), findsOneWidget);
        expect(find.text('仅用于本页 · 下拉选择共享历史'), findsOneWidget);
        final input = find.descendant(
          of: find.byType(SinglePage),
          matching: find.byType(UrlCombo),
        );
        await tester.enterText(
          find.descendant(of: input, matching: find.byType(TextField)),
          'https://single.example/x',
        );
        expect(st.single.url, 'https://single.example/x');
        expect(st.effectiveMultiUrls(), ['', '']);
        expect(st.step.url, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
        await tester.runAsync(
          () => st.flushHistory().timeout(const Duration(seconds: 2)),
        );
      }
    },
  );

  testWidgets(
    'step certificate UI follows global settings until explicitly overridden',
    (tester) async {
      final st = await _mount(tester);
      try {
        st.settings.verifyCerts = true;
        st.status.value++;
        await _go(tester, '分阶段');
        Finder checkbox() => find.descendant(
          of: find.widgetWithText(Check, '校验证书'),
          matching: find.byType(Checkbox),
        );
        expect(tester.widget<Checkbox>(checkbox()).value, isTrue);
        await tester.tap(find.text('校验证书'));
        await tester.pump();
        expect(st.step.verify, isFalse);
        await tester.tap(find.text('恢复跟随全局'));
        await tester.pump();
        expect(st.step.verify, isNull);
        expect(tester.widget<Checkbox>(checkbox()).value, isTrue);
        await _go(tester, '设置');
        await tester.ensureVisible(find.text('强制校验证书'));
        await tester.tap(find.text('强制校验证书'));
        await tester.pump();
        await _go(tester, '分阶段');
        expect(tester.widget<Checkbox>(checkbox()).value, isFalse);
        expect(st.step.verify, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
        await tester.runAsync(
          () => st.flushHistory().timeout(const Duration(seconds: 2)),
        );
      }
    },
  );

  testWidgets(
    'multi backend rejects simultaneous starts as well as disabled buttons',
    (tester) async {
      final st = await _mount(tester);
      try {
        final mock = MockServers();
        await tester.runAsync(mock.start);
        addTearDown(() => tester.runAsync(mock.stop));
        final base = 'http://127.0.0.1:${mock.httpPort}';
        st.replaceMultiUrls(['$base/echo', '$base/chunked']);
        st.multi.keepAlive = false;
        st.mConc = 1;
        await _go(tester, '多连接');
        final context = tester.element(find.byType(MultiPage));
        final runners = <MultiRunner>{};
        st.status.addListener(() {
          if (st.multiRunner != null) runners.add(st.multiRunner!);
        });
        await tester.runAsync(() async {
          final first = st.runMulti(context);
          expect(st.multiBusy, isTrue);
          await Future.wait([first, st.runMulti(context)]);
          await st.multiRunner!.done;
        });
        await tester.pump();
        expect(runners, hasLength(1));
        expect(st.multiRunner!.summary!['fullOk'], 2);
        expect(st.multiRunner!.sessions.map((s) => s.parser.done.single.path), [
          '/echo',
          '/chunked',
        ]);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
        await tester.runAsync(
          () => st.flushHistory().timeout(const Duration(seconds: 2)),
        );
      }
    },
  );

  testWidgets('updated two-line target hints fit the narrow layout', (
    tester,
  ) async {
    final st = await _mount(tester, size: const Size(390, 844));
    try {
      for (final label in ['多连接', '连接复用', '分阶段', '单连接']) {
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(UrlCombo), findsWidgets);
        expect(find.byTooltip('链接历史'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    } finally {
      st.dispose();
      await tester.runAsync(
        () => st.flushHistory().timeout(const Duration(seconds: 2)),
      );
    }
  });
}
