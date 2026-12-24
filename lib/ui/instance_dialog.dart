import 'dart:io';

import 'package:flutter/material.dart';

import '../core/instance.dart';
import '../core/util.dart';
import 'app_state.dart';

class NamedInstanceButton extends StatelessWidget {
  const NamedInstanceButton(this.state, {super.key});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    if (!state.supportsNamedInstances) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: state.status,
      builder: (context, _, _) => TextButton.icon(
        onPressed: state.launchingInstance
            ? null
            : () => showNamedInstanceDialog(context, state),
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text('多开'),
      ),
    );
  }
}

Future<InstanceLaunchResult?> showNamedInstanceDialog(
  BuildContext context,
  AppState state,
) => showDialog<InstanceLaunchResult>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _NamedInstanceDialog(state),
);

class _NamedInstanceDialog extends StatefulWidget {
  const _NamedInstanceDialog(this.state);
  final AppState state;
  @override
  State<_NamedInstanceDialog> createState() => _NamedInstanceDialogState();
}

class _NamedInstanceDialogState extends State<_NamedInstanceDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.state.suggestedInstanceName,
  );
  bool _copySettings = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Clean up instances closed since the last pass and refresh the numbers below.
    widget.state.cleanInstances();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _launch() async {
    if (!_form.currentState!.validate() || widget.state.launchingInstance) {
      return;
    }
    setState(() => _error = null);
    try {
      final result = await widget.state.launchNamedInstance(
        _name.text,
        copySettings: _copySettings,
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException ? e.message : '无法启动新实例：$e',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.state.status,
    builder: (context, _, _) {
      final busy = widget.state.launchingInstance;
      return PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('自定义进程名多开'),
          content: SizedBox(
            width: 490,
            child: SingleChildScrollView(
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      key: const ValueKey('instance-process-name'),
                      controller: _name,
                      enabled: !busy,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: '新实例进程名',
                        hintText: 'nettest_A（可不填 .exe）',
                        helperText: '最多 64 字符，只填名称，不填路径',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        try {
                          instanceExecutableName(value ?? '');
                          return null;
                        } on FormatException catch (e) {
                          return e.message;
                        }
                      },
                      onFieldSubmitted: busy ? null : (_) => _launch(),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('复制当前设置与表单'),
                      subtitle: const Text('URL 历史始终共享，载荷历史和清理选项也会同步'),
                      value: _copySettings,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => _copySettings = v ?? true),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '独立窗口，固定端口段默认关闭。进程名可在任务管理器「详细信息」中查看。',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Text('测试文件', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    ValueListenableBuilder(
                      valueListenable: _name,
                      builder: (_, value, _) {
                        var stem = '进程名';
                        try {
                          final file = instanceExecutableName(value.text);
                          stem = file.substring(0, file.length - 4);
                        } on FormatException {
                          /* Validation is shown on submit. */
                        }
                        final root = widget.state.instanceOutputRoot;
                        return SelectableText(
                          root.isEmpty
                              ? '请先在设置中填写保存目录'
                              : '$root${Platform.pathSeparator}$stem${Platform.pathSeparator}日期_时间_编号',
                          style: const TextStyle(fontSize: 13),
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '下载、CSV 和日志按启动时间分开保存。关闭实例不会删除，未保存时不建空目录。',
                      style: TextStyle(fontSize: 12),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.folder_open, size: 18),
                      label: const Text('打开多开结果目录'),
                      onPressed: () => widget.state.openOutputFolder(
                        widget.state.instanceOutputRoot,
                      ),
                    ),
                    _InstanceStorage(widget.state),
                    if (busy) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                      const SizedBox(height: 6),
                      const Text('正在准备独立运行文件…'),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      SelectableText(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: busy ? null : _launch,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('启动新实例'),
            ),
          ],
        ),
      );
    },
  );
}

/// Where the runtime copies go, what was cleaned, and the download files that
/// closed instances left behind (kept until the user deletes them here).
class _InstanceStorage extends StatelessWidget {
  const _InstanceStorage(this.state);
  final AppState state;

  Future<void> _openFolder() async {
    try {
      final dir = await state.instancesDir();
      await Directory(dir).create(recursive: true);
      await Process.run('explorer', [dir]);
    } catch (e) {
      state.toast('无法打开: $e');
    }
  }

  Future<void> _deleteDownloads(BuildContext context, InstanceCleanup r) async {
    if (!await confirm(
      context,
      '删除已关闭实例的下载',
      '仅删除旧版 ${r.keptDirs} 个临时目录中的 ${r.keptFiles} 个下载文件'
          '（${fmtSize(r.keptBytes)}）？运行中的实例不受影响，删除后无法恢复。',
    )) {
      return;
    }
    final done = await state.cleanInstances(deleteDownloads: true);
    if (done != null) {
      state.toast(
        '已删除 ${done.deletedFiles} 个下载文件，释放 ${fmtSize(done.freedBytes)}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 12, color: Colors.black54);
    final r = state.instanceStorage;
    final busy = state.cleaningInstances || state.launchingInstance;
    final lines = <String>[
      '主窗口退出时清理已关闭实例的临时程序和设置，保留测试文件。',
      if (state.cleaningInstances && r == null)
        '正在检查已关闭的实例…'
      else if (r != null)
        '运行中 ${r.running} 个'
            '${state.instancesRemoved > 0 ? '；本窗口已清理 ${state.instancesRemoved} 个，释放 ${fmtSize(state.instanceBytesFreed)}' : ''}'
            '${state.cleaningInstances ? '；正在检查…' : ''}',
    ];
    return Container(
      key: const ValueKey('instance-storage'),
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in lines) Text(l, style: small),
          if (r != null && r.keptDirs > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '旧版实例保留的下载：${r.keptDirs} 个目录，${r.keptFiles} 个文件，'
                '${fmtSize(r.keptBytes)}（下载文件不会自动删除）',
                style: small.copyWith(color: Colors.black87),
              ),
            ),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _openFolder,
                icon: const Icon(Icons.folder_open, size: 18),
                label: const Text('打开临时目录'),
              ),
              if (r != null && r.keptDirs > 0)
                TextButton.icon(
                  onPressed: busy ? null : () => _deleteDownloads(context, r),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('删除这些下载'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
