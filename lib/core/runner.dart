// HTTP job on a session + multi-connection runner with bounded concurrency and summary stats.
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'http.dart';
import 'proxy.dart';
import 'session.dart';
import 'util.dart';

class HttpJob {
  HttpJob(
    this.url, {
    this.method = 'GET',
    this.headers = '',
    this.keepAlive = true,
    this.requestsPerConn = 1,
    this.interval = 0,
    this.hold = 0,
    this.timeout = 8,
    this.connectTimeout = 8,
    this.nodelay = true,
    this.splitSend = false,
    this.splitDelay = 0,
    this.verifyCerts = false,
    this.body,
  });
  final String url, method, headers;
  final bool keepAlive, nodelay, splitSend, verifyCerts;

  /// Custom payload sent as the request body (Content-Length is filled in automatically).
  final Uint8List? body;
  int requestsPerConn;

  /// timeout: reply wait (0 = forever); connectTimeout: DNS/TCP/proxy/TLS (0 = OS decides)
  final double interval, timeout, connectTimeout, splitDelay;
  double hold;
}

Future<void> _sleep(double s, bool Function() stopped) async {
  final end = now() + s;
  while (now() < end && !stopped()) {
    await Future.delayed(
      Duration(milliseconds: ((end - now()) * 1000).clamp(0, 200).round()),
    );
  }
}

/// [url] overrides [HttpJob.url] for this connection (multi mode with per-connection URLs).
Future<int> runHttpOnSession(
  TcpSession sess,
  HttpJob job,
  bool Function() stopped, {
  String? url,
}) async {
  final u = parseUrl(url ?? job.url);
  var ok = 0;
  for (var i = 0; i < job.requestsPerConn; i++) {
    if (stopped()) break;
    final last = i == job.requestsPerConn - 1;
    final parts = buildHttpRequest(
      job.method,
      u.host,
      u.port,
      u.path,
      extraHeaders: job.headers,
      keepAlive: job.keepAlive || !last,
      scheme: u.scheme,
      body: job.body,
    );
    sess.expectResponse(job.method, u.path);
    if (job.splitSend) {
      const labels = ['TX 请求行', 'TX 请求头', 'TX 空行', 'TX Body'];
      for (var k = 0; k < parts.length; k++) {
        if (parts[k].isEmpty) continue;
        if (!await sess.send(parts[k], label: labels[k])) return ok;
        if (job.splitDelay > 0) await _sleep(job.splitDelay, stopped);
      }
    } else {
      final all = [for (final p in parts) ...p];
      if (!await sess.send(
        Uint8List.fromList(all),
        label: 'TX HTTP 请求 #${i + 1}',
      )) {
        return ok;
      }
    }
    if (await sess.waitResponses(i + 1, job.timeout)) {
      ok++;
      sess.ok = ok; // publish progress so a kept-alive row shows 成功 1 while it is still open
    } else {
      final why = sess.state != 'established'
          ? '连接已断开'
          : '${job.timeout}s 内未收到任何数据(回包超时)';
      sess.emit('err', '请求 #${i + 1} 未完成: $why');
      sess.error ??=
          '请求 #${i + 1} $why'; // shown in the row and counted in the summary
      break;
    }
    if (job.interval > 0 && !last) {
      sess.holding = true;
      await _sleep(job.interval, stopped);
      sess.holding = false;
    }
  }
  return ok;
}

class _Sem {
  _Sem(this._n);
  int _n;
  final Queue<Completer<void>> _q = Queue();
  Future<void> acquire() async {
    if (_n > 0) {
      _n--;
      return;
    }
    final c = Completer<void>();
    _q.add(c);
    await c.future;
  }

  void release() => _q.isNotEmpty ? _q.removeFirst().complete() : _n++;
}

class RowData {
  RowData(this.idx);
  final int idx;
  int cid = 0, ok = 0;
  String url = '';
  String status = '',
      dns = '-',
      tcp = '-',
      proxy = '-',
      ttfb = '-',
      codes = '-',
      tx = '0B',
      rx = '0B',
      speed = '-',
      error = '';
  double uptime = 0, idle = 0;
  List<String> toCsv() => [
    '$idx',
    '$cid',
    url,
    status,
    dns,
    tcp,
    proxy,
    ttfb,
    codes,
    '$ok',
    tx,
    rx,
    speed,
    uptime > 0 ? ms(uptime) : '-',
    idle > 0 ? ms(idle) : '-',
    error,
  ];
  static const csvHeader = [
    '#',
    '连接ID',
    'URL',
    '状态',
    'DNS',
    'TCP握手',
    '代理握手',
    'TTFB',
    '状态码',
    '成功',
    '发送',
    '接收',
    '速度',
    '持续',
    '空闲',
    '错误',
  ];
}

class MultiRunner {
  MultiRunner(
    this.job,
    ProxyConfig proxy,
    this.sink, {
    this.count = 10,
    this.concurrency = 10,
    this.stagger = 0,
    this.verbose = false,
    this.bindRange,
    this.saveDir,
    List<String>? urls,
    this.noTls = false,
  }) : proxy = proxy.copy(),
       urls = urls == null ? null : List<String>.unmodifiable(urls);
  final HttpJob job;

  /// true = send the HTTP request in plain text right after the TCP handshake, even for https:// URLs
  /// (no TLS handshake). The Host header and port stay as in the URL.
  final bool noTls;

  /// Per-connection URLs (index 0 = connection #1). A missing or blank entry uses [HttpJob.url].
  final List<String>? urls;

  String urlFor(int idx) {
    final l = urls;
    final u = l != null && idx >= 1 && idx <= l.length ? l[idx - 1].trim() : '';
    return u.isEmpty ? job.url : u;
  }

  final ProxyConfig proxy;
  final EventSink sink;
  final int count, concurrency;
  final double stagger;
  final bool verbose;
  final (int, int)? bindRange;
  final String? saveDir;
  final List<TcpSession> sessions = [];
  bool _stop = false;
  bool running = false;
  Map<String, Object?>? summary;
  final _done = Completer<void>();
  final Map<int, String> _invalidConnections = {};
  Timer? _ticker;
  Future<void> get done => _done.future;

  bool get stopped => _stop;

  void start() {
    if (running || _done.isCompleted) return;
    running = true;
    _run();
  }

  void cancel() {
    _stop = true;
    _ticker?.cancel();
    _ticker = null;
    for (final s in [...sessions]) {
      s.close();
    }
  }

  void _row(int idx, TcpSession s, String status) {
    final st = s.stats;
    String f(String k) => st.containsKey(k) ? ms(st[k]!) : '-';
    final live = s.passive();
    final cur = s.parser.cur;
    final nbytes = s.bodyBytes + (cur?.bodyLen ?? 0);
    final secs = s.bodyTime + (cur != null ? now() - cur.tHead : 0);
    final r = RowData(idx)
      ..cid = s.cid
      ..url = urlFor(idx)
      ..status = status
      ..dns = f('dns')
      ..tcp = f('tcp')
      ..proxy = f('proxy')
      ..ttfb = f('ttfb')
      ..codes = s.parser.done.isEmpty
          ? '-'
          : s.parser.done.map((x) => x.code).join(',')
      ..ok = s.ok
      ..tx = fmtSize(s.txBytes)
      ..rx = fmtSize(s.rxBytes)
      ..speed = nbytes > 0 ? fmtSpeed(nbytes, secs) : '-'
      ..uptime = live.up
      ..idle = live.idle
      ..error = s.error ?? '';
    sink(Ev(s.cid, 'row', '', r));
  }

  Future<void> _worker(int idx, _Sem sem) async {
    var released = false;
    void releaseSlot() {
      if (released) return;
      released = true;
      sem.release();
    }

    TcpSession? session;
    var status = '失败';
    try {
      if (_stop) return;
      final url = urlFor(idx);
      final u = parseUrl(url);
      final s = TcpSession(
        u.host,
        u.port,
        proxy,
        sink,
        timeout: job.timeout,
        connectTimeout: job.connectTimeout,
        nodelay: job.nodelay,
        useTls: u.scheme == 'https' && !noTls,
        verbose: verbose,
        bindRange: bindRange,
        verifyCerts: job.verifyCerts,
      );
      session = s;
      if (noTls && u.scheme == 'https') {
        s.emit('info', '不做 TLS 握手：TCP 握手后直接发送明文请求（$url）');
      }
      if (saveDir != null) {
        s.setSave(saveDir, unique: count > 1 || job.requestsPerConn > 1);
      }
      sessions.add(s);
      s.rowIdx = idx;
      s.onProgress = (x) => _row(idx, x, '传输中');
      _row(idx, s, '连接中');
      if (!await s.connect()) {
        status = _stop ? '已取消' : '失败';
        return;
      }
      _row(idx, s, '已建立');
      s.ok = await runHttpOnSession(s, job, () => _stop, url: url);
      s.tRequestsDone = now();
      // Requests are over: idle holding must not occupy a concurrency slot or
      // count towards transfer time. Hold exactly once, for single and multi.
      releaseSlot();
      var peerClosed = false;
      final allOk = s.ok == job.requestsPerConn;
      final hold = job.hold > 0
          ? job.hold
          : (job.keepAlive && count > 1 ? double.infinity : 0.0);
      if (s.state == 'established' && allOk && !_stop && hold > 0) {
        s.emit('info', hold.isFinite ? '保持连接 ${hold}s' : '保持连接，直到停止或对端关闭');
        s.holding = true;
        await _sleep(hold, () => _stop || s.state != 'established');
        s.holding = false;
        peerClosed = s.state == 'closed' && !_stop;
      }
      final want = job.requestsPerConn;
      status = peerClosed
          ? '对端断开'
          : (_stop && s.ok < want
                ? '已取消'
                : (s.ok == want
                      ? (want == 0 ? '已建立' : '完成')
                      : (s.ok > 0 ? '部分' : '无响应')));
    } catch (e) {
      final message = '连接 #$idx 异常: $e';
      if (session == null) {
        _invalidConnections[idx] = '$e';
        sink(
          Ev(
            0,
            'row',
            '',
            RowData(idx)
              ..url = urlFor(idx)
              ..status = '失败'
              ..error = '$e',
          ),
        );
      } else {
        session.error ??= '$e';
      }
      sink(Ev(session?.cid ?? 0, 'err', message));
    } finally {
      releaseSlot();
      final s = session;
      if (s != null) {
        if (s.state == 'established' || s.state == 'connecting') s.close();
        await s.flushFiles();
        s.onProgress = null;
        if (s.saveErrors > 0 && status == '完成') status = '保存失败';
        _row(idx, s, status);
      }
    }
  }

  /// Live table refresh for open connections. Purely passive: reads state that the
  /// receive path already recorded, never writes to the socket.
  void _startTicker() {
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      for (final s in List<TcpSession>.of(sessions)) {
        if (s.state != 'established') continue;
        final live = s.passive();
        _row(s.rowIdx, s, live.state);
      }
    });
  }

  Future<void> _run() async {
    final t0 = now();
    _startTicker();
    final sem = _Sem(concurrency < 1 ? 1 : concurrency);
    final workers = <Future<void>>[];
    for (var i = 0; i < count; i++) {
      if (_stop) break;
      await sem.acquire();
      if (_stop) {
        sem.release();
        break;
      }
      workers.add(_worker(i + 1, sem));
      if (stagger > 0) await _sleep(stagger, () => _stop);
    }
    await Future.wait(workers);
    _ticker?.cancel();
    _ticker = null;
    for (final s in sessions) {
      if (s.state == 'established') s.close();
    }
    summary = summarize(now() - t0);
    running = false;
    sink(Ev(0, 'done', summary!['text'] as String, summary));
    _done.complete();
  }

  Map<String, Object?> summarize(double wall) {
    final ss = sessions;
    final want = job.requestsPerConn;
    final connOk = ss.where((s) => s.stats.containsKey('tcp')).length;
    final full = ss
        .where((s) => s.ok == want && s.stats.containsKey('tcp'))
        .length;
    final body = ss.fold<int>(0, (a, s) => a + s.bodyBytes);
    // Throughput covers the transfer phase only: from the first connect to the last
    // request finishing. Idle keep-alive holding afterwards is not transfer time.
    final starts = [
      for (final s in ss)
        if (s.t0 > 0) s.t0,
    ];
    final ends = [
      for (final s in ss)
        if (s.tRequestsDone > 0) s.tRequestsDone,
    ];
    final xfer = starts.isNotEmpty && ends.isNotEmpty
        ? ends.reduce((a, b) => a > b ? a : b) -
              starts.reduce((a, b) => a < b ? a : b)
        : wall;
    Map<String, double>? dist(String k) {
      final v = [
        for (final s in ss)
          if (s.stats.containsKey(k)) s.stats[k]!,
      ];
      if (v.isEmpty) return null;
      return {
        'avg': v.reduce((a, b) => a + b) / v.length,
        'p50': percentile(v, 50)!,
        'p95': percentile(v, 95)!,
        'max': v.reduce((a, b) => a > b ? a : b),
      };
    }

    String ds(Map<String, double>? d) => d == null
        ? '-'
        : d.entries.map((e) => '${e.key}=${ms(e.value)}').join(' ');
    final tcp = dist('tcp'), ttfb = dist('ttfb'), prx = dist('proxy');
    final total = ss.length + _invalidConnections.length;
    final n = total == 0 ? 1 : total;
    final saveErrors = ss.fold<int>(0, (n, s) => n + s.saveErrors);
    final lines = [
      '批量完成：$total 个连接，建连成功 $connOk (${(connOk * 100 / n).toStringAsFixed(1)}%)，'
          '请求全部成功 $full (${(full * 100 / n).toStringAsFixed(1)}%)，总耗时 ${ms(wall)}',
      '    TCP 握手: ${ds(tcp)}',
      if (prx != null) '    代理握手: ${ds(prx)}',
      '    TTFB    : ${ds(ttfb)}',
      '    正文合计 ${fmtSize(body)}，整体吞吐 ${fmtSpeed(body, xfer)}'
          '${xfer < wall - 0.5 ? '（传输 ${ms(xfer)}，其余为 keep-alive 保持时间）' : ''}',
    ];
    final errs = <String, int>{};
    for (final error in _invalidConnections.values) {
      errs[error] = (errs[error] ?? 0) + 1;
    }
    for (final s in ss) {
      if (s.error != null) errs[s.error!] = (errs[s.error!] ?? 0) + 1;
    }
    if (total < count) lines.add('    计划 $count 个连接，未启动 ${count - total} 个');
    if (saveErrors > 0) lines.add('    保存失败 $saveErrors 次（HTTP 收包成功与写盘结果分别统计）');
    final top = errs.entries.toList()..sort((a, b) => b.value - a.value);
    for (final e in top.take(5)) {
      lines.add('    错误 x${e.value}: ${e.key}');
    }
    return {
      'text': lines.join('\n'),
      'total': total,
      'planned': count,
      'unstarted': count - total,
      'stopped': _stop,
      'saveErrors': saveErrors,
      'connOk': connOk,
      'fullOk': full,
      'wall': wall,
      'body': body,
      'tcp': tcp,
      'ttfb': ttfb,
      'proxy': prx,
      'errors': errs,
      'short':
          '$full/$total 成功，TCP p50=${tcp != null ? ms(tcp['p50']!) : '-'}，'
          'TTFB p50=${ttfb != null ? ms(ttfb['p50']!) : '-'}，吞吐 ${fmtSpeed(body, xfer)}',
    };
  }
}

/// Validates and resolves a list of URLs to be sent sequentially over one TCP/TLS connection.
/// Blank entries are ignored; entries after the first that start with `/` reuse the first URL's origin.
/// Throws [FormatException] if empty, invalid, or if any entry differs in scheme or port.
({
  List<String> urls,
  String scheme,
  String host,
  int port,
  List<String> otherHosts,
})
resolveReuseUrls(List<String> raw) {
  final entries = [
    for (final item in raw)
      if (item.trim().isNotEmpty) item.trim(),
  ];
  if (entries.isEmpty) {
    throw const FormatException('请至少填写一个目标 URL');
  }
  final first = parseUrl(entries.first);
  final defPort = first.scheme == 'https' ? 443 : 80;
  final hostFmt = first.host.contains(':') ? '[${first.host}]' : first.host;
  final origin =
      '${first.scheme}://$hostFmt${first.port == defPort ? '' : ':${first.port}'}';
  final resolved = <String>[];
  final otherHosts = <String>[];
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final full = i > 0 && entry.startsWith('/') ? '$origin$entry' : entry;
    final u = parseUrl(full);
    if (u.scheme != first.scheme || u.port != first.port) {
      throw FormatException(
        '第 ${i + 1} 个链接的协议或端口与第 1 个不同（${u.scheme}://${u.host}:${u.port} vs '
        '${first.scheme}://${first.host}:${first.port}），无法复用同一条 TCP 连接',
      );
    }
    if (u.host.toLowerCase() != first.host.toLowerCase() &&
        !otherHosts.contains(u.host)) {
      otherHosts.add(u.host);
    }
    resolved.add(full);
  }
  return (
    urls: resolved,
    scheme: first.scheme,
    host: first.host,
    port: first.port,
    otherHosts: otherHosts,
  );
}

class ReuseRowData {
  ReuseRowData(this.idx, this.round, this.url);
  final int idx;
  final int round;
  final String url;
  String status = '等待中';
  String code = '-';
  String ttfb = '-';
  String duration = '-';
  String bodySize = '0B';
  int bodyBytes = 0;
  String speed = '-';
  String savedFile = '';
  String error = '';

  ReuseRowData copy() => ReuseRowData(idx, round, url)
    ..status = status
    ..code = code
    ..ttfb = ttfb
    ..duration = duration
    ..bodySize = bodySize
    ..bodyBytes = bodyBytes
    ..speed = speed
    ..savedFile = savedFile
    ..error = error;

  List<String> toCsv() => [
    '$idx',
    '$round',
    url,
    status,
    code,
    ttfb,
    duration,
    bodySize,
    speed,
    savedFile,
    error,
  ];

  static const csvHeader = [
    '#',
    '轮次',
    'URL',
    '状态',
    '状态码',
    'TTFB',
    '耗时',
    '正文大小',
    '速度',
    '保存路径',
    '错误',
  ];
}

class ReuseConnInfo {
  ReuseConnInfo({
    required this.cid,
    required this.target,
    required this.status,
    required this.total,
    this.localPort,
    this.remoteEndpoint,
    this.dns = '-',
    this.tcp = '-',
    this.proxy = '-',
    this.tls = '-',
    this.done = 0,
    this.tx = '0B',
    this.rx = '0B',
    this.uptime = 0,
    this.idle = 0,
    this.error = '',
  });
  final int cid;
  final String target;
  final int? localPort;
  final String? remoteEndpoint;
  final String status;
  final String dns, tcp, proxy, tls;
  final int done, total;
  final String tx, rx;
  final double uptime, idle;
  final String error;
}

/// Sends multiple resource URLs sequentially over a single kept-alive TCP/TLS connection.
class ReuseRunner {
  ReuseRunner(
    this.urls,
    this.job,
    this.proxy,
    this.sink, {
    this.rounds = 1,
    this.holdForever = false,
    this.closeOnLast = false,
    this.bindRange,
    this.saveDir,
    this.noTls = false,
  });

  final List<String> urls;
  final HttpJob job;
  final ProxyConfig proxy;
  final EventSink sink;
  final int rounds;
  final bool holdForever;
  final bool closeOnLast;
  final (int, int)? bindRange;
  final String? saveDir;
  final bool noTls;

  TcpSession? session;
  final List<ReuseRowData> rows = [];
  bool running = false;
  bool _stop = false;
  Timer? _ticker;
  Map<String, Object?>? summary;
  final Completer<void> _done = Completer<void>();
  Future<void> get done => _done.future;

  int get totalRequests => urls.length * (rounds < 1 ? 1 : rounds);

  void start() {
    running = true;
    _run();
  }

  void cancel() {
    _stop = true;
    _ticker?.cancel();
    _ticker = null;
    session?.close();
  }

  void _emitRow(ReuseRowData r) {
    sink(Ev(session?.cid ?? 0, 'reuse_row', '', r.copy()));
  }

  void _emitConn(TcpSession s, String target, String status) {
    final st = s.stats;
    String f(String k) => st.containsKey(k) ? ms(st[k]!) : '-';
    final live = s.t0 > 0 ? s.passive() : (state: status, up: 0.0, idle: 0.0, open: false);
    sink(
      Ev(
        s.cid,
        'reuse_conn',
        '',
        ReuseConnInfo(
          cid: s.cid,
          target: target,
          localPort: s.localPort,
          remoteEndpoint: s.remoteEndpoint,
          status: status,
          dns: f('dns'),
          tcp: f('tcp'),
          proxy: f('proxy'),
          tls: f('tls'),
          done: s.ok,
          total: rows.length,
          tx: fmtSize(s.txBytes),
          rx: fmtSize(s.rxBytes),
          uptime: live.up,
          idle: live.idle,
          error: s.error ?? '',
        ),
      ),
    );
  }

  void _startTicker(TcpSession s, String target) {
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (s.state != 'established') return;
      final live = s.passive();
      _emitConn(s, target, live.state);
    });
  }

  Future<void> _run() async {
    final t0 = now();
    final safeRounds = rounds < 1 ? 1 : rounds;
    final plan = <({int round, String url, String host, int port, String scheme, String path})>[];
    final ttfbs = <double>[];
    var connStatus = '失败';
    TcpSession? s;
    var target = '';
    try {
      final resolved = resolveReuseUrls(urls);
      final parsed = [for (final u in resolved.urls) parseUrl(u)];
      target =
          '${resolved.scheme}://${resolved.host}:${resolved.port}';
      var idx = 0;
      for (var r = 1; r <= safeRounds; r++) {
        for (var j = 0; j < resolved.urls.length; j++) {
          idx++;
          final u = parsed[j];
          plan.add((
            round: r,
            url: resolved.urls[j],
            host: u.host,
            port: u.port,
            scheme: u.scheme,
            path: u.path,
          ));
          rows.add(ReuseRowData(idx, r, resolved.urls[j]));
        }
      }
      final seenNames = <String>{};
      var hasDuplicateNames = false;
      for (final item in plan) {
        final name = targetName(item.path).toLowerCase();
        if (!seenNames.add(name)) {
          hasDuplicateNames = true;
          break;
        }
      }
      s = TcpSession(
        resolved.host,
        resolved.port,
        proxy,
        sink,
        timeout: job.timeout,
        connectTimeout: job.connectTimeout,
        nodelay: job.nodelay,
        useTls: resolved.scheme == 'https' && !noTls,
        verbose: true,
        bindRange: bindRange,
        verifyCerts: job.verifyCerts,
      );
      session = s;
      if (saveDir != null) {
        s.setSave(saveDir, unique: hasDuplicateNames);
      }
      for (final row in rows) {
        _emitRow(row);
      }
      if (noTls && resolved.scheme == 'https') {
        s.emit('info', '不做 TLS 握手：TCP 握手后直接发送明文请求（$target）');
      }
      _emitConn(s, target, '连接中');
      _startTicker(s, target);
      if (!await s.connect()) {
        connStatus = _stop ? '已取消' : '失败';
        final why = _stop ? '已取消' : (s.error ?? '建连失败');
        for (final row in rows) {
          row
            ..status = _stop ? '已取消' : '失败'
            ..error = why;
          _emitRow(row);
        }
        return;
      }
      _emitConn(s, target, '已建立');

      ReuseRowData? activeRow;
      double activeStart = 0;
      s.onProgress = (sess) {
        final row = activeRow;
        if (row == null) return;
        final cur = sess.parser.cur;
        if (cur != null) {
          final el = now() - cur.tHead;
          row
            ..status = '接收中'
            ..code = cur.code > 0 ? '${cur.code}' : row.code
            ..ttfb = sess.lastTtfb != null ? ms(sess.lastTtfb!) : row.ttfb
            ..duration = ms(now() - activeStart)
            ..bodyBytes = cur.bodyLen
            ..bodySize = fmtSize(cur.bodyLen)
            ..speed = cur.bodyLen > 0 ? fmtSpeed(cur.bodyLen, el) : '-';
          _emitRow(row);
        }
        _emitConn(sess, target, '传输中');
      };

      var ok = 0;
      for (var i = 0; i < plan.length; i++) {
        final item = plan[i];
        final row = rows[i];
        final isLast = i == plan.length - 1;
        if (_stop) {
          for (var k = i; k < rows.length; k++) {
            rows[k]
              ..status = '已取消'
              ..error = '已取消';
            _emitRow(rows[k]);
          }
          break;
        }
        if (s.state != 'established') {
          const why = '对端已关闭连接，无法继续复用';
          s.emit('err', '请求 #${i + 1} (${item.path}) 无法发送: $why');
          s.error ??= '请求 #${i + 1} $why';
          row
            ..status = '失败'
            ..error = why;
          _emitRow(row);
          for (var k = i + 1; k < rows.length; k++) {
            rows[k]
              ..status = '跳过'
              ..error = '前置连接已断开';
            _emitRow(rows[k]);
          }
          break;
        }

        activeRow = row;
        activeStart = now();
        row.status = '发送中';
        _emitRow(row);
        _emitConn(s, target, '传输中');

        final keepAliveHeader =
            !isLast || !closeOnLast || holdForever || job.hold > 0;
        final parts = buildHttpRequest(
          job.method,
          item.host,
          item.port,
          item.path,
          extraHeaders: job.headers,
          keepAlive: keepAliveHeader,
          scheme: item.scheme,
          body: job.body,
        );
        s.expectResponse(job.method, item.path);
        var sent = true;
        if (job.splitSend) {
          const labels = ['TX 请求行', 'TX 请求头', 'TX 空行', 'TX Body'];
          for (var k = 0; k < parts.length; k++) {
            if (parts[k].isEmpty) continue;
            if (!await s.send(parts[k], label: '${labels[k]} #${i + 1}')) {
              sent = false;
              break;
            }
            if (job.splitDelay > 0) await _sleep(job.splitDelay, () => _stop);
          }
        } else {
          final all = [for (final p in parts) ...p];
          sent = await s.send(
            Uint8List.fromList(all),
            label: 'TX HTTP 请求 #${i + 1} ${item.path}',
          );
        }
        if (!sent) {
          final why = _stop ? '已取消' : '发送失败（连接已断开）';
          if (!_stop) s.error ??= '请求 #${i + 1} $why';
          row
            ..status = _stop ? '已取消' : '失败'
            ..duration = ms(now() - activeStart)
            ..error = why;
          _emitRow(row);
          for (var k = i + 1; k < rows.length; k++) {
            rows[k]
              ..status = _stop ? '已取消' : '跳过'
              ..error = _stop ? '已取消' : '前置连接已断开';
            _emitRow(rows[k]);
          }
          break;
        }

        final got = await s.waitResponses(i + 1, job.timeout);
        activeRow = null;
        if (got) {
          final resp = s.parser.done[i];
          final reqTtfb = s.lastTtfb;
          if (reqTtfb != null) ttfbs.add(reqTtfb);
          final dur = resp.tEnd - activeStart;
          final bodyDur = resp.tEnd - resp.tHead;
          ok++;
          s.ok = ok;
          row
            ..status = resp.saveFailed ? '保存失败' : '完成'
            ..code = '${resp.code}'
            ..ttfb = reqTtfb != null ? ms(reqTtfb) : '-'
            ..duration = ms(dur > 0 ? dur : 0)
            ..bodyBytes = resp.bodyLen
            ..bodySize = fmtSize(resp.bodyLen)
            ..speed = resp.bodyLen > 0
                ? fmtSpeed(resp.bodyLen, bodyDur > 0 ? bodyDur : dur)
                : '-'
            ..savedFile = resp.saveFailed ? '' : (resp.file ?? '')
            ..error = resp.saveFailed ? '写盘失败' : '';
          _emitRow(row);
          _emitConn(s, target, '已建立');
          final peerClose =
              (resp.headers['connection'] ?? '').toLowerCase().contains(
                'close',
              );
          if (peerClose && !isLast) {
            s.emit('info', '响应 #${i + 1} 返回 Connection: close，对端可能会关闭连接');
          }
        } else {
          final why = _stop
              ? '已取消'
              : (s.state != 'established'
                    ? '连接已断开'
                    : '${job.timeout}s 内未收到任何数据(回包超时)');
          if (!_stop) {
            s.emit('err', '请求 #${i + 1} (${item.path}) 未完成: $why');
            s.error ??= '请求 #${i + 1} $why';
          }
          row
            ..status = _stop ? '已取消' : '失败'
            ..duration = ms(now() - activeStart)
            ..error = why;
          _emitRow(row);
          for (var k = i + 1; k < rows.length; k++) {
            rows[k]
              ..status = _stop ? '已取消' : '跳过'
              ..error = _stop ? '已取消' : '前置请求未完成';
            _emitRow(rows[k]);
          }
          break;
        }

        if (job.interval > 0 && !isLast) {
          s.holding = true;
          _emitConn(s, target, '保持中');
          await _sleep(job.interval, () => _stop || s!.state != 'established');
          s.holding = false;
        }
      }

      activeRow = null;
      s.tRequestsDone = now();
      var peerClosed = false;
      final allOk = s.ok == plan.length;
      final hold = holdForever ? double.infinity : job.hold;
      if (s.state == 'established' && allOk && !_stop && hold > 0) {
        s.emit('info', hold.isFinite ? '保持连接 ${hold}s' : '保持连接，直到停止或对端关闭');
        s.holding = true;
        _emitConn(s, target, '保持中');
        await _sleep(hold, () => _stop || s!.state != 'established');
        s.holding = false;
        peerClosed = s.state == 'closed' && !_stop;
      }

      final want = plan.length;
      connStatus = peerClosed
          ? '对端断开'
          : (_stop && s.ok < want
                ? '已取消'
                : (s.ok == want
                      ? (s.saveErrors > 0 ? '保存失败' : '完成')
                      : (s.ok > 0 ? '部分' : '失败')));
    } catch (e) {
      connStatus = '失败';
      if (s != null) {
        s.error ??= '$e';
      }
      sink(Ev(s?.cid ?? 0, 'err', '连接复用测试异常: $e'));
    } finally {
      _ticker?.cancel();
      _ticker = null;
      if (s != null) {
        s.onProgress = null;
        if (s.state == 'established' || s.state == 'connecting') s.close();
        await s.flushFiles();
        if (s.saveErrors > 0 && connStatus == '完成') connStatus = '保存失败';
        _emitConn(s, target, connStatus);
      }
      summary = _summarize(now() - t0, s, ttfbs, target);
      running = false;
      sink(Ev(s?.cid ?? 0, 'done', summary!['text'] as String, summary));
      _done.complete();
    }
  }

  Map<String, Object?> _summarize(
    double wall,
    TcpSession? s,
    List<double> ttfbs,
    String target,
  ) {
    final total = rows.length;
    final ok = s?.ok ?? 0;
    final body = s?.bodyBytes ?? 0;
    final xfer = (s != null && s.t0 > 0 && s.tRequestsDone > 0)
        ? s.tRequestsDone - s.t0
        : wall;
    final tcp = s?.stats['tcp'];
    final tls = s?.stats['tls'];
    final prx = s?.stats['proxy'];
    final avgTtfb = ttfbs.isEmpty
        ? null
        : ttfbs.reduce((a, b) => a + b) / ttfbs.length;
    final saveErrors = s?.saveErrors ?? 0;
    final lines = [
      '连接复用完成：单条连接 (#${s?.cid ?? 0}) 发送 $ok/$total 个请求，总耗时 ${ms(wall)}',
      '    目标    : $target${s?.localPort != null ? ' (本地端口 ${s!.localPort} -> ${s.remoteEndpoint ?? '-'})' : ''}',
      '    TCP 握手: ${tcp != null ? ms(tcp) : '-'}${prx != null ? '，代理握手: ${ms(prx)}' : ''}${tls != null ? '，TLS 握手: ${ms(tls)}' : ''}',
      '    TTFB    : ${ttfbs.isEmpty ? '-' : ttfbs.map(ms).join(' / ')}${avgTtfb != null && ttfbs.length > 1 ? ' (avg=${ms(avgTtfb)})' : ''}',
      '    正文合计 ${fmtSize(body)}，整体吞吐 ${fmtSpeed(body, xfer)}'
          '${xfer < wall - 0.5 ? '（传输 ${ms(xfer)}，其余为 keep-alive 保持时间）' : ''}',
    ];
    if (saveErrors > 0) {
      lines.add('    保存失败 $saveErrors 次（HTTP 收包成功与写盘结果分别统计）');
    }
    if (s?.error != null) {
      lines.add('    错误: ${s!.error}');
    }
    return {
      'text': lines.join('\n'),
      'total': total,
      'ok': ok,
      'stopped': _stop,
      'saveErrors': saveErrors,
      'wall': wall,
      'body': body,
      'cid': s?.cid ?? 0,
      'localPort': s?.localPort,
      'tcp': tcp,
      'tls': tls,
      'short':
          '单连接 $ok/$total 成功，TCP=${tcp != null ? ms(tcp) : '-'}'
          '${tls != null ? '，TLS=${ms(tls)}' : ''}，正文 ${fmtSize(body)}，吞吐 ${fmtSpeed(body, xfer)}',
    };
  }
}
