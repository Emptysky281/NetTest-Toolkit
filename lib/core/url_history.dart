import 'dart:convert';
import 'dart:io';

/// The lock has a stable name: the JSON file itself is replaced on every write.
/// Never merge a window's cached list back into the store. Only add URLs that
/// were just used, so clearing another window cannot revive old entries.
class UrlHistoryStore {
  UrlHistoryStore(String directory)
    : file = File('$directory${Platform.pathSeparator}url_history.json');

  final File file;
  static const limit = 20;

  Future<List<String>> read() async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is List) {
        return data
            .whereType<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .take(limit)
            .toList();
      }
    } on PathNotFoundException {
      return [];
    } on FormatException {
      // A corrupt legacy file must not prevent the next real update.
    }
    return [];
  }

  Future<List<String>> update(
    List<String> additions, {
    bool clear = false,
  }) async {
    await file.parent.create(recursive: true);
    final lease = await File('${file.path}.lock').open(mode: FileMode.append);
    try {
      // Non-blocking retries leave the event loop free and bound exit latency.
      for (var attempt = 0; ; attempt++) {
        try {
          await lease.lock(FileLock.exclusive);
          break;
        } on FileSystemException {
          if (attempt >= 80) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      final previous = clear ? const <String>[] : await read();
      final next = {...additions.reversed, ...previous}.take(limit).toList();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(next), flush: true);
      await temp.rename(file.path);
      return next;
    } finally {
      // Closing releases the OS lock even if reading/writing failed.
      await lease.close();
    }
  }
}
