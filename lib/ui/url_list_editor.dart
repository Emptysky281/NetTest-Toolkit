import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// One row per connection (multi) or resource (reuse). Only visible rows
/// own dropdown controllers, even when a large plan was restored from disk.
class UrlListEditor extends StatefulWidget {
  const UrlListEditor(this.st, {super.key, this.reuse = false});
  final AppState st;
  final bool reuse;

  @override
  State<UrlListEditor> createState() => UrlListEditorState();
}

class UrlListEditorState extends State<UrlListEditor> {
  static const _extent = 56.0;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _view = GlobalKey();
  int? _invalid;
  int _revision = 0;
  AppState get st => widget.st;
  bool get reuse => widget.reuse;
  int get _count => reuse ? st.reuse.urls.length : st.mCount;
  int get _limit => reuse ? 500 : AppState.maxConnections;
  String _at(int i) => reuse ? st.reuse.urlAt(i) : st.mUrlAt(i);
  List<String> get _values => reuse
      ? st.reuse.nonEmptyUrls()
      : st.effectiveMultiUrls().where((s) => s.isNotEmpty).toList();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(
        (index * _extent).clamp(0, _scroll.position.maxScrollExtent),
      );
      final view = _view.currentContext;
      if (view != null) Scrollable.ensureVisible(view, alignment: 0.15);
    });
  }

  void insertHistory(String url) {
    var index = 0;
    while (index < _count && _at(index).isNotEmpty) {
      index++;
    }
    if (index >= _limit) return st.toast('最多支持 $_limit 条链接');
    _edit(() {
      if (reuse) {
        st.reuse.setUrl(index, url);
      } else {
        if (index == _count) st.addMultiRow();
        st.setMUrl(index, url);
      }
    }, reveal: index);
  }

  void showIssue(int index) {
    setState(() => _invalid = index);
    _reveal(index);
  }

  void _edit(VoidCallback change, {int? reveal}) {
    setState(() {
      change();
      _invalid = null;
      _revision++;
    });
    if (reveal != null) _reveal(reveal);
  }

  void _add() {
    final index = _count;
    _edit(() {
      if (reuse) {
        st.reuse.addUrl();
      } else {
        st.addMultiRow();
      }
    }, reveal: index);
  }

  void _remove(int i) => _edit(() {
    if (reuse) {
      st.reuse.removeUrl(i);
    } else {
      st.removeMultiRow(i);
    }
  });

  Future<void> _paste() async {
    final result = await showDialog<(List<String>, bool)>(
      context: context,
      builder: (_) => _PasteUrlsDialog(
        reuse: reuse,
        existing: _values.length,
        limit: _limit,
      ),
    );
    if (result == null || !mounted) return;
    final (lines, append) = result;
    final next = [if (append) ..._values, ...lines];
    _edit(() {
      if (reuse) {
        st.reuse.setUrlsFromText(next.join('\n'));
      } else {
        st.replaceMultiUrls(next);
      }
    }, reveal: next.length - lines.length);
  }

  Future<void> _clear() async {
    if (_values.isNotEmpty &&
        !await confirm(context, '清空链接', '清空本页链接？不会清除 URL 历史或之前的测试结果。')) {
      return;
    }
    if (!mounted) return;
    _edit(
      () => reuse ? st.reuse.clearUrls() : st.replaceMultiUrls(['', '']),
      reveal: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filled = _values.length;
    final colors = Theme.of(context).colorScheme;
    final title = reuse ? '复用请求链接（$filled 条有效）' : '连接地址  $filled / $_count';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
            OutlinedButton.icon(
              onPressed: _count < _limit ? _add : null,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('添加链接'),
            ),
            OutlinedButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.content_paste, size: 16),
              label: const Text('批量粘贴'),
            ),
            if (!reuse) ...[
              NumField(
                '连接总数',
                st.mCount,
                (v) => setState(() {
                  st.mCount = v.toInt();
                  _invalid = null;
                }),
                key: ValueKey('count-$_revision'),
                isInt: true,
                min: 1,
                max: _limit,
                width: 88,
              ),
              TextButton(
                onPressed: _at(0).isEmpty || filled == _count
                    ? null
                    : () => _edit(() {
                        for (var i = 1; i < _count; i++) {
                          if (_at(i).isEmpty) st.setMUrl(i, _at(0));
                        }
                      }),
                child: const Text('用首行补空'),
              ),
            ],
            IconButton(
              tooltip: '复制已填链接',
              onPressed: filled == 0
                  ? null
                  : () async {
                      await Clipboard.setData(
                        ClipboardData(text: _values.join('\n')),
                      );
                      if (mounted) st.toast('已复制 $filled 条链接');
                    },
              icon: const Icon(Icons.copy_all_outlined, size: 19),
            ),
            PopupMenuButton<String>(
              tooltip: '更多链接操作',
              onSelected: (choice) async {
                if (choice == 'clear') return _clear();
                if (await confirm(
                      context,
                      '用首行填充全部',
                      '用第 1 行替换其余 ${_count - 1} 条链接？',
                    ) &&
                    mounted) {
                  _edit(
                    () => st.replaceMultiUrls(List.filled(_count, _at(0))),
                    reveal: 0,
                  );
                }
              },
              itemBuilder: (_) => [
                if (!reuse)
                  PopupMenuItem(
                    value: 'fill',
                    enabled: _at(0).isNotEmpty && _count > 1,
                    child: const Text('用首行填充全部'),
                  ),
                const PopupMenuItem(value: 'clear', child: Text('清空链接')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          key: _view,
          height: math.min(_count, 3) * _extent,
          child: ValueListenableBuilder(
            valueListenable: st.historyVersion,
            builder: (_, _, _) => Scrollbar(
              controller: _scroll,
              thumbVisibility: _count > 3,
              child: ListView.builder(
                controller: _scroll,
                primary: false,
                itemExtent: _extent,
                itemCount: _count,
                padding: EdgeInsets.only(right: _count > 3 ? 10 : 0),
                itemBuilder: (context, i) => _row(i),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          reuse ? '单条连接顺序请求 · 后续可填 /路径' : '每行一条连接 · 可重复或批量粘贴',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _row(int i) {
    final invalid = i == _invalid;
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      key: ValueKey('url-$_revision-$i'),
      color: invalid ? colors.errorContainer : Colors.transparent,
      child: Row(
        children: [
          SizedBox(
            width: _count > 999 ? 44 : 32,
            child: Text(
              '#${i + 1}',
              style: TextStyle(
                fontSize: 12,
                color: invalid ? colors.error : colors.primary,
              ),
            ),
          ),
          Expanded(
            child: UrlCombo(
              _at(i),
              st.history,
              (v) {
                final changed = _at(i).isEmpty != v.trim().isEmpty;
                if (reuse) {
                  st.reuse.setUrl(i, v);
                } else {
                  st.setMUrl(i, v);
                }
                if (changed || invalid) {
                  setState(() {
                    if (invalid) _invalid = null;
                  });
                }
              },
              hint: reuse && i > 0 ? '完整 URL 或 /路径' : 'https://host/path',
              label: reuse && i == 0 ? '链接 #1（决定建连目标）' : null,
            ),
          ),
          if (reuse) ...[
            IconButton(
              tooltip: '上移',
              onPressed: i == 0
                  ? null
                  : () => _edit(() => st.reuse.moveUrl(i, -1), reveal: i - 1),
              icon: const Icon(Icons.arrow_upward, size: 17),
            ),
            IconButton(
              tooltip: '下移',
              onPressed: i + 1 == _count
                  ? null
                  : () => _edit(() => st.reuse.moveUrl(i, 1), reveal: i + 1),
              icon: const Icon(Icons.arrow_downward, size: 17),
            ),
          ],
          IconButton(
            tooltip: '删除此行',
            onPressed: _count == 1 ? null : () => _remove(i),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

class _PasteUrlsDialog extends StatefulWidget {
  const _PasteUrlsDialog({
    required this.reuse,
    required this.existing,
    required this.limit,
  });
  final bool reuse;
  final int existing, limit;
  @override
  State<_PasteUrlsDialog> createState() => _PasteUrlsDialogState();
}

class _PasteUrlsDialogState extends State<_PasteUrlsDialog> {
  List<String> _lines = [];
  bool _append = false;
  @override
  Widget build(BuildContext context) {
    final total = _lines.length + (_append ? widget.existing : 0);
    final over = total > widget.limit;
    return AlertDialog(
      title: const Text('批量粘贴链接'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.reuse
                    ? '每行一个 URL，后续可用 /路径。空行会忽略。'
                    : '每行一条连接，保留重复链接，忽略空行。连接总数自动更新。',
              ),
              const SizedBox(height: 12),
              TextField(
                maxLines: 8,
                minLines: 4,
                autofocus: true,
                autocorrect: false,
                style: mono(size: 13),
                decoration: const InputDecoration(
                  hintText: 'https://example.com/a\nhttps://example.com/b',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (text) => setState(
                  () => _lines = const LineSplitter()
                      .convert(text)
                      .map((l) => l.trim())
                      .where((l) => l.isNotEmpty)
                      .toList(),
                ),
              ),
              Check(
                '追加到现有列表末尾（不勾选则替换）',
                _append,
                (v) => setState(() => _append = v),
              ),
              Text(
                '共 $total 条，最多 ${widget.limit} 条',
                style: TextStyle(
                  color: over ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: over || _lines.isEmpty
              ? null
              : () => Navigator.pop(context, (_lines, _append)),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
