// App state: settings, log buffer (batched UI updates), multi rows, current runner and step session.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../core/http.dart';
import '../core/instance.dart';
import '../core/platform.dart';
import '../core/proxy.dart';
import '../core/runner.dart';
import '../core/session.dart';
import '../core/url_history.dart';
import '../core/util.dart';
import '../core/win_dialog.dart';

/// Entries kept per log view (the 日志 page and each function page), chosen on the 日志 page.
const logKeepDefault = 5000;
const logKeepOptions = [1000, 2000, 5000, 10000, 20000, 50000];

/// Default and range for「载荷最多显示B」: bytes of each TX/RX payload kept and shown in the log.
const payloadKeepDefault = 4096, payloadKeepMin = 16, payloadKeepMax = 65536;
const httpMethods = ['GET', 'HEAD', 'POST', 'OPTIONS'];
const payloadHistoryMax = UrlHistoryStore.limit;

/// Former pre-filled URL; a saved copy of it is cleared once on load.
const oldDefaultUrl = 'http://64.83.22.144:1919/data/1.txt';

/// Former pre-filled TCP-step payload; a saved copy of it is cleared once on load.
const oldDefaultRaw =
    r'GET /data/2.txt HTTP/1.1\r\nHost: 64.83.22.144:1919\r\n\r\n';
const proxyModes = ['direct', 'socks5', 'http', 'system'];

// Typed reads from saved JSON: a missing or wrongly typed key keeps the default.
T _rd<T>(Map m, String k, T d) {
  final v = m[k];
  if (d is double && v is num) return v.toDouble() as T;
  if (d is int && v is num) return v.toInt() as T;
  return v is T ? v : d;
}

String _rdOf(Map m, String k, List<String> allowed, String d) {
  final v = m[k];
  return v is String && allowed.contains(v) ? v : d;
}

class Settings {
  /// Target URL saved by versions that had one shared URL on the 设置 page (null = none). Read once on load
  /// and copied into every page whose own URL is still empty.
  static String? legacyUrl(Map m) {
    final v = m['url'];
    if (v is! String || v.trim().isEmpty || v == oldDefaultUrl) return null;
    return v.trim();
  }

  /// reply wait: give up after this many seconds without any data; 0 = wait forever
  double timeout = 8;

  /// DNS / TCP handshake / proxy / TLS limit; 0 = no app limit (the OS gives up after its SYN retries)
  double connectTimeout = 8;
  bool nodelay = true;
  ProxyConfig proxy = ProxyConfig();
  bool bindOn = true;
  int bindLo = 40000, bindHi = 40999;
  bool saveOn = true;
  String saveDir = '';

  /// false = accept untrusted / expired / hostname-mismatched certificates (default).
  bool verifyCerts = false;
  (int, int)? get bindRange =>
      bindOn && 1024 <= bindLo && bindLo <= bindHi && bindHi <= 65535
      ? (bindLo, bindHi)
      : null;
  String? get savePath => saveOn && saveDir.isNotEmpty ? saveDir : null;

  Map<String, Object?> toJson() => {
    'timeout': timeout,
    'connectTimeout': connectTimeout,
    'nodelay': nodelay,
    'proxy': {
      'mode': proxy.mode,
      'host': proxy.host,
      'port': proxy.port,
      'user': proxy.user,
      'password': proxy.password,
      'remoteDns': proxy.remoteDns,
    },
    'bindOn': bindOn,
    'bindLo': bindLo,
    'bindHi': bindHi,
    'saveOn': saveOn,
    'saveDir': saveDir,
    'verifyCerts': verifyCerts,
  };

  void fromJson(Map m) {
    timeout = _rd(m, 'timeout', timeout);
    connectTimeout = _rd(m, 'connectTimeout', connectTimeout);
    nodelay = _rd(m, 'nodelay', nodelay);
    final p = m['proxy'];
    if (p is Map) {
      proxy.mode = _rdOf(p, 'mode', proxyModes, proxy.mode);
      proxy.host = _rd(p, 'host', proxy.host);
      proxy.port = _rd(p, 'port', proxy.port);
      proxy.user = _rd(p, 'user', proxy.user);
      proxy.password = _rd(p, 'password', proxy.password);
      proxy.remoteDns = _rd(p, 'remoteDns', proxy.remoteDns);
    }
    bindOn = _rd(m, 'bindOn', bindOn);
    bindLo = _rd(m, 'bindLo', bindLo);
    bindHi = _rd(m, 'bindHi', bindHi);
    saveOn = _rd(m, 'saveOn', saveOn);
    saveDir = _rd(m, 'saveDir', saveDir);
    verifyCerts = _rd(m, 'verifyCerts', verifyCerts);
  }
}

mixin RequestFields {
  String headers = '';

  /// Custom request body; escapes like \r \n \xNN are decoded before sending.
  String payload = '';
}

class HttpOpts with RequestFields {
  /// Single target. Older multi profiles also stored their default here.
  String url = '';
  String method = 'GET';
  bool keepAlive = true;
  int requests = 1;
  double interval = 0, hold = 0;
  bool split = false;
  double splitDelay = 0.2;
  HttpJob job(Settings s, {String? target}) => HttpJob(
    target ?? url.trim(),
    method: method.trim().toUpperCase().isEmpty
        ? 'GET'
        : method.trim().toUpperCase(),
    headers: headers,
    keepAlive: keepAlive,
    requestsPerConn: requests < 1 ? 1 : requests,
    interval: interval,
    hold: hold,
    timeout: s.timeout,
    connectTimeout: s.connectTimeout,
    nodelay: s.nodelay,
    splitSend: split,
    splitDelay: splitDelay,
    body: unescape(payload),
    verifyCerts: s.verifyCerts,
  );

  Map<String, Object?> toJson() => {
    'url': url,
    'method': method,
    'keepAlive': keepAlive,
    'requests': requests,
    'interval': interval,
    'hold': hold,
    'split': split,
    'splitDelay': splitDelay,
    'headers': headers,
    'payload': payload,
  };

  void fromJson(Map m) {
    url = _rd(m, 'url', url);
    if (url == oldDefaultUrl) url = '';
    method = _rdOf(m, 'method', httpMethods, method);
    keepAlive = _rd(m, 'keepAlive', keepAlive);
    requests = _rd(m, 'requests', requests);
    interval = _rd(m, 'interval', interval);
    hold = _rd(m, 'hold', hold);
    split = _rd(m, 'split', split);
    splitDelay = _rd(m, 'splitDelay', splitDelay);
    headers = _rd(m, 'headers', headers);
    payload = _rd(m, 'payload', payload);
  }
}

/// Which page produced a log entry. The 日志 page shows every entry; each function page shows only its own.
enum LogSrc { single, multi, reuse, step }

class ReuseOpts with RequestFields {
  /// Multiple resource URLs to send sequentially over a single kept-alive TCP/TLS connection.
  final List<String> urls = ['', ''];
  String method = 'GET';
  int rounds = 1;
  double interval = 0, hold = 0;
  bool holdForever = false;
  bool closeOnLast = false;
  bool split = false;
  double splitDelay = 0.2;
  bool noTls = false;

  String urlAt(int i) => i >= 0 && i < urls.length ? urls[i] : '';

  void setUrl(int i, String v) {
    if (i < 0) return;
    while (urls.length <= i) {
      urls.add('');
    }
    urls[i] = v.trim();
  }

  void addUrl([String v = '']) => urls.add(v.trim());

  void removeUrl(int i) {
    if (i < 0 || i >= urls.length) return;
    urls.removeAt(i);
    if (urls.isEmpty) urls.add('');
  }

  void moveUrl(int i, int delta) {
    final j = i + delta;
    if (i < 0 || i >= urls.length || j < 0 || j >= urls.length) return;
    final tmp = urls[i];
    urls[i] = urls[j];
    urls[j] = tmp;
  }

  void clearUrls() {
    urls
      ..clear()
      ..addAll(['', '']);
  }

  /// Replaces or appends URLs from multiline text (ignoring blank lines).
  void setUrlsFromText(String text, {bool append = false}) {
    final lines = const LineSplitter()
        .convert(text)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(500)
        .toList();
    if (lines.isEmpty) return;
    if (append) {
      final existing = nonEmptyUrls();
      urls
        ..clear()
        ..addAll(existing)
        ..addAll(lines);
    } else {
      urls
        ..clear()
        ..addAll(lines);
    }
    if (urls.length < 2) urls.add('');
  }

  List<String> nonEmptyUrls() => [
    for (final u in urls)
      if (u.trim().isNotEmpty) u.trim(),
  ];

  List<String> _trimmedUrls() {
    var n = urls.length;
    while (n > 0 && urls[n - 1].trim().isEmpty) {
      n--;
    }
    return [for (var i = 0; i < n; i++) urls[i].trim()];
  }

  HttpJob job(Settings s, String firstUrl, int totalRequests) => HttpJob(
    firstUrl,
    method: method.trim().toUpperCase().isEmpty
        ? 'GET'
        : method.trim().toUpperCase(),
    headers: headers,
    keepAlive: !closeOnLast || holdForever || hold > 0,
    requestsPerConn: totalRequests < 1 ? 1 : totalRequests,
    interval: interval,
    hold: hold,
    timeout: s.timeout,
    connectTimeout: s.connectTimeout,
    nodelay: s.nodelay,
    splitSend: split,
    splitDelay: splitDelay,
    body: unescape(payload),
    verifyCerts: s.verifyCerts,
  );

  Map<String, Object?> toJson() => {
    'urls': _trimmedUrls(),
    'method': method,
    'rounds': rounds,
    'interval': interval,
    'hold': hold,
    'holdForever': holdForever,
    'closeOnLast': closeOnLast,
    'split': split,
    'splitDelay': splitDelay,
    'headers': headers,
    'payload': payload,
    'noTls': noTls,
  };

  void fromJson(Map m) {
    final u = m['urls'];
    if (u is List) {
      final loaded = u
          .take(500)
          .map((x) => x is String ? x.trim() : '')
          .toList();
      urls
        ..clear()
        ..addAll(loaded);
      while (urls.length < 2) {
        urls.add('');
      }
    }
    method = _rdOf(m, 'method', httpMethods, method);
    rounds = _rd(m, 'rounds', rounds).clamp(1, 1000);
    interval = _rd(m, 'interval', interval);
    hold = _rd(m, 'hold', hold);
    holdForever = _rd(m, 'holdForever', holdForever);
    closeOnLast = _rd(m, 'closeOnLast', closeOnLast);
    split = _rd(m, 'split', split);
    splitDelay = _rd(m, 'splitDelay', splitDelay);
    headers = _rd(m, 'headers', headers);
    payload = _rd(m, 'payload', payload);
    noTls = _rd(m, 'noTls', noTls);
  }
}

class LogItem {
  LogItem(this.e, this.payload, [int? fullLen, this.src])
    : fullLen = fullLen ?? payload?.length ?? 0;
  final Ev e;

  /// null = not from a function page (only on the 日志 page).
  final LogSrc? src;

  /// The first [payloadMax] bytes only, so the log's memory stays bounded.
  final Uint8List? payload;

  /// Size of the whole payload, to show how much was cut off.
  final int fullLen;
}

class StepOpts {
  /// Target URL of the 分阶段 page.
  String url = '';
  String method = 'GET';
  bool keepAlive = true;
  String sni = '', alpn = 'http/1.1';

  /// null = follow the global setting; bool = an explicit override for this page.
  bool? verify;
  bool fragHello = false;
  int chunk = 5;
  double chunkDelay = 0.3;
  String raw = '';
  bool rawBypassTls = false;
  String headers = '';

  Map<String, Object?> toJson() => {
    'url': url,
    'method': method,
    'keepAlive': keepAlive,
    'sni': sni,
    'alpn': alpn,
    'verify': verify,
    'fragHello': fragHello,
    'chunk': chunk,
    'chunkDelay': chunkDelay,
    'raw': raw,
    'rawBypassTls': rawBypassTls,
    'headers': headers,
  };

  void fromJson(Map m) {
    url = _rd(m, 'url', url);
    if (url == oldDefaultUrl) url = '';
    method = _rdOf(m, 'method', httpMethods, method);
    keepAlive = _rd(m, 'keepAlive', keepAlive);
    sni = _rd(m, 'sni', sni);
    alpn = _rd(m, 'alpn', alpn);
    verify = m['verify'] is bool ? m['verify'] as bool : null;
    fragHello = _rd(m, 'fragHello', fragHello);
    chunk = _rd(m, 'chunk', chunk);
    chunkDelay = _rd(m, 'chunkDelay', chunkDelay);
    raw = _rd(m, 'raw', raw);
    if (raw == oldDefaultRaw) raw = ''; // drop the old built-in example
    rawBypassTls = _rd(m, 'rawBypassTls', rawBypassTls);
    headers = _rd(m, 'headers', headers);
  }
}

class AppState {
  /// [settingsDir] is a test seam: it pins settings.json to that directory and skips the
  /// platform calls that only make sense on a real device.
  AppState({
    String? settingsDir,
    String? historyDir,
    this.instanceLauncher,
    DesktopInstance? desktopInstance,
  }) : desktopInstance = desktopInstance ?? DesktopInstance.current {
    // A test profile alone stays sandboxed. A supplied desktop executable
    // exercises the same portable-directory resolution as the real app.
    final sandbox =
        settingsDir != null && desktopInstance == null && historyDir == null;
    _historyJobs = _loadHistory(
      historyDir ?? (sandbox ? settingsDir : null),
      watch: !sandbox,
    );
    if (settingsDir != null) {
      usePrefsFile(settingsDir);
      settings.saveDir = settingsDir;
    } else {
      Native.defaultSaveDir().then(
        (d) {
          if (_disposed) return;
          if (settings.saveDir.isEmpty) settings.saveDir = d;
          _notifyStatus();
        },
        onError: (Object e, StackTrace st) {
          note('无法读取默认保存目录: $e');
        },
      );
    }
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _flush();
      if (++_ticks % 10 == 0 && !_exiting) {
        savePrefs();
        // File events are the fast path. Recover from dropped events or
        // unsupported directory watches without continually reading payloads.
        if (_watcher != null && _ticks % 50 == 0) {
          unawaited(refreshHistory());
        }
      }
    });
  }

  final NamedInstanceLauncher? instanceLauncher;
  final DesktopInstance desktopInstance;
  bool launchingInstance = false;
  int _nextInstance = 2;
  String _inheritedOutputRoot = '';
  String _initialInstanceDir = '';

  String get instanceOutputRoot {
    if (_inheritedOutputRoot.isNotEmpty) return _inheritedOutputRoot;
    final base = settings.saveDir.trim();
    return base.isEmpty
        ? ''
        : '${Directory(base).absolute.path}${Platform.pathSeparator}多开';
  }

  Future<void> openOutputFolder([String? path]) async {
    try {
      final dir = path ?? settings.saveDir.trim();
      if (dir.isEmpty) return toast('请先在设置中填写保存目录');
      final folder = await Directory(dir).absolute.create(recursive: true);
      await Process.run('explorer.exe', [folder.path]);
    } catch (e) {
      toast('无法打开保存目录：$e');
    }
  }

  bool get supportsNamedInstances => Platform.isWindows;
  String get suggestedInstanceName {
    final name = desktopInstance.isolated
        ? desktopInstance.processName.substring(
            0,
            desktopInstance.processName.length - 4,
          )
        : 'nettest';
    final stem = name.length > 48 ? name.substring(0, 48) : name;
    return '${stem}_$_nextInstance';
  }

  final settings = Settings();
  final single = HttpOpts();
  final multi = HttpOpts();
  final reuse = ReuseOpts();
  final step = StepOpts();
  static const maxConnections = 5000;
  int mCount = 2, mConc = 10;
  double mStagger = 0;
  bool mVerbose = false;

  /// Multi mode: send the request in plain text right after the TCP handshake (no TLS, even for https).
  bool mNoTls = false;

  /// Same option for the single-connection page.
  bool sNoTls = false;

  /// Shrinking the count temporarily hides the tail, so editing the number
  /// digit by digit does not destroy the rest of the list.
  final List<String> mUrls = [];

  String mUrlAt(int i) => i < mUrls.length ? mUrls[i] : '';

  void setMUrl(int i, String v) {
    while (mUrls.length <= i) {
      mUrls.add('');
    }
    mUrls[i] = v.trim();
  }

  void addMultiRow() {
    if (mCount >= maxConnections) return;
    if (mCount < mUrls.length) {
      mUrls.insert(mCount, '');
      if (mUrls.length > maxConnections) mUrls.removeLast();
    }
    mCount++;
  }

  void removeMultiRow(int index) {
    if (mCount <= 1 || index < 0 || index >= mCount) return;
    if (index < mUrls.length) mUrls.removeAt(index);
    mCount--;
  }

  List<String> effectiveMultiUrls() => List.generate(mCount, mUrlAt);

  void replaceMultiUrls(List<String> urls) {
    if (urls.isEmpty || urls.length > maxConnections) {
      throw const FormatException('连接总数应为 1～5000');
    }
    mUrls
      ..clear()
      ..addAll(urls.map((s) => s.trim()));
    mCount = mUrls.length;
  }

  ({int index, String message})? multiIssue(List<String> urls) {
    final checked = <String>{};
    for (var i = 0; i < urls.length; i++) {
      if (!checked.add(urls[i])) continue;
      try {
        parseUrl(urls[i]);
      } on FormatException catch (e) {
        return (index: i, message: '连接 #${i + 1}：${e.message}');
      }
    }
    return null;
  }

  /// Loads the last-used settings before the first frame (form fields read their value only once),
  /// and saves them again whenever the app leaves the foreground.
  static Future<AppState> create() async {
    final st = AppState();
    await st.loadPrefs();
    st._life = AppLifecycleListener(
      onStateChange: (s) {
        if (s == AppLifecycleState.resumed) {
          unawaited(st.refreshHistory());
        } else {
          st.savePrefs();
        }
      },
      // Windows: closing the window ends the process without any lifecycle change, so save here
      // (the window close goes through this exit request).
      onExitRequested: () async {
        await st.prepareExit();
        return AppExitResponse.exit;
      },
    );
    // Runtime copies of instances closed since the last start (in background).
    unawaited(st.cleanInstances());
    return st;
  }

  int _ticks = 0;
  AppLifecycleListener? _life;
  File? _prefsFile;

  /// Set by [usePrefsFile] in tests, before the asynchronous default path is resolved.
  String? _prefsPathOverride;
  String? _savedPrefs;

  // Keep the original fields if an upgrade cannot write beside the EXE.
  Map<String, Object?>? _pendingMigration;

  /// Everything the user can set on the pages, persisted as settings.json in the app documents dir.
  Map<String, Object?> prefs() => {
    'version': 2,
    if (supportsNamedInstances && _pendingMigration == null)
      'portableHistory': true,
    ...?_pendingMigration,
    if (!supportsNamedInstances) 'clearHistoryOnExit': clearHistoryOnExit,
    if (_inheritedOutputRoot.isNotEmpty)
      'instanceOutputRoot': _inheritedOutputRoot,
    'settings': settings.toJson(),
    'single': single.toJson(),
    'multi': multi.toJson(),
    'reuse': reuse.toJson(),
    'step': step.toJson(),
    'mCount': mCount,
    'mConc': mConc,
    'mStagger': mStagger,
    'mVerbose': mVerbose,
    'mNoTls': mNoTls,
    'sNoTls': sNoTls,
    'mSameUrl': false, // Older clients should also read the explicit rows.
    'mUrls': _trimmedUrls(),
    'showHex': showHex,
    'showPayload': showPayload,
    'autoscroll': autoscroll,
    'payloadMax': payloadMax,
    'logKeep': logKeep,
    'layout': layout,
    'collapsed': collapsedPanels.toList()..sort(),
    if (!supportsNamedInstances) 'payloadHistory': payloadHistory,
  };

  void applyPrefs(Map m) {
    Map sub(String k) => m[k] is Map ? m[k] as Map : const {};
    settings.fromJson(sub('settings'));
    if (!supportsNamedInstances) {
      _clearHistoryOnExit = _rd(m, 'clearHistoryOnExit', true);
    }
    if (desktopInstance.isolated) {
      _inheritedOutputRoot = _rd(m, 'instanceOutputRoot', '');
      _initialInstanceDir = settings.saveDir;
    }
    final legacy = Settings.legacyUrl(sub('settings'));
    single.fromJson(sub('single'));
    multi.fromJson(sub('multi'));
    reuse.fromJson(sub('reuse'));
    step.fromJson(sub('step'));
    // Old versions persisted an implicit false even when no override was chosen.
    if (_rd(m, 'version', 1) < 2 && step.verify == false) step.verify = null;
    if (legacy != null) {
      for (final o in [single, multi]) {
        if (o.url.isEmpty) o.url = legacy;
      }
      if (step.url.isEmpty) step.url = legacy;
    }
    mCount = _rd(m, 'mCount', mCount).clamp(1, maxConnections);
    mConc = _rd(m, 'mConc', mConc).clamp(1, 1000);
    mStagger = _rd(m, 'mStagger', mStagger);
    mVerbose = _rd(m, 'mVerbose', mVerbose);
    mNoTls = _rd(m, 'mNoTls', mNoTls);
    sNoTls = _rd(m, 'sNoTls', sNoTls);
    // Materialize the old single target / blank fallback once. A blank edited
    // afterwards must never silently send a request to a hidden address.
    final target = multi.url.trim();
    final same = _rd(m, 'mSameUrl', target.isNotEmpty);
    final mu = m['mUrls'];
    mUrls.clear();
    if (mu is List) {
      mUrls.addAll(
        mu.take(maxConnections).map((x) => x is String ? x.trim() : ''),
      );
    }
    for (var i = 0; i < mCount; i++) {
      if (same || mUrlAt(i).isEmpty) setMUrl(i, target);
    }
    multi.url = '';
    showHex = _rd(m, 'showHex', showHex);
    showPayload = _rd(m, 'showPayload', showPayload);
    autoscroll = _rd(m, 'autoscroll', autoscroll);
    payloadMax = _rd(
      m,
      'payloadMax',
      payloadMax,
    ).clamp(payloadKeepMin, payloadKeepMax);
    final keep = _rd(m, 'logKeep', logKeep);
    logKeep = logKeepOptions.contains(keep) ? keep : logKeepDefault;
    final lay = m['layout'];
    if (lay is Map) {
      layout.clear();
      for (final e in lay.entries) {
        final v = e.value;
        if (e.key is String && v is num && v >= 0 && v <= 1) {
          layout[e.key as String] = v.toDouble();
        }
      }
    }
    final col = m['collapsed'];
    if (col is List) {
      collapsedPanels
        ..clear()
        ..addAll(col.whereType<String>());
    }
    final h = m['payloadHistory'];
    if (!supportsNamedInstances && h is List) {
      payloadHistory
        ..clear()
        ..addAll(
          h
              .whereType<String>()
              .where((x) => x.trim().isNotEmpty)
              .take(payloadHistoryMax),
        );
    }
  }

  /// [mUrls] without trailing blanks, so the saved file stays small.
  List<String> _trimmedUrls() {
    var n = mUrls.length;
    while (n > 0 && mUrls[n - 1].isEmpty) {
      n--;
    }
    return mUrls.sublist(0, n);
  }

  Future<void> loadPrefs() async {
    Map previous = const {};
    try {
      final base = _prefsPathOverride ?? await Native.dataDir();
      _prefsFile = File('$base${Platform.pathSeparator}settings.json');
      if (_prefsFile!.existsSync()) {
        final v = jsonDecode(await _prefsFile!.readAsString());
        if (v is Map) {
          previous = v;
          applyPrefs(v);
        }
      }
    } catch (_) {} // unreadable or corrupt file: start with defaults
    // A window can be constructed before another one finishes saving. Take
    // the current disk snapshot again when the profile is actually loaded.
    await refreshHistory();
    _savedPrefs = jsonEncode(prefs());
    if (supportsNamedInstances &&
        !desktopInstance.isolated &&
        _prefsFile != null &&
        previous['portableHistory'] != true) {
      await _migrateHistory(previous);
    }
    _notifyStatus();
  }

  /// Upgrade only the main profile. The portable files, including an empty
  /// list after clearing, always take precedence over legacy AppData values.
  Future<void> _migrateHistory(Map previous) async {
    final legacy = UrlHistoryStore(_prefsFile!.parent.path);
    final oldPayloads = previous['payloadHistory'];
    final oldFlag = previous['clearHistoryOnExit'];
    final importUrls =
        legacy.file.absolute.path.toLowerCase() !=
            _historyStore.file.absolute.path.toLowerCase() &&
        legacy.file.existsSync();
    if (!importUrls && oldPayloads is! List && oldFlag is! bool) return;
    _pendingMigration = {
      if (oldPayloads is List) 'payloadHistory': oldPayloads,
      if (oldFlag is bool) 'clearHistoryOnExit': oldFlag,
    };
    await _historyJob(() async {
      if (importUrls && !_historyStore.file.existsSync()) {
        _publishHistory(await _historyStore.seed(await legacy.read()));
      }
      if (oldPayloads is List && oldPayloads.isNotEmpty) {
        _publishHistory(
          await _payloadStore.seed(oldPayloads.whereType<String>().toList()),
          payload: true,
        );
      }
      if (oldFlag is bool) {
        _applyExitPolicy(await _settingsStore.save(oldFlag, seed: true));
      }
      _pendingMigration = null;
      _savedPrefs = null;
      savePrefs();
    });
  }

  /// Redirects settings.json to [dir] so a test can exercise the real file without platform channels.
  @visibleForTesting
  void usePrefsFile(String dir) {
    _prefsPathOverride = dir;
    _prefsFile = File('$dir${Platform.pathSeparator}settings.json');
  }

  /// Writes settings.json if anything changed since the last write (temp file + rename, so a kill mid-write
  /// never leaves a truncated file).
  void savePrefs() {
    final f = _prefsFile;
    if (f == null) return;
    final txt = jsonEncode(prefs());
    if (txt == _savedPrefs) return;
    try {
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(txt, flush: true);
      tmp.renameSync(f.path);
      _savedPrefs = txt;
    } catch (_) {}
  }

  // Independent forms; only suggestions and the history policy are shared.
  final List<String> history = [], payloadHistory = [];
  final historyVersion = ValueNotifier(0);
  late final UrlHistoryStore _historyStore, _payloadStore;
  late final HistorySettingsStore _settingsStore;
  late Future<void> _historyJobs;
  HistoryWatcher? _watcher;
  bool _exiting = false, _clearHistoryOnExit = true;
  String? _historyError;
  String? get historyError => _historyError;
  String? _historyDirectory;
  String? get historyDirectory => _historyDirectory;
  Future<void>? _exitJob;

  bool get clearHistoryOnExit => _clearHistoryOnExit;
  set clearHistoryOnExit(bool enabled) {
    if (_disposed || _exiting) return;
    _applyExitPolicy(enabled);
    if (supportsNamedInstances) {
      unawaited(
        _historyJob(() async {
          _applyExitPolicy(await _settingsStore.save(enabled));
        }),
      );
    }
  }

  void _applyExitPolicy(bool enabled) {
    if (_clearHistoryOnExit == enabled) return;
    _clearHistoryOnExit = enabled;
    _notifyStatus();
  }

  Future<void> _loadHistory(String? directory, {required bool watch}) async {
    try {
      final base =
          directory ??
          (supportsNamedInstances
              ? desktopInstance.historyDirectory
              : await Native.applicationDataDir());
      _historyDirectory = base;
      _historyStore = UrlHistoryStore(base);
      if (supportsNamedInstances) {
        _payloadStore = UrlHistoryStore.payload(base);
        _settingsStore = HistorySettingsStore(base);
        if (watch && !_disposed) {
          _watcher = HistoryWatcher(
            Directory(base),
            () => unawaited(refreshHistory()),
          );
        }
      }
      if (_historyStore.file.existsSync() ||
          (supportsNamedInstances &&
              (_payloadStore.file.existsSync() ||
                  _settingsStore.file.existsSync()))) {
        await _readHistory();
      }
    } catch (e) {
      _reportHistoryError(e);
    }
  }

  Future<void> _readHistory() async {
    _publishHistory(await _historyStore.read());
    if (supportsNamedInstances) {
      _publishHistory(await _payloadStore.read(), payload: true);
      _applyExitPolicy(await _settingsStore.read());
    }
  }

  void _publishHistory(List<String> next, {bool payload = false}) {
    final target = payload ? payloadHistory : history;
    if (_disposed || listEquals(target, next)) return;
    target
      ..clear()
      ..addAll(next);
    historyVersion.value++;
    _notifyStatus();
  }

  void _reportHistoryError(Object error) {
    if (_disposed || _historyError == error.toString()) return;
    _historyError = error.toString();
    note('历史同步失败：$error');
    _notifyStatus();
  }

  Future<void> _historyJob(
    Future<void> Function() operation, {
    bool readOnly = false,
  }) {
    _historyJobs = _historyJobs.then((_) async {
      if (historyDirectory == null) return;
      try {
        await operation();
        if (!readOnly && _historyError != null && _pendingMigration == null) {
          _historyError = null;
          _notifyStatus();
        }
      } catch (e) {
        _reportHistoryError(e);
      }
    });
    return _historyJobs;
  }

  Future<void> refreshHistory() {
    if (_disposed || _exiting) return _historyJobs;
    return _historyJob(_readHistory, readOnly: true);
  }

  Future<void> rememberUrl(String url) => rememberUrls([url]);

  Future<void> rememberUrls(Iterable<String> urls) {
    final entries = urls
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty)
        .toList();
    if (_disposed || _exiting || entries.isEmpty) return _historyJobs;
    return _historyJob(
      () async => _publishHistory(await _historyStore.update(entries)),
    );
  }

  Future<void> rememberPayload(String text) {
    if (_disposed || _exiting || text.trim().isEmpty) return _historyJobs;
    if (!supportsNamedInstances) {
      _publishHistory(
        {text, ...payloadHistory}.take(payloadHistoryMax).toList(),
        payload: true,
      );
      return _historyJobs;
    }
    return _historyJob(
      () async =>
          _publishHistory(await _payloadStore.update([text]), payload: true),
    );
  }

  Future<void> clearPayloadHistory() {
    if (_disposed || _exiting) return _historyJobs;
    if (!supportsNamedInstances) {
      _publishHistory([], payload: true);
      return _historyJobs;
    }
    return _historyJob(
      () async => _publishHistory(
        await _payloadStore.update([], clear: true),
        payload: true,
      ),
    );
  }

  Future<void> flushHistory() => _historyJobs;

  Future<void> clearHistory() {
    if (_disposed || _exiting) return _historyJobs;
    return _historyJob(
      () async => _publishHistory(await _historyStore.update([], clear: true)),
    );
  }

  Future<void> prepareExit() => _exitJob ??= _finishExit();

  Future<void> _finishExit() async {
    _exiting = true;
    await _watcher?.dispose();
    savePrefs();
    await flushHistory();
    if (supportsNamedInstances && !desktopInstance.isolated) {
      // A different window may have changed the policy just before exit.
      await _historyJob(() async {
        _applyExitPolicy(await _settingsStore.read());
        if (clearHistoryOnExit && _historyStore.file.existsSync()) {
          _publishHistory(await _historyStore.update([], clear: true));
        }
      });
      await cleanInstances();
    }
  }

  final logs = <LogItem>[];
  final logVersion = ValueNotifier(0);
  final rowsVersion = ValueNotifier(0);
  final reuseRowsVersion = ValueNotifier(0);
  final status = ValueNotifier(0); // running state, summary, step state
  final singleResult = ValueNotifier<RowData?>(null);
  final rows = <int, RowData>{};
  final reuseRows = <int, ReuseRowData>{};
  ReuseConnInfo? reuseConn;
  bool showHex = false, showPayload = true, autoscroll = true;
  int payloadMax = payloadKeepDefault;

  /// Entries kept in each log view; one of [logKeepOptions].
  int logKeep = logKeepDefault;
  int totalLogs = 0;

  /// Per-page fractions for the options height, list/log split and column
  /// width. `<page>.columns` chooses stacked (0) or side-by-side (1).
  final Map<String, double> layout = {};

  /// Pages whose options panel is collapsed to a one-line summary.
  final Set<String> collapsedPanels = {};

  void setLayout(String key, double share) {
    layout[key] = (share.clamp(0.0, 1.0) * 1000).roundToDouble() / 1000;
  }

  void resetLayout(String key) => layout.remove(key);

  void setPanelCollapsed(String page, bool collapsed) {
    if (collapsed) {
      collapsedPanels.add(page);
    } else {
      collapsedPanels.remove(page);
    }
  }

  /// 单连接, 多连接 and 连接复用 run independently: each page has its own runner, busy state and 停止.
  MultiRunner? singleRunner, multiRunner;
  ReuseRunner? reuseRunner;

  /// Connection URL of the current 分阶段 session (steps ②–⑥ use it, not whatever the box says now).
  String stepUrl = '';
  TcpSession? stepSess;
  Map<String, Object?>? lastSummary;
  Map<String, Object?>? lastReuseSummary;
  String? lastNote;

  final List<LogItem> _pending = [];
  bool _disposed = false;
  bool _singleStarting = false, _multiStarting = false, _reuseStarting = false;
  bool _stepStarting = false, _stepOperating = false;
  int _singleEpoch = 0, _multiEpoch = 0, _reuseEpoch = 0, _stepEpoch = 0;
  late final Timer _timer;
  final messenger = GlobalKey<ScaffoldMessengerState>();

  bool get singleBusy => _singleStarting || (singleRunner?.running ?? false);
  bool get multiBusy => _multiStarting || (multiRunner?.running ?? false);
  bool get reuseBusy => _reuseStarting || (reuseRunner?.running ?? false);
  bool get stepBusy => _stepStarting || _stepOperating;
  bool get stepVerify => step.verify ?? settings.verifyCerts;

  /// Anything running (app-bar spinner).
  bool get busy => singleBusy || multiBusy || reuseBusy || stepBusy;

  void _notifyStatus() {
    if (!_disposed) status.value++;
  }

  void _enqueue(Ev e, LogSrc? src) {
    if (_disposed) return;
    final data = e.data;
    if (data is Uint8List) {
      final keep = payloadMax.clamp(payloadKeepMin, payloadKeepMax);
      final payload = e.kind == 'tx' || e.kind == 'rx'
          ? Uint8List.fromList(
              data.length > keep ? Uint8List.sublistView(data, 0, keep) : data,
            )
          : null;
      _pending.add(LogItem(Ev.metadata(e), payload, data.length, src));
    } else {
      _pending.add(LogItem(e, null, null, src));
    }
  }

  void sink(Ev e) => _enqueue(e, null);
  EventSink sinkFor(LogSrc src) =>
      (e) => _enqueue(e, src);
  void note(String msg, [LogSrc? src]) => _enqueue(Ev(0, 'info', msg), src);

  /// Entries of one function page (same objects as in [logs], capped separately so a busy page
  /// cannot push another page's history out).
  final Map<LogSrc, List<LogItem>> pageLogs = {
    for (final s in LogSrc.values) s: <LogItem>[],
  };

  List<LogItem> logsFor(LogSrc? src) => src == null ? logs : pageLogs[src]!;

  void toast(String msg) => messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
    );

  void _flush() {
    if (_pending.isEmpty) return;
    final batch = List<LogItem>.of(_pending);
    _pending.clear();
    var logged = false,
        rowsChanged = false,
        reuseRowsChanged = false,
        statusChanged = false;
    for (final item in batch) {
      final e = item.e, src = item.src;
      if (e.kind == 'row') {
        if (src == LogSrc.single) {
          singleResult.value = e.data as RowData;
          continue;
        }
        if (src != LogSrc.multi) continue;
        final r = e.data as RowData;
        rows[r.idx] = r;
        rowsChanged = true;
        continue;
      }
      if (e.kind == 'reuse_row') {
        if (src != LogSrc.reuse) continue;
        final r = e.data as ReuseRowData;
        reuseRows[r.idx] = r;
        reuseRowsChanged = true;
        continue;
      }
      if (e.kind == 'reuse_conn') {
        if (src != LogSrc.reuse) continue;
        reuseConn = e.data as ReuseConnInfo;
        reuseRowsChanged = true;
        statusChanged = true;
        continue;
      }
      if (e.kind == 'done' && src == LogSrc.multi) {
        lastSummary = e.data as Map<String, Object?>;
        statusChanged = true;
      }
      if (e.kind == 'done' && src == LogSrc.reuse) {
        lastReuseSummary = e.data as Map<String, Object?>;
        statusChanged = true;
      }
      if (e.kind == 'state' || e.kind == 'close') statusChanged = true;
      logs.add(item);
      if (src != null) pageLogs[src]!.add(item);
      totalLogs++;
      logged = true;
    }
    _trimLogs();
    if (logged) logVersion.value++;
    if (rowsChanged) rowsVersion.value++;
    if (reuseRowsChanged) reuseRowsVersion.value++;
    if (statusChanged) status.value++;
  }

  void _trimLogs() {
    for (final l in [logs, ...pageLogs.values]) {
      if (l.length > logKeep) l.removeRange(0, l.length - logKeep);
    }
  }

  /// Changes how many entries each log view keeps; a smaller value drops the oldest at once.
  void setLogKeep(int keep) {
    if (!logKeepOptions.contains(keep) || keep == logKeep) return;
    logKeep = keep;
    _trimLogs();
    logVersion.value++;
    _notifyStatus();
  }

  /// Start a genuinely differently named executable, not a renamed window.
  Future<InstanceLaunchResult> launchNamedInstance(
    String name, {
    bool copySettings = true,
  }) async {
    if (_disposed) throw StateError('当前窗口已关闭');
    if (!supportsNamedInstances) {
      throw UnsupportedError('自定义进程名多开目前仅支持 Windows');
    }
    if (launchingInstance) throw StateError('正在准备新实例，请稍候');
    final filename = instanceExecutableName(name);
    final root = instanceOutputRoot;
    if (root.isEmpty) throw const FormatException('请先在设置中填写保存目录');
    final snapshot = copySettings ? prefs() : null;
    launchingInstance = true;
    _notifyStatus();
    try {
      final launcher = await _launcher();
      final result = await launcher.launch(
        filename,
        preferences: snapshot,
        outputRoot: root,
      );
      _nextInstance++;
      note(
        '已启动多开进程 ${result.processName}（PID ${result.processId}）\n'
        '测试结果：${result.outputDirectory}\n临时配置：${result.profileDirectory}',
      );
      toast('已启动 ${result.processName}（PID ${result.processId}）');
      return result;
    } catch (e) {
      _enqueue(Ev(0, 'err', '多开启动失败: $e'), null);
      rethrow;
    } finally {
      launchingInstance = false;
      _notifyStatus();
    }
  }

  NamedInstanceLauncher? _defaultLauncher;
  Future<NamedInstanceLauncher> _launcher() async =>
      instanceLauncher ??
      (_defaultLauncher ??= NamedInstanceLauncher(
        storageRoot: Directory(
          '${await Native.applicationDataDir()}${Platform.pathSeparator}instances',
        ),
      ));

  /// Folder holding every named instance (for 打开目录).
  Future<String> instancesDir() async => (await _launcher()).storageRoot.path;

  /// Latest scan of the instance folder (null until the first one finishes).
  InstanceCleanup? instanceStorage;
  bool cleaningInstances = false;

  /// Removed by this window so far.
  int instancesRemoved = 0, instanceBytesFreed = 0;
  Future<void> _instanceJobs = Future<void>.value();

  /// Deletes the runtime copies of closed instances (running ones are never
  /// touched). Download files are kept unless [deleteDownloads] is set.
  /// Runs one at a time; never throws.
  Future<InstanceCleanup?> cleanInstances({bool deleteDownloads = false}) {
    if (_disposed || !supportsNamedInstances) {
      return Future<InstanceCleanup?>.value();
    }
    final job = _instanceJobs.then((_) async {
      if (_disposed) return null;
      cleaningInstances = true;
      _notifyStatus();
      try {
        final r = await (await _launcher()).cleanClosedInstances(
          deleteDownloads: deleteDownloads,
        );
        if (_disposed) return r;
        instanceStorage = r;
        instancesRemoved += r.removed;
        instanceBytesFreed += r.freedBytes;
        if (r.removed > 0 || r.deletedFiles > 0) {
          note(
            '已清理 ${r.removed} 个已关闭的多开实例，释放 ${fmtSize(r.freedBytes)}'
            '${r.deletedFiles > 0 ? '（含 ${r.deletedFiles} 个下载文件）' : ''}',
          );
        }
        for (final e in r.errors.take(3)) {
          _enqueue(Ev(0, 'err', '多开实例清理未完成: $e'), null);
        }
        return r;
      } catch (e) {
        if (!_disposed) _enqueue(Ev(0, 'err', '多开实例清理失败: $e'), null);
        return null;
      } finally {
        cleaningInstances = false;
        _notifyStatus();
      }
    });
    _instanceJobs = job;
    return job;
  }

  // ---------------------------------------------------------------- actions
  /// True (after telling the user) when [url] is empty.
  bool _noUrl(String url) {
    if (url.trim().isNotEmpty) return false;
    toast('请先在本页填写目标 URL');
    return true;
  }

  bool _checkBusy(bool running) {
    if (running) {
      toast('本页已有测试在运行，请先停止');
      return true;
    }
    return false;
  }

  bool _validUrl(String url, LogSrc src) {
    try {
      parseUrl(url);
      return true;
    } catch (e) {
      toast('目标地址无效: $e');
      _enqueue(Ev(0, 'err', '目标地址无效: $e'), src);
      return false;
    }
  }

  Future<void> runSingle({bool connectOnly = false}) async {
    if (_disposed || _noUrl(single.url) || _checkBusy(singleBusy)) return;
    final epoch = ++_singleEpoch;
    _singleStarting = true;
    _notifyStatus();
    try {
      final job = single.job(settings);
      if (!_validUrl(job.url, LogSrc.single)) return;
      final proxy = settings.proxy.copy();
      final bindRange = settings.bindRange, savePath = settings.savePath;
      final noTls = connectOnly || sNoTls;
      final payload = single.payload;
      if (connectOnly) {
        job.requestsPerConn = 0;
        if (job.hold <= 0) job.hold = 30;
      }
      // History IO is independent of the test; a slow disk must not delay SYN.
      unawaited(rememberUrl(job.url));
      final outbound = await proxy.resolved();
      if (_disposed || epoch != _singleEpoch) return;
      if (connectOnly) {
        note(
          '仅建立 TCP 连接并保持 ${job.hold}s（不做 TLS 握手、不发送 HTTP 数据）',
          LogSrc.single,
        );
      } else {
        unawaited(rememberPayload(payload));
        note(
          '单连接测试 ${job.method} ${job.url} via ${outbound.describe()}',
          LogSrc.single,
        );
        if (noTls) {
          note('已勾选「不做 TLS 握手」：https 连接在 TCP 握手后直接发送明文 HTTP 请求', LogSrc.single);
        }
      }
      _start(
        LogSrc.single,
        MultiRunner(
          job,
          outbound,
          sinkFor(LogSrc.single),
          count: 1,
          concurrency: 1,
          verbose: true,
          bindRange: bindRange,
          saveDir: savePath,
          noTls: noTls,
        ),
      );
    } catch (e) {
      if (epoch == _singleEpoch && !_disposed) {
        _enqueue(Ev(0, 'err', '启动单连接失败: $e'), LogSrc.single);
        toast('启动单连接失败: $e');
      }
    } finally {
      if (epoch == _singleEpoch) _singleStarting = false;
      _notifyStatus();
    }
  }

  Future<void> runMulti(
    BuildContext context, {
    ValueChanged<int>? onInvalid,
  }) async {
    if (_disposed || _checkBusy(multiBusy)) return;
    final epoch = ++_multiEpoch;
    _multiStarting = true;
    _notifyStatus();
    try {
      final urls = effectiveMultiUrls();
      final issue = multiIssue(urls);
      if (issue != null) {
        onInvalid?.call(issue.index);
        toast(issue.message);
        _enqueue(Ev(0, 'err', issue.message), LogSrc.multi);
        return;
      }
      final distinct = urls.toSet().toList();
      final job = multi.job(settings, target: urls.first);
      final proxy = settings.proxy.copy();
      final br = settings.bindRange, savePath = settings.savePath;
      final count = mCount, concurrency = mConc, stagger = mStagger;
      final verbose = mVerbose, noTls = mNoTls, payload = multi.payload;
      if (br != null && count > br.$2 - br.$1 + 1) {
        if (!context.mounted) return;
        final go = await confirm(
          context,
          '端口段可能不够',
          '本次需要 $count 个本地端口，端口段只有 ${br.$2 - br.$1 + 1} 个。关闭的端口约 1-2 分钟内处于 TIME_WAIT 不能复用，'
              '可能导致建连失败。建议扩大端口段或关闭「固定本地端口段」。仍要继续？',
        );
        if (!go || _disposed || epoch != _multiEpoch) return;
      }
      unawaited(rememberUrls(distinct.reversed));
      final outbound = await proxy.resolved();
      if (_disposed || epoch != _multiEpoch) return;
      rows.clear();
      rowsVersion.value++;
      lastSummary = null;
      unawaited(rememberPayload(payload));
      note(
        '多连接测试 $count 个连接，并发 $concurrency，${job.method} '
        '${distinct.length == 1 ? distinct.first : '${distinct.length} 个不同 URL（每条连接见列表）'}',
        LogSrc.multi,
      );
      if (noTls) {
        note('已勾选「不做 TLS 握手」：https 连接在 TCP 握手后直接发送明文 HTTP 请求', LogSrc.multi);
      }
      _start(
        LogSrc.multi,
        MultiRunner(
          job,
          outbound,
          sinkFor(LogSrc.multi),
          count: count,
          concurrency: concurrency,
          stagger: stagger,
          verbose: verbose,
          bindRange: br,
          saveDir: savePath,
          urls: urls,
          noTls: noTls,
        ),
      );
    } catch (e) {
      if (epoch == _multiEpoch && !_disposed) {
        _enqueue(Ev(0, 'err', '启动多连接失败: $e'), LogSrc.multi);
        toast('启动多连接失败: $e');
      }
    } finally {
      if (epoch == _multiEpoch) _multiStarting = false;
      _notifyStatus();
    }
  }

  Future<void> runReuse([BuildContext? context]) async {
    if (_disposed || _checkBusy(reuseBusy)) return;
    final epoch = ++_reuseEpoch;
    _reuseStarting = true;
    _notifyStatus();
    try {
      final ({
        List<String> urls,
        String scheme,
        String host,
        int port,
        List<String> otherHosts,
      })
      resolved;
      try {
        resolved = resolveReuseUrls(reuse.urls);
      } catch (e) {
        final msg = e is FormatException ? e.message : '$e';
        toast(msg);
        _enqueue(Ev(0, 'err', msg), LogSrc.reuse);
        return;
      }
      if (resolved.otherHosts.isNotEmpty &&
          context != null &&
          context.mounted) {
        final go = await confirm(
          context,
          '不同主机名确认',
          '第 1 个链接目标是 ${resolved.host}，但列表里还包含其他主机名：${resolved.otherHosts.join('、')}。\n'
              '连接复用模式只建立 1 条到 ${resolved.host}:${resolved.port} 的 TCP/TLS 连接，后续请求会在同一条连接上发送（仅改变 Host 头）。仍要继续？',
        );
        if (!go || _disposed || epoch != _reuseEpoch) return;
      }
      final rounds = reuse.rounds < 1 ? 1 : reuse.rounds;
      final totalRequests = resolved.urls.length * rounds;
      final job = reuse.job(settings, resolved.urls.first, totalRequests);
      final proxy = settings.proxy.copy();
      final br = settings.bindRange, savePath = settings.savePath;
      final noTls = reuse.noTls;
      final holdForever = reuse.holdForever;
      final closeOnLast = reuse.closeOnLast;
      final payload = reuse.payload;
      unawaited(rememberUrls(resolved.urls.toSet().toList().reversed));
      final outbound = await proxy.resolved();
      if (_disposed || epoch != _reuseEpoch) return;
      reuseRows.clear();
      reuseConn = null;
      reuseRowsVersion.value++;
      lastReuseSummary = null;
      unawaited(rememberPayload(payload));
      note(
        '连接复用测试：1 条 TCP 连接依次发送 ${resolved.urls.length} 个链接'
        '${rounds > 1 ? ' × $rounds 轮（共 $totalRequests 个请求）' : ''}'
        '，目标 ${resolved.scheme}://${resolved.host}:${resolved.port} via ${outbound.describe()}',
        LogSrc.reuse,
      );
      if (noTls && resolved.scheme == 'https') {
        note('已勾选「不做 TLS 握手」：https 连接在 TCP 握手后直接发送明文 HTTP 请求', LogSrc.reuse);
      }
      final r = ReuseRunner(
        resolved.urls,
        job,
        outbound,
        sinkFor(LogSrc.reuse),
        rounds: rounds,
        holdForever: holdForever,
        closeOnLast: closeOnLast,
        bindRange: br,
        saveDir: savePath,
        noTls: noTls,
      );
      if (_disposed || epoch != _reuseEpoch) {
        r.cancel();
        return;
      }
      reuseRunner = r;
      r.start();
      _notifyStatus();
      r.done.then(
        (_) => _notifyStatus(),
        onError: (Object e, StackTrace st) {
          _enqueue(Ev(0, 'err', '连接复用测试异常终止: $e'), LogSrc.reuse);
          _notifyStatus();
        },
      );
    } catch (e) {
      if (epoch == _reuseEpoch && !_disposed) {
        _enqueue(Ev(0, 'err', '启动连接复用失败: $e'), LogSrc.reuse);
        toast('启动连接复用失败: $e');
      }
    } finally {
      if (epoch == _reuseEpoch) _reuseStarting = false;
      _notifyStatus();
    }
  }

  void _start(LogSrc src, MultiRunner r) {
    if (_disposed) {
      r.cancel();
      return;
    }
    if (src == LogSrc.multi) {
      multiRunner = r;
    } else {
      singleResult.value = null;
      singleRunner = r;
    }
    r.start();
    _notifyStatus();
    r.done.then(
      (_) => _notifyStatus(),
      onError: (Object e, StackTrace st) {
        _enqueue(Ev(0, 'err', '测试异常终止: $e'), src);
        _notifyStatus();
      },
    );
  }

  /// Stop also invalidates a run that is still awaiting history/proxy/dialog IO.
  void stop(LogSrc src) {
    final running = switch (src) {
      LogSrc.multi => multiBusy,
      LogSrc.reuse => reuseBusy,
      _ => singleBusy,
    };
    if (!running) return;
    switch (src) {
      case LogSrc.multi:
        _multiEpoch++;
        _multiStarting = false;
        multiRunner?.cancel();
      case LogSrc.reuse:
        _reuseEpoch++;
        _reuseStarting = false;
        reuseRunner?.cancel();
      default:
        _singleEpoch++;
        _singleStarting = false;
        singleRunner?.cancel();
    }
    note('已请求停止', src);
    _notifyStatus();
  }

  // step mode
  TcpSession? _ready() {
    final s = stepSess;
    if (s == null || s.state != 'established') {
      toast('请先执行 ① TCP 握手');
      return null;
    }
    return s;
  }

  Future<void> stepConnect() async {
    if (_disposed || _noUrl(step.url) || _checkBusy(stepBusy)) return;
    final url = step.url.trim();
    if (!_validUrl(url, LogSrc.step)) return;
    final u = parseUrl(url);
    final epoch = ++_stepEpoch;
    _stepStarting = true;
    stepSess?.close();
    stepUrl = url;
    final s = TcpSession(
      u.host,
      u.port,
      settings.proxy,
      sinkFor(LogSrc.step),
      timeout: settings.timeout,
      connectTimeout: settings.connectTimeout,
      nodelay: settings.nodelay,
      bindRange: settings.bindRange,
      verifyCerts: settings.verifyCerts,
    )..setSave(settings.savePath);
    stepSess = s;
    _notifyStatus();
    try {
      unawaited(rememberUrl(url));
      if (_disposed || epoch != _stepEpoch) return;
      if (u.scheme == 'https') {
        note('HTTPS 目标：TCP 建立后请手动执行 ② ③ 完成 TLS 握手', LogSrc.step);
      }
      await s.connect();
    } catch (e) {
      if (epoch == _stepEpoch && !_disposed) {
        _enqueue(Ev(s.cid, 'err', '分阶段建连失败: $e'), LogSrc.step);
      }
    } finally {
      if (_disposed || epoch != _stepEpoch) {
        s.close();
      }
      if (epoch == _stepEpoch) _stepStarting = false;
      _notifyStatus();
    }
  }

  Future<void> _stepAction(
    Future<void> Function(TcpSession s, bool Function() current) action,
  ) async {
    if (_disposed || _checkBusy(stepBusy)) return;
    final s = _ready();
    if (s == null) return;
    final epoch = _stepEpoch;
    bool current() =>
        !_disposed &&
        epoch == _stepEpoch &&
        identical(s, stepSess) &&
        s.state == 'established';
    _stepOperating = true;
    _notifyStatus();
    try {
      await action(s, current);
    } catch (e) {
      if (current()) {
        _enqueue(Ev(s.cid, 'err', '分阶段操作失败: $e'), LogSrc.step);
        toast('分阶段操作失败: $e');
      }
    } finally {
      if (epoch == _stepEpoch) _stepOperating = false;
      _notifyStatus();
    }
  }

  Future<void> stepTlsHello(BuildContext context) => _stepAction((
    s,
    current,
  ) async {
    if (!Native.manualTlsSupported) {
      toast(Native.manualTlsUnavailable ?? '手动 TLS 分阶段不可用');
      return;
    }
    if (s.tlsId != null) {
      toast('本连接已发送过 ClientHello，请点 ③ 或重新 ①');
      return;
    }
    final u = parseUrl(stepUrl);
    if (u.scheme != 'https') {
      if (!context.mounted ||
          !await confirm(
            context,
            '确认',
            '当前 URL 是 ${u.scheme}://（端口 ${u.port}），对端很可能不是 TLS 服务，会直接回错误并断开。仍要发送 ClientHello？',
          )) {
        return;
      }
    }
    if (!current()) return;
    await s.tlsBegin(
      step.sni.trim().isEmpty ? u.host : step.sni.trim(),
      verify: stepVerify,
      alpn: step.alpn,
    );
    if (current()) {
      await s.tlsSendNext(
        chunk: step.fragHello ? step.chunk : 0,
        delay: step.chunkDelay,
      );
    }
  });

  Future<void> stepTlsNext() => _stepAction((s, current) async {
    if (s.tlsId == null) {
      toast('请先执行 ② 发 ClientHello');
      return;
    }
    await s.tlsSendNext(
      chunk: step.fragHello ? step.chunk : 0,
      delay: step.chunkDelay,
    );
  });

  ({String method, List<Uint8List> parts, String path}) _stepParts() {
    final u = parseUrl(stepUrl);
    final m = step.method.trim().isEmpty
        ? 'GET'
        : step.method.trim().toUpperCase();
    return (
      method: m,
      parts: buildHttpRequest(
        m,
        u.host,
        u.port,
        u.path,
        extraHeaders: step.headers,
        keepAlive: step.keepAlive,
        scheme: u.scheme,
      ),
      path: u.path,
    );
  }

  bool _canSendHttp(TcpSession s) {
    if (s.tlsId != null && !s.tlsDone) {
      toast('TLS 握手未完成，请先完成 ②③');
      return false;
    }
    return true;
  }

  Future<void> stepSend(int? idx) => _stepAction((s, current) async {
    if (!_canSendHttp(s)) return;
    final r = _stepParts();
    if (idx == null || idx == 0) s.expectResponse(r.method, r.path);
    if (idx == null) {
      await s.send(
        Uint8List.fromList([for (final p in r.parts) ...p]),
        label: 'TX 完整请求',
      );
    } else {
      await s.send(
        r.parts[idx],
        label: const ['TX 请求行', 'TX 请求头', 'TX 空行'][idx],
      );
    }
  });

  Future<void> stepChunked() => _stepAction((s, current) async {
    if (!_canSendHttp(s)) return;
    final r = _stepParts();
    s.expectResponse(r.method, r.path);
    await s.sendChunked(
      Uint8List.fromList([for (final p in r.parts) ...p]),
      step.chunk,
      step.chunkDelay,
      stopped: () => !current(),
    );
  });

  Future<void> stepRaw() => _stepAction((s, current) async {
    if (!step.rawBypassTls && !_canSendHttp(s)) return;
    unawaited(rememberPayload(step.raw));
    final data = unescape(step.raw);
    final head = latin1.decode(data.take(200).toList(), allowInvalid: true);
    if (head.startsWith('GET /') ||
        head.startsWith('HEAD ') ||
        head.contains(' HTTP/1.')) {
      final first = head.split('\r\n').first.split(' ');
      s.expectResponse(
        head.startsWith('HEAD') ? 'HEAD' : 'GET',
        first.length > 1 ? first[1] : '/',
      );
    }
    await s.send(data, label: 'TX 自定义', raw: step.rawBypassTls);
  });

  void stepClose(String how) {
    final s = stepSess;
    if (s == null) return;
    _stepEpoch++;
    _stepStarting = _stepOperating = false;
    switch (how) {
      case 'half':
        s.shutdownWrite();
      case 'fin':
        s.close();
      case 'rst':
        s.reset();
    }
    _notifyStatus();
  }

  String stepStateText() {
    final s = stepSess;
    if (s == null) return '未连接';
    var st = '#${s.cid} ${s.state}';
    if (s.state == 'established' && s.tlsId != null) {
      st += ' / TLS ${s.tlsDone ? '已完成' : '握手中'}';
    }
    return st;
  }

  // ---------------------------------------------------------------- export
  Future<String> _outDir() async {
    final base = settings.saveDir.isNotEmpty
        ? settings.saveDir
        : _initialInstanceDir;
    final d = base.isNotEmpty ? base : await Native.defaultSaveDir();
    await Directory(d).create(recursive: true);
    return d;
  }

  String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}${two(n.second)}';
  }

  Future<void> exportCsv() async {
    _flush();
    if (rows.isEmpty) {
      toast('表格为空');
      return;
    }
    String q(String v) =>
        v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
    final sb = StringBuffer('\uFEFF')
      ..writeln(RowData.csvHeader.map(q).join(','));
    for (final k in rows.keys.toList()..sort()) {
      sb.writeln(rows[k]!.toCsv().map(q).join(','));
    }
    if (lastSummary != null) {
      sb.writeln();
      sb.writeln(
        '不同 URL 数,${rows.values.map((r) => r.url).toSet().length},出站,${q(multiRunner?.proxy.describe() ?? settings.proxy.describe())}',
      );
      for (final l in (lastSummary!['text'] as String).split('\n')) {
        sb.writeln(q(l.trim()));
      }
    }
    await _writeExport('multi', 'csv', sb.toString, LogSrc.multi);
  }

  Future<void> exportReuseCsv() async {
    _flush();
    if (reuseRows.isEmpty) {
      toast('表格为空');
      return;
    }
    String q(String v) =>
        v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
    final sb = StringBuffer('﻿')
      ..writeln(ReuseRowData.csvHeader.map(q).join(','));
    for (final k in reuseRows.keys.toList()..sort()) {
      sb.writeln(reuseRows[k]!.toCsv().map(q).join(','));
    }
    if (lastReuseSummary != null) {
      sb.writeln();
      sb.writeln(
        '出站,${q(reuseRunner?.proxy.describe() ?? settings.proxy.describe())}',
      );
      for (final l in (lastReuseSummary!['text'] as String).split('\n')) {
        sb.writeln(q(l.trim()));
      }
    }
    await _writeExport('reuse', 'csv', sb.toString, LogSrc.reuse);
  }

  Future<void> saveLog([LogSrc? source]) async {
    _flush();
    final entries = List<LogItem>.of(logsFor(source));
    if (entries.isEmpty) return toast('当前没有可保存的日志');
    final hex = showHex;
    final prefix = source == null ? 'nettest' : 'nettest_${source.name}';
    await _writeExport(
      prefix,
      'log',
      () =>
          entries.map((l) => formatLine(l, hex: hex, payload: true)).join('\n'),
      source,
    );
  }

  Future<void> _writeExport(
    String prefix,
    String ext,
    String Function() contents,
    LogSrc? source,
  ) async {
    final csv = ext == 'csv';
    final name = '${prefix}_${_stamp()}.$ext';
    try {
      final dir = await _outDir();
      final path = Platform.isWindows
          ? await windowsSaveDialog(
              title: csv ? '导出 CSV' : '保存日志',
              windowTitle: desktopInstance.windowTitle,
              initialDir: dir,
              fileName: name,
              defaultExt: ext,
              filter: [(csv ? 'CSV' : '日志', '*.$ext'), ('所有文件', '*.*')],
            )
          : '$dir${Platform.pathSeparator}$name';
      if (path == null || path.isEmpty) return;
      await File(path).writeAsString(contents());
      if (csv) note('已导出 CSV -> $path', source);
      toast('已保存 $path');
    } catch (e) {
      final msg = '保存失败，请检查目录或文件权限：$e';
      _enqueue(Ev(0, 'err', msg), source);
      toast(msg);
    }
  }

  /// Drain pending events first so old entries cannot reappear on the next tick.
  void clearLog([LogSrc? source]) {
    _flush();
    if (source == null) {
      logs.clear();
      for (final items in pageLogs.values) {
        items.clear();
      }
    } else {
      logs.removeWhere((item) => item.src == source);
      pageLogs[source]!.clear();
    }
    logVersion.value++;
  }

  static String time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';

  static String head(LogItem l) =>
      '${time(l.e.t)} [${l.e.cid > 0 ? '#${l.e.cid}' : '--'}] ${l.e.msg}';

  static String? payloadText(LogItem l, bool hex) {
    final p = l.payload;
    if (p == null || p.isEmpty) return null;
    final cut = l.fullLen > p.length
        ? '\n... (截断，剩余 ${l.fullLen - p.length}B)'
        : '';
    if (hex || isBinary(p)) {
      return '${!hex ? '(二进制数据，自动以 HEX 显示)\n' : ''}${hexDump(p)}$cut';
    }
    return '${textView(p)}$cut';
  }

  static String formatLine(
    LogItem l, {
    required bool hex,
    required bool payload,
  }) {
    final pt = payload ? payloadText(l, hex) : null;
    return pt == null
        ? head(l)
        : '${head(l)}\n${pt.split('\n').map((x) => '      $x').join('\n')}';
  }

  void dispose() {
    if (_disposed) return;
    savePrefs();
    _disposed = true;
    _singleEpoch++;
    _multiEpoch++;
    _reuseEpoch++;
    _stepEpoch++;
    singleRunner?.cancel();
    multiRunner?.cancel();
    reuseRunner?.cancel();
    stepSess?.close();
    _pending.clear();
    unawaited(_watcher?.dispose());
    _life?.dispose();
    _timer.cancel();
  }
}

Future<bool> confirm(BuildContext context, String title, String msg) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('继续'),
          ),
        ],
      ),
    ) ??
    false;
