// Named Windows instances use real, differently named executable files. Each
// launch owns its runtime and profile; no process memory or system executables
// are modified, and no shell is involved in starting the new application.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

String _join(String directory, String name) =>
    '$directory${Platform.pathSeparator}$name';
String _fileName(String path) => File(path).uri.pathSegments.last;

/// A filename, never a command line or a path. Windows process names come from
/// executable filenames; validate before creating any directories or files.
String instanceExecutableName(String input) {
  var name = input.trim();
  if (name.toLowerCase().endsWith('.exe')) {
    name = name.substring(0, name.length - 4);
  }
  if (name.isEmpty) throw const FormatException('请填写新实例的进程名');
  if (name.length > 64) throw const FormatException('进程名不能超过 64 个字符');
  if (RegExp(r'[<>:"/\\|?*\x00-\x1f]').hasMatch(name) ||
      name == '.' ||
      name == '..') {
    throw const FormatException('名称不能包含路径或 <>:"/\\|?* 等字符');
  }
  if (name.endsWith('.') || name.endsWith(' ')) {
    throw const FormatException('进程名不能以句点或空格结尾');
  }
  if (RegExp(
    r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])(?:\.|$)',
    caseSensitive: false,
  ).hasMatch(name)) {
    throw const FormatException('该名称是 Windows 保留名称，请换一个');
  }
  return '$name.exe';
}

class DesktopInstance {
  DesktopInstance({
    required this.executablePath,
    required this.processId,
    this.profileDirectory,
    String? mainExecutable,
  }) : mainExecutable = mainExecutable ?? executablePath;

  /// The original program, not the current process's disposable bundle.
  final String mainExecutable;
  String get historyDirectory => File(mainExecutable).absolute.parent.path;
  final String executablePath;
  final int processId;
  final String? profileDirectory;
  String get processName => _fileName(executablePath);
  bool get isolated => profileDirectory != null;
  String get label => '$processName · PID $processId';
  String get windowTitle {
    const base = 'NetTest - 网络连接测试';
    return processName.toLowerCase() == 'nettest.exe'
        ? '$base [$processId]'
        : '$processName - $base [$processId]';
  }

  static const markerFileName = 'nettest.instance.json';
  static final current = DesktopInstance.load();

  /// A relative marker, not an inherited environment variable: double-clicking
  /// a previously created executable reopens its own profile, too.
  static DesktopInstance load({
    String? executablePath,
    int? processId,
    bool? windows,
  }) {
    final executable = File(executablePath ?? Platform.resolvedExecutable)
        .absolute;
    String? profile, mainExecutable;
    if (windows ?? Platform.isWindows) {
      final marker = File(_join(executable.parent.path, markerFileName));
      if (marker.existsSync()) {
        final metadata = jsonDecode(marker.readAsStringSync());
        if (metadata is! Map ||
            metadata['version'] != 1 ||
            metadata['profile'] != '../profile') {
          throw const FormatException('多开实例配置损坏，请从主程序重新创建');
        }
        final origin = metadata['mainExecutable'];
        if (origin != null) {
          // Only a real executable can designate the shared history location.
          // The profile remains a fixed sibling, never an arbitrary JSON path.
          if (origin is! String ||
              !File(origin).isAbsolute ||
              !origin.toLowerCase().endsWith('.exe') ||
              !File(origin).existsSync()) {
            throw const FormatException('找不到多开实例的主程序，请从主程序重新创建');
          }
          mainExecutable = origin;
        }
        profile = Directory(_join(executable.parent.parent.path, 'profile'))
            .absolute
            .path;
      }
    }
    return DesktopInstance(
      executablePath: executable.path,
      processId: processId ?? pid,
      profileDirectory: profile,
      mainExecutable: mainExecutable,
    );
  }
}

class InstanceLaunchResult {
  InstanceLaunchResult({
    required this.processName,
    required this.processId,
    required this.executablePath,
    required this.profileDirectory,
    required this.outputDirectory,
  });
  final String processName, executablePath, profileDirectory, outputDirectory;
  final int processId;
}

/// What one pass over the instance storage found and removed.
class InstanceCleanup {
  /// Closed instances whose runtime copy (and settings) were deleted.
  int removed = 0;
  int freedBytes = 0;

  /// Instances still running (or being prepared); never touched.
  int running = 0;

  /// Closed instances kept only because their download folder holds files.
  int keptDirs = 0, keptFiles = 0, keptBytes = 0;

  /// Download files deleted on request ([NamedInstanceLauncher.cleanClosedInstances] deleteDownloads).
  int deletedFiles = 0;
  final List<String> errors = [];
}

typedef InstanceProcessStarter = Future<int> Function(
  String executable,
  String workingDirectory,
);

class NamedInstanceLauncher {
  NamedInstanceLauncher({
    required this.storageRoot,
    File? sourceExecutable,
    InstanceProcessStarter? startProcess,
  }) : sourceExecutable =
           (sourceExecutable ?? File(Platform.resolvedExecutable)).absolute,
       _startProcess = startProcess ?? _startDetached;
  final Directory storageRoot;
  final File sourceExecutable;
  final InstanceProcessStarter _startProcess;
  static final _random = Random.secure();

  static Future<int> _startDetached(
    String executable,
    String workingDirectory,
  ) async {
    final process = await Process.start(
      executable,
      const [],
      workingDirectory: workingDirectory,
      mode: ProcessStartMode.detached,
      runInShell: false,
    );
    return process.pid;
  }

  Future<InstanceLaunchResult> launch(
    String name, {
    Map<String, Object?>? preferences,
    String? outputRoot,
  }) async {
    if (!Platform.isWindows) throw UnsupportedError('自定义进程名多开目前仅支持 Windows');
    final filename = instanceExecutableName(name);
    // Freeze the parent's settings before the first await; never modify them.
    final copied = preferences == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(jsonEncode(preferences)) as Map);
    // Never seed a child with a stale list, even when cloning older prefs.
    copied.remove('payloadHistory');
    copied.remove('clearHistoryOnExit');
    final source = sourceExecutable.parent;
    final requiredFiles = [
      sourceExecutable,
      File(_join(source.path, 'flutter_windows.dll')),
      File(_join(source.path, 'data/app.so')),
      File(_join(source.path, 'data/icudtl.dat')),
    ];
    for (final file in requiredFiles) {
      if (!await file.exists()) {
        throw FileSystemException(
          '请使用完整解压后的 Windows Release 程序，多开缺少运行文件',
          file.path,
        );
      }
    }

    await storageRoot.create(recursive: true);
    final allowedRoot = await storageRoot.resolveSymbolicLinks();
    // Outputs live outside the disposable runtime, and are created lazily by
    // the first download/export. Never put a child inside another child profile.
    final results = Directory(
      outputRoot ?? _join(storageRoot.parent.path, 'results'),
    ).absolute;
    final stem = filename.substring(0, filename.length - 4);
    final group = Directory(_join(results.path, stem));
    await _checkOutputPath(group, allowedRoot);
    final now = DateTime.now();
    final stamp = now
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(RegExp('[-:]'), '')
        .replaceFirst('T', '_');
    final suffix = _random
        .nextInt(0x100000000)
        .toRadixString(16)
        .padLeft(8, '0');
    final output = _join(group.path, '${stamp}_$suffix');
    final token =
        '${DateTime.now().microsecondsSinceEpoch}_${pid}_${_random.nextInt(0x100000000).toRadixString(16)}';
    final workspace = Directory(_join(allowedRoot, token));
    // Never reuse/overwrite a running executable or share an active profile.
    if (await workspace.exists()) throw const FileSystemException('实例目录冲突，请重试');
    var created = false;
    RandomAccessFile? lease;
    try {
      await workspace.create();
      created = true;
      // Held until the process is running, so a cleanup in this or another
      // window never mistakes a half-copied workspace for a closed instance.
      lease = await File(_join(workspace.path, launchLockName))
          .open(mode: FileMode.write);
      await lease.lock(FileLock.exclusive);
      final runtime = await Directory(_join(workspace.path, 'bundle')).create();
      final profile = await Directory(_join(workspace.path, 'profile'))
          .create();
      final executable = await sourceExecutable.copy(
        _join(runtime.path, filename),
      );
      // Copy runtime assets only; do not copy user downloads or recurse into old instances.
      await for (final entry in source.list(followLinks: false)) {
        final leaf = _fileName(entry.path),
            lower = _fileName(entry.path).toLowerCase();
        if (entry is Link && (lower.endsWith('.dll') || lower == 'data')) {
          throw FileSystemException('运行目录包含链接，请完整解压安装包后再多开', entry.path);
        }
        if (entry is File &&
            (lower.endsWith('.dll') || lower == 'native_assets.json')) {
          await entry.copy(_join(runtime.path, leaf));
        }
      }
      await _copyTree(
        Directory(_join(source.path, 'data')),
        Directory(_join(runtime.path, 'data')),
      );
      await File(_join(runtime.path, DesktopInstance.markerFileName))
          .writeAsString(
            jsonEncode({
              'version': 1,
              'profile': '../profile',
              'mainExecutable': DesktopInstance.load(
                executablePath: sourceExecutable.path,
              ).mainExecutable,
            }),
            flush: true,
          );
      final settings = copied['settings'] is Map
          ? Map<String, dynamic>.from(copied['settings'] as Map)
          : <String, dynamic>{};
      settings['saveDir'] = output;
      copied['instanceOutputRoot'] = results.path;
      // Copying one fixed local-port range across processes causes avoidable bind collisions.
      // A user who needs capture ranges can assign a separate range in the new window.
      settings['bindOn'] = false;
      copied['settings'] = settings;
      copied['version'] = 2;
      await File(_join(profile.path, 'settings.json'))
          .writeAsString(jsonEncode(copied), flush: true);
      final processId = await _startProcess(executable.path, runtime.path);
      // The running executable now protects the workspace by itself.
      await _release(lease);
      lease = null;
      await _deleteQuietly(File(_join(workspace.path, launchLockName)));
      return InstanceLaunchResult(
        processName: filename,
        processId: processId,
        executablePath: executable.path,
        profileDirectory: profile.path,
        outputDirectory: output,
      );
    } catch (_) {
      await _release(lease);
      if (created) await _cleanFailedWorkspace(workspace, allowedRoot);
      rethrow;
    }
  }

  // Resolve the nearest existing ancestor without creating empty output trees.
  static Future<void> _checkOutputPath(
    Directory group,
    String runtimeRoot,
  ) async {
    var parent = group;
    while (!await parent.exists()) {
      if (await FileSystemEntity.type(parent.path, followLinks: false) !=
              FileSystemEntityType.notFound ||
          parent.parent.path == parent.path) {
        throw FileSystemException('多开保存目录不可用，请检查设置', parent.path);
      }
      parent = parent.parent;
    }
    final path = (await parent.resolveSymbolicLinks()).toLowerCase();
    final root = runtimeRoot.toLowerCase();
    if (path == root || path.startsWith('$root${Platform.pathSeparator}')) {
      throw FileSystemException('不能把测试结果保存到临时实例目录，请更改保存目录', group.path);
    }
  }

  static Future<void> _release(RandomAccessFile? file) async {
    if (file == null) return;
    try {
      await file.unlock();
    } catch (_) {}
    try {
      await file.close();
    } catch (_) {}
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      await entity.delete();
    } catch (_) {}
  }

  // ------------------------------------------------------------- cleanup
  /// Present (and locked) only while [launch] prepares a workspace.
  static const launchLockName = '.launching';
  static const _trashPrefix = '.trash-';

  /// Workspace names created by [launch]; nothing else in the root is touched.
  static final _workspaceName = RegExp(r'^\d+_\d+_[0-9a-f]+$');
  static const _profileFiles = {
    'settings.json',
    'settings.json.tmp',
    'url_history.json',
    'url_history.json.tmp',
  };

  /// Removes the runtime copies and settings of instances that are no longer
  /// running. A running instance is detected by its executable/DLLs, which
  /// Windows will not open for writing while they are loaded — independent of
  /// which version created the copy or how it was started. Download folders
  /// that still hold files are kept unless [deleteDownloads] is set.
  Future<InstanceCleanup> cleanClosedInstances({
    bool deleteDownloads = false,
  }) async {
    final report = InstanceCleanup();
    if (await FileSystemEntity.type(storageRoot.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return report;
    }
    final root = await storageRoot.resolveSymbolicLinks();
    final entries = await Directory(root).list(followLinks: false).toList();
    for (final entry in entries) {
      // Links are listed as Link, never as Directory, so they are skipped.
      if (entry is! Directory) continue;
      final name = _fileName(entry.path);
      try {
        if (name.startsWith(_trashPrefix)) {
          if (!await _inUse(entry)) {
            final size = await _sizeOf(entry);
            await _deleteInside(entry, root);
            report.freedBytes += size;
          }
        } else if (_workspaceName.hasMatch(name)) {
          await _cleanWorkspace(entry, root, report, deleteDownloads);
        }
      } catch (e) {
        report.errors.add('$name: $e');
      }
    }
    return report;
  }

  Future<void> _cleanWorkspace(
    Directory workspace,
    String root,
    InstanceCleanup report,
    bool deleteDownloads,
  ) async {
    final bundle = Directory(_join(workspace.path, 'bundle'));
    final profile = Directory(_join(workspace.path, 'profile'));
    final hasBundle = await _isDir(bundle);
    final hasProfile = await _isDir(profile);
    final marked =
        hasBundle &&
        await File(_join(bundle.path, DesktopInstance.markerFileName)).exists();
    // Not created by [launch], or still between create() and its lock. (A
    // launch that died mid-copy has a profile but no marker yet: still ours.)
    if (!marked && !hasProfile) return;
    if (await _launching(workspace) || (hasBundle && await _inUse(bundle))) {
      report.running++;
      return;
    }
    var removedRuntime = false;
    if (hasBundle) {
      // Move it out in one step: if the instance is started again right now,
      // either the start fails or the check below sees it running.
      final trash = Directory(
        _join(
          root,
          '$_trashPrefix${_fileName(workspace.path)}_${_random.nextInt(0x100000000).toRadixString(16)}',
        ),
      );
      try {
        await bundle.rename(trash.path);
      } on FileSystemException {
        report.running++;
        return;
      }
      if (await _inUse(trash)) {
        try {
          await trash.rename(bundle.path);
        } catch (_) {}
        report.running++;
        return;
      }
      final size = await _sizeOf(trash);
      await _deleteInside(trash, root);
      report.freedBytes += size;
      removedRuntime = true;
    }
    if (hasProfile) {
      for (final entry in await profile.list(followLinks: false).toList()) {
        if (entry is File && _profileFiles.contains(_fileName(entry.path))) {
          report.freedBytes += await entry.length();
          await entry.delete();
        }
      }
      final downloads = Directory(_join(profile.path, 'downloads'));
      if (await _isDir(downloads)) {
        if (deleteDownloads) {
          final (files, bytes) = await _countFiles(downloads);
          await _deleteInside(downloads, root);
          report.deletedFiles += files;
          report.freedBytes += bytes;
        } else {
          await _pruneEmpty(downloads);
        }
      }
      await _pruneEmpty(profile);
    }
    await _deleteQuietly(File(_join(workspace.path, launchLockName)));
    await _pruneEmpty(workspace);
    if (await workspace.exists()) {
      final (files, bytes) = await _countFiles(workspace);
      report
        ..keptDirs += 1
        ..keptFiles += files
        ..keptBytes += bytes;
    }
    if (removedRuntime || !await workspace.exists()) report.removed++;
  }

  /// True while a launcher (in any process) still holds the workspace lock.
  static Future<bool> _launching(Directory workspace) async {
    final lock = File(_join(workspace.path, launchLockName));
    if (!await lock.exists()) return false;
    RandomAccessFile? file;
    try {
      file = await lock.open(mode: FileMode.append);
      await file.lock(FileLock.exclusive);
      return false;
    } catch (_) {
      return true;
    } finally {
      await _release(file);
    }
  }

  /// A loaded executable or DLL cannot be opened for writing. Nothing is
  /// written: the file is only opened and closed again.
  static Future<bool> _inUse(Directory runtime) async {
    await for (final entry in runtime.list(followLinks: false)) {
      final lower = _fileName(entry.path).toLowerCase();
      if (entry is! File ||
          !(lower.endsWith('.exe') || lower.endsWith('.dll'))) {
        continue;
      }
      try {
        final file = await entry.open(mode: FileMode.append);
        await file.close();
      } on FileSystemException {
        return true;
      }
    }
    return false;
  }

  static Future<bool> _isDir(Directory d) async =>
      await FileSystemEntity.type(d.path, followLinks: false) ==
      FileSystemEntityType.directory;

  static Future<(int, int)> _countFiles(Directory d) async {
    var files = 0, bytes = 0;
    await for (final entry in d.list(recursive: true, followLinks: false)) {
      if (entry is File) {
        files++;
        try {
          bytes += await entry.length();
        } catch (_) {}
      }
    }
    return (files, bytes);
  }

  static Future<int> _sizeOf(Directory d) async => (await _countFiles(d)).$2;

  /// Deletes empty directories bottom-up; files are never removed here.
  static Future<void> _pruneEmpty(Directory d) async {
    if (!await _isDir(d)) return;
    for (final entry in await d.list(followLinks: false).toList()) {
      if (entry is Directory) await _pruneEmpty(entry);
    }
    if (await d.list(followLinks: false).isEmpty) {
      try {
        await d.delete();
      } catch (_) {}
    }
  }

  /// Recursive delete, only after the resolved path is checked to be strictly
  /// inside [root]. Links inside are removed as links, never followed.
  static Future<void> _deleteInside(Directory d, String root) async {
    final resolved = await d.resolveSymbolicLinks();
    final normalized = Platform.isWindows ? resolved.toLowerCase() : resolved;
    final allowed = Platform.isWindows ? root.toLowerCase() : root;
    if (normalized == allowed ||
        !normalized.startsWith('$allowed${Platform.pathSeparator}')) {
      throw FileSystemException('拒绝删除实例目录以外的路径', resolved);
    }
    await Directory(resolved).delete(recursive: true);
  }

  Future<void> _copyTree(Directory source, Directory target) async {
    if (await FileSystemEntity.type(source.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException('运行数据目录不是普通目录', source.path);
    }
    await target.create(recursive: true);
    await for (final entry in source.list(followLinks: false)) {
      final destination = _join(target.path, _fileName(entry.path));
      if (entry is File) {
        await entry.copy(destination);
      } else if (entry is Directory) {
        await _copyTree(entry, Directory(destination));
      } else {
        throw FileSystemException('运行数据包含链接，请使用完整解压的安装包', entry.path);
      }
    }
  }

  Future<void> _cleanFailedWorkspace(Directory workspace, String root) async {
    try {
      if (await FileSystemEntity.type(workspace.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      final resolved = await workspace.resolveSymbolicLinks();
      final normalized = Platform.isWindows ? resolved.toLowerCase() : resolved;
      final allowed = Platform.isWindows ? root.toLowerCase() : root;
      // Resolve and check the absolute target BEFORE any recursive delete.
      if (normalized != allowed &&
          normalized.startsWith('$allowed${Platform.pathSeparator}')) {
        await Directory(resolved).delete(recursive: true);
      }
    } catch (_) {
      /* Preserve a partial bundle if cleanup is unavailable. */
    }
  }
}
