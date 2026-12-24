import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Serialize read/modify/replace across processes. The sidecar lock stays put
/// when the data file is replaced. Never write a window's stale list back.
class _SharedFile {
  _SharedFile(String directory, String name)
    : file = File('$directory${Platform.pathSeparator}$name');

  final File file;

  Future<Object?> readJson() async {
    try {
      return jsonDecode(await file.readAsString());
    } on PathNotFoundException {
      return null;
    } on FormatException {
      // A corrupt legacy file must not prevent the next real update.
      return null;
    }
  }

  Future<T> write<T>(
    Future<T> Function() edit, {
    Future<T> Function()? ifPresent,
  }) async {
    await file.parent.create(recursive: true);
    final lease = await File('${file.path}.lock').open(mode: FileMode.append);
    try {
      for (var attempt = 0; ; attempt++) {
        try {
          await lease.lock(FileLock.exclusive);
          break;
        } on FileSystemException {
          if (attempt >= 80) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      // An empty file/list is authoritative too: never re-import after clear.
      if (ifPresent != null && await file.exists()) return await ifPresent();
      final next = await edit();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(next), flush: true);
      // On Windows a reader can briefly deny delete sharing. Keep the writer
      // lock and retry the same snapshot; never delete the old file first.
      for (var attempt = 0; ; attempt++) {
        try {
          await temp.rename(file.path);
          break;
        } on FileSystemException catch (e) {
          if (!Platform.isWindows ||
              attempt >= 12 ||
              !const {5, 32, 33}.contains(e.osError?.errorCode)) {
            rethrow;
          }
          await Future<void>.delayed(
            Duration(milliseconds: 10 * (attempt + 1)),
          );
        }
      }
      return next;
    } finally {
      await lease.close();
    }
  }
}

class UrlHistoryStore extends _SharedFile {
  UrlHistoryStore(String directory) : _trim = true, super(directory, urlName);
  UrlHistoryStore.payload(String directory)
    : _trim = false,
      super(directory, payloadName);

  static const urlName = 'url_history.json';
  static const payloadName = 'payload_history.json';
  static const limit = 20;
  final bool _trim;

  List<String> _normalize(Iterable<String> values) => values
      .where((s) => s.trim().isNotEmpty)
      .map((s) => _trim ? s.trim() : s)
      .toSet()
      .take(limit)
      .toList();

  Future<List<String>> read() async {
    final data = await readJson();
    return data is List ? _normalize(data.whereType<String>()) : [];
  }

  Future<List<String>> update(List<String> additions, {bool clear = false}) =>
      write(() async {
        final previous = clear ? const <String>[] : await read();
        return _normalize([...additions.reversed, ...previous]);
      });

  Future<List<String>> seed(List<String> values) =>
      write(() async => _normalize(values), ifPresent: read);
}

class HistorySettingsStore extends _SharedFile {
  HistorySettingsStore(String directory) : super(directory, name);
  static const name = 'history_settings.json';

  Future<bool> read() async {
    final data = await readJson();
    return data is! Map || data['clearHistoryOnExit'] != false;
  }

  Future<bool> save(bool enabled, {bool seed = false}) async {
    final next = await write(
      () async => {'clearHistoryOnExit': enabled},
      ifPresent: seed ? () async => {'clearHistoryOnExit': await read()} : null,
    );
    return next['clearHistoryOnExit']!;
  }
}

/// Watch the directory rather than an individual file: Windows may report an
/// atomic replacement as two renames, a creation, or just a modification.
class HistoryWatcher {
  HistoryWatcher(Directory directory, void Function() refresh) {
    void schedule() {
      if (_closed || _timer != null) return;
      _timer = Timer(const Duration(milliseconds: 35), () {
        _timer = null;
        if (!_closed) refresh();
      });
    }

    try {
      _events = directory.watch().listen(
        (event) {
          if (_matches(event.path) ||
              (event is FileSystemMoveEvent && _matches(event.destination))) {
            schedule();
          }
        },
        onError: (Object _) => schedule(),
        cancelOnError: true,
      );
    } on FileSystemException {
      // Periodic refresh in AppState also covers volumes without file events.
    } on UnsupportedError {
      // Same fallback for unsupported platforms.
    }
  }

  static bool _matches(String? path) {
    if (path == null) return false;
    final name = path.split(Platform.pathSeparator).last.toLowerCase();
    return name == UrlHistoryStore.urlName ||
        name == UrlHistoryStore.payloadName ||
        name == HistorySettingsStore.name;
  }

  StreamSubscription<FileSystemEvent>? _events;
  Timer? _timer;
  bool _closed = false;
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    await _events?.cancel();
  }
}
