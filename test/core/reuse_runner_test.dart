// Core tests for single-connection multi-resource reuse (ReuseRunner & resolveReuseUrls).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nettest/core/proxy.dart';
import 'package:nettest/core/runner.dart';
import 'package:nettest/core/session.dart';

class _CountingKeepAliveServer {
  late ServerSocket _server;
  int acceptedConnections = 0;
  final List<(int connId, String path, String connectionHeader)> seen = [];
  bool closeAfterFirst = false;

  int get port => _server.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close();

  void _handle(Socket sock) {
    final connId = ++acceptedConnections;
    final buf = <int>[];
    var chain = Future<void>.value();
    sock.listen(
      (chunk) {
        buf.addAll(chunk);
        chain = chain.then((_) => _serve(sock, connId, buf));
      },
      onDone: () => chain.then((_) => sock.close()).catchError((_) => sock),
      onError: (_) {},
      cancelOnError: true,
    );
  }

  Future<void> _serve(Socket sock, int connId, List<int> buf) async {
    while (true) {
      final text = latin1.decode(buf);
      final end = text.indexOf('\r\n\r\n');
      if (end < 0) return;
      final head = text.substring(0, end);
      buf.removeRange(0, end + 4);
      final firstLine = head.split('\r\n').first;
      final path = firstLine.split(' ')[1];
      final connMatch = RegExp(
        r'^connection:\s*(.+)$',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch(head);
      final connHdr = connMatch?.group(1)?.trim().toLowerCase() ?? '';
      seen.add((connId, path, connHdr));

      final body = switch (path) {
        '/maven2/ad/elo/elo-ads-android/0.7.0/elo-ads-android-0.7.0-javadoc.jar' =>
          'JAR-PAYLOAD-BYTES-001',
        '/maven2/ad/elo/elo-ads-android/0.7.0/elo-ads-android-0.7.0.aar' =>
          'AAR-PAYLOAD-BYTES-002-LONGER',
        _ => 'RES:$path',
      };
      final closeNow = closeAfterFirst || connHdr == 'close';
      final resp =
          'HTTP/1.1 200 OK\r\n'
          'Content-Length: ${body.length}\r\n'
          'Connection: ${closeNow ? 'close' : 'keep-alive'}\r\n'
          '\r\n'
          '$body';
      sock.add(latin1.encode(resp));
      await sock.flush();
      if (closeNow) {
        await sock.close();
        return;
      }
    }
  }
}

void main() {
  test('resolveReuseUrls resolves relative paths and rejects mismatched scheme/port', () {
    final r = resolveReuseUrls([
      'https://repo1.maven.org/maven2/a.jar',
      '',
      '/maven2/b.aar',
      'https://repo1.maven.org/maven2/c.pom',
    ]);
    expect(r.urls, [
      'https://repo1.maven.org/maven2/a.jar',
      'https://repo1.maven.org/maven2/b.aar',
      'https://repo1.maven.org/maven2/c.pom',
    ]);
    expect(r.otherHosts, isEmpty);

    final diffHost = resolveReuseUrls([
      'https://a.example.com/1',
      'https://b.example.com/2',
    ]);
    expect(diffHost.otherHosts, ['b.example.com']);

    expect(
      () => resolveReuseUrls(['', '   ']),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => resolveReuseUrls([
        'https://repo1.maven.org/a.jar',
        'http://repo1.maven.org/b.aar',
      ]),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => resolveReuseUrls([
        'http://127.0.0.1:8080/a',
        'http://127.0.0.1:8081/b',
      ]),
      throwsA(isA<FormatException>()),
    );
  });

  test('ReuseRunner sends multiple distinct resources over a single TCP connection and saves both files', () async {
    final srv = _CountingKeepAliveServer();
    await srv.start();
    final dir = Directory.systemTemp.createTempSync('nt_reuse_core_');
    try {
      final url1 =
          'http://127.0.0.1:${srv.port}/maven2/ad/elo/elo-ads-android/0.7.0/elo-ads-android-0.7.0-javadoc.jar';
      final url2 =
          'http://127.0.0.1:${srv.port}/maven2/ad/elo/elo-ads-android/0.7.0/elo-ads-android-0.7.0.aar';
      final events = <Ev>[];
      final runner = ReuseRunner(
        [url1, url2],
        HttpJob(url1, requestsPerConn: 2, timeout: 5, connectTimeout: 5),
        ProxyConfig(),
        events.add,
        saveDir: dir.path,
      );
      runner.start();
      await runner.done;

      expect(srv.acceptedConnections, 1, reason: 'must reuse ONE TCP connection');
      expect(srv.seen.length, 2);
      expect(srv.seen[0].$1, 1);
      expect(srv.seen[1].$1, 1);
      expect(srv.seen[0].$3, 'keep-alive');
      expect(srv.seen[1].$3, 'keep-alive');
      expect(runner.summary!['ok'], 2);
      expect(runner.summary!['total'], 2);
      expect(runner.rows.map((r) => r.status).toList(), ['完成', '完成']);
      expect(runner.rows.map((r) => r.code).toList(), ['200', '200']);

      final jar = File('${dir.path}${Platform.pathSeparator}elo-ads-android-0.7.0-javadoc.jar');
      final aar = File('${dir.path}${Platform.pathSeparator}elo-ads-android-0.7.0.aar');
      expect(jar.existsSync(), isTrue);
      expect(aar.existsSync(), isTrue);
      expect(jar.readAsStringSync(), 'JAR-PAYLOAD-BYTES-001');
      expect(aar.readAsStringSync(), 'AAR-PAYLOAD-BYTES-002-LONGER');
    } finally {
      await srv.stop();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  test('ReuseRunner supports multiple rounds over the same single TCP connection', () async {
    final srv = _CountingKeepAliveServer();
    await srv.start();
    try {
      final u1 = 'http://127.0.0.1:${srv.port}/res1';
      final u2 = 'http://127.0.0.1:${srv.port}/res2';
      final runner = ReuseRunner(
        [u1, u2],
        HttpJob(u1, requestsPerConn: 4, timeout: 5, connectTimeout: 5),
        ProxyConfig(),
        (_) {},
        rounds: 2,
        closeOnLast: true,
      );
      runner.start();
      await runner.done;

      expect(srv.acceptedConnections, 1);
      expect(srv.seen.map((e) => e.$2).toList(), ['/res1', '/res2', '/res1', '/res2']);
      expect(srv.seen.map((e) => e.$3).toList(), [
        'keep-alive',
        'keep-alive',
        'keep-alive',
        'close',
      ]);
      expect(runner.summary!['ok'], 4);
    } finally {
      await srv.stop();
    }
  });

  test('ReuseRunner reports peer close mid-sequence clearly without hanging', () async {
    final srv = _CountingKeepAliveServer()..closeAfterFirst = true;
    await srv.start();
    try {
      final u1 = 'http://127.0.0.1:${srv.port}/first';
      final u2 = 'http://127.0.0.1:${srv.port}/second';
      final u3 = 'http://127.0.0.1:${srv.port}/third';
      final runner = ReuseRunner(
        [u1, u2, u3],
        HttpJob(u1, requestsPerConn: 3, timeout: 5, connectTimeout: 5, interval: 0.1),
        ProxyConfig(),
        (_) {},
      );
      runner.start();
      await runner.done.timeout(const Duration(seconds: 5));

      expect(srv.acceptedConnections, 1);
      expect(runner.summary!['ok'], 1);
      expect(runner.rows[0].status, '完成');
      expect(runner.rows[1].status, '失败');
      expect(runner.rows[2].status, '跳过');
    } finally {
      await srv.stop();
    }
  });
}
