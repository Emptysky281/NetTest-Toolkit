// Widget tests for the 连接复用 (ReusePage) feature tab.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/main.dart';
import 'package:nettest/ui/app_state.dart';
import 'package:nettest/ui/widgets.dart';

void main() {
  testWidgets('ReusePage sends multiple URLs on one TCP connection and isolates its logs', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1180, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var accepted = 0;
    final paths = <String>[];
    final server = await tester.runAsync(
      () => ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    server!.listen((sock) {
      accepted++;
      final buf = <int>[];
      sock.listen(
        (d) {
          buf.addAll(d);
          while (true) {
            final s = latin1.decode(buf);
            final i = s.indexOf('\r\n\r\n');
            if (i < 0) break;
            final head = s.substring(0, i);
            buf.removeRange(0, i + 4);
            final path = head.split(' ')[1];
            paths.add(path);
            final body = 'DATA:$path';
            sock.add(
              latin1.encode(
                'HTTP/1.1 200 OK\r\nContent-Length: ${body.length}\r\nConnection: keep-alive\r\n\r\n$body',
              ),
            );
          }
        },
        onDone: () => sock.close().catchError((_) => sock),
        onError: (_) {},
      );
    });
    addTearDown(() => tester.runAsync(server.close));

    final dir = Directory.systemTemp.createTempSync('nt_reuse_ui_');
    final st = AppState(settingsDir: dir.path);
    final base = 'http://127.0.0.1:${server.port}';
    final u1 = '$base/elo-ads-android-0.7.0-javadoc.jar';
    final u2 = '$base/elo-ads-android-0.7.0.aar';
    st.reuse.setUrlsFromText('$u1\n$u2');
    st.settings
      ..saveOn = false
      ..bindOn = false;

    try {
      await tester.pumpWidget(NetTestApp(st));
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('连接复用'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('复用请求链接（2 条有效）'), findsOneWidget);
      expect(find.text(u1), findsOneWidget);
      expect(find.text(u2), findsOneWidget);

      await tester.tap(find.text('建立连接并依次请求'));
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (!st.reuseBusy && st.lastReuseSummary != null) break;
      }

      expect(accepted, 1, reason: 'only ONE TCP connection should be opened');
      expect(paths, [
        '/elo-ads-android-0.7.0-javadoc.jar',
        '/elo-ads-android-0.7.0.aar',
      ]);
      expect(st.lastReuseSummary?['ok'], 2);
      expect(st.lastReuseSummary?['total'], 2);
      expect(st.reuseRows.length, 2);
      expect(st.reuseRows[1]!.status, '完成');
      expect(st.reuseRows[2]!.status, '完成');
      expect(st.reuseConn?.status, '完成');
      expect(find.byKey(const ValueKey('reuse-rows')), findsOneWidget);
      expect(find.textContaining('单连接 2/2 成功'), findsOneWidget);

      // Logs are routed only to LogSrc.reuse (and the global 日志 page)
      expect(
        st.logsFor(LogSrc.reuse).any((l) => l.e.msg.contains('连接复用测试')),
        isTrue,
      );
      expect(
        st.logsFor(LogSrc.single).any((l) => l.e.msg.contains('连接复用测试')),
        isFalse,
      );
      expect(
        st.logsFor(LogSrc.multi).any((l) => l.e.msg.contains('连接复用测试')),
        isFalse,
      );
      expect(
        st.logsFor(null).any((l) => l.e.msg.contains('连接复用测试')),
        isTrue,
      );
      expect(
        find.byWidgetPredicate((w) => w is LogView && w.src == LogSrc.reuse),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      st.dispose();
      // Give any in-flight history write a tick to finish before deleting dir.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  testWidgets(
    'ReusePage and 6-tab NavigationBar fit narrow Android phone layout without overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final dir = Directory.systemTemp.createTempSync('nt_reuse_android_');
      final st = AppState(settingsDir: dir.path);
      st.settings
        ..saveOn = false
        ..bindOn = false;

      try {
        await tester.pumpWidget(NetTestApp(st));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('连接复用'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('复用请求链接（0 条有效）'), findsOneWidget);
        expect(find.text('建立连接并依次请求'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('批量粘贴'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'https://repo1.maven.org/maven2/a.jar\nhttps://repo1.maven.org/maven2/b.aar',
        );
        await tester.pump(); // refresh the count and enable confirmation
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(find.text('复用请求链接（2 条有效）'), findsOneWidget);
        expect(st.reuse.nonEmptyUrls(), [
          'https://repo1.maven.org/maven2/a.jar',
          'https://repo1.maven.org/maven2/b.aar',
        ]);
        expect(tester.takeException(), isNull);
      } finally {
        st.dispose();
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
