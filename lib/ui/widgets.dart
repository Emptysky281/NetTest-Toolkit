// Reusable form widgets and the live log view.
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'theme.dart';

class NumField extends StatefulWidget {
  const NumField(
    this.label,
    this.value,
    this.onChanged, {
    super.key,
    this.isInt = false,
    this.min = 0,
    this.max = 1e9,
    this.width = 96,
  });
  final String label;
  final num value;
  final ValueChanged<num> onChanged;
  final bool isInt;
  final num min, max;
  final double width;
  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  late final TextEditingController c = TextEditingController(
    text: _fmt(widget.value),
  );
  late num _lastValid = widget.value;
  @override
  void didUpdateWidget(NumField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && widget.value != _lastValid) {
      _lastValid = widget.value;
      c.text = _fmt(_lastValid);
    }
  }

  String _fmt(num v) => widget.isInt
      ? v.toInt().toString()
      : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    child: Focus(
      onFocusChange: (focused) {
        if (!focused && mounted) c.text = _fmt(_lastValid);
      },
      child: TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: !widget.isInt),
        inputFormatters: [
          FilteringTextInputFormatter.allow(
            RegExp(widget.isInt ? r'[0-9]' : r'[0-9.]'),
          ),
        ],
        decoration: InputDecoration(
          labelText: widget.label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (s) {
          final v = widget.isInt ? int.tryParse(s) : double.tryParse(s);
          if (v != null) {
            _lastValid = v.clamp(widget.min, widget.max);
            widget.onChanged(_lastValid);
          }
        },
      ),
    ),
  );
}

class TextIn extends StatefulWidget {
  const TextIn(
    this.label,
    this.value,
    this.onChanged, {
    super.key,
    this.width,
    this.lines = 1,
    this.mono = false,
    this.obscure = false,
    this.hint,
    this.keyboard,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final double? width;
  final int lines;
  final bool mono, obscure;
  final String? hint;
  final TextInputType? keyboard;
  @override
  State<TextIn> createState() => _TextInState();
}

class _TextInState extends State<TextIn> {
  late final TextEditingController c = TextEditingController(
    text: widget.value,
  );

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TextIn old) {
    super.didUpdateWidget(old);
    if (widget.value != c.text && widget.value != old.value) {
      c.text = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = TextField(
      controller: c,
      maxLines: widget.lines,
      minLines: 1,
      obscureText: widget.obscure,
      keyboardType:
          widget.keyboard ??
          (widget.lines > 1 ? TextInputType.multiline : TextInputType.text),
      autocorrect: false,
      enableSuggestions: false,
      style: widget.mono ? mono(size: 13) : null,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: widget.onChanged,
    );
    return widget.width == null ? f : SizedBox(width: widget.width, child: f);
  }
}

class Check extends StatelessWidget {
  const Check(this.label, this.value, this.onChanged, {super.key});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => onChanged(!value),
    borderRadius: BorderRadius.circular(6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          visualDensity: VisualDensity.compact,
        ),
        Flexible(child: Text(label)),
        const SizedBox(width: 6),
      ],
    ),
  );
}

class Drop<T> extends StatelessWidget {
  const Drop(
    this.label,
    this.value,
    this.items,
    this.onChanged, {
    super.key,
    this.width = 120,
    this.itemLabel,
  });
  final String label;
  final T value;
  final List<T> items;
  final ValueChanged<T> onChanged;
  final double width;

  /// Text shown for an item (default: its toString).
  final String Function(T)? itemLabel;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: DropdownButtonFormField<T>(
      initialValue: value,
      isDense: true,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final i in items)
          DropdownMenuItem(value: i, child: Text(itemLabel?.call(i) ?? '$i')),
      ],
      onChanged: (v) => onChanged(v ?? value),
    ),
  );
}

/// This page's own target URL: type it, or pick from the shared URL history. Shows the outbound mode too.
class PageUrl extends StatelessWidget {
  const PageUrl(
    this.st,
    this.value,
    this.onChanged, {
    super.key,
    this.label = '目标 URL',
    this.hint,
  });
  final AppState st;
  final String value;
  final ValueChanged<String> onChanged;
  final String label;
  final String? hint;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: st.historyVersion,
    builder: (c, _, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UrlCombo(
          value,
          st.history,
          onChanged,
          label: label,
          hint: hint ?? 'http://host:port/path 或 https://...',
        ),
        const SizedBox(height: 6),
        const Text(
          '仅用于本页 · 下拉选择共享历史',
          style: TextStyle(fontSize: 12, color: kMuted),
        ),
      ],
    ),
  );
}

/// URL box: type freely, or open the list to pick from the URL history.
class UrlCombo extends StatefulWidget {
  const UrlCombo(
    this.value,
    this.history,
    this.onChanged, {
    super.key,
    this.label,
    this.hint,
  });
  final String value;
  final List<String> history;
  final ValueChanged<String> onChanged;
  final String? label, hint;
  @override
  State<UrlCombo> createState() => _UrlComboState();
}

class _UrlComboState extends State<UrlCombo> {
  late final TextEditingController c = TextEditingController(text: widget.value)
    ..addListener(_changed);
  String _last = '';

  void _changed() {
    if (c.text == _last) return;
    _last = c.text;
    widget.onChanged(c.text);
  }

  @override
  void initState() {
    super.initState();
    _last = widget.value;
  }

  @override
  void didUpdateWidget(UrlCombo old) {
    super.didUpdateWidget(old);
    if (widget.value != c.text.trim() && widget.value != old.value) {
      _last = widget.value; // External selection is not a keyboard edit.
      c.text = widget.value;
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DropdownMenu<String>(
    controller: c,
    expandedInsets: EdgeInsets.zero,
    requestFocusOnTap: true,
    enableFilter: false,
    menuHeight: 320,
    label: widget.label == null ? null : Text(widget.label!),
    hintText: widget.hint,
    keyboardType: TextInputType.url,
    textStyle: const TextStyle(fontSize: 14),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      border: OutlineInputBorder(),
    ),
    dropdownMenuEntries: [
      for (final h in widget.history) DropdownMenuEntry(value: h, label: h),
    ],
    onSelected: (v) {
      if (v != null) c.text = v;
    },
  );
}

/// Custom payload box with the history built in: the history button inside the box puts the chosen
/// entry into this same box, so what is shown is exactly what will be sent.
class PayloadField extends StatefulWidget {
  const PayloadField(
    this.st,
    this.label,
    this.value,
    this.onChanged, {
    super.key,
    this.hint,
    this.lines = 2,
  });
  final AppState st;
  final String label, value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final int lines;
  @override
  State<PayloadField> createState() => _PayloadFieldState();
}

class _PayloadFieldState extends State<PayloadField> {
  late final TextEditingController c = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(PayloadField old) {
    super.didUpdateWidget(old);
    if (widget.value != c.text) c.text = widget.value;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _set(String v) {
    c.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: c,
    maxLines: widget.lines,
    minLines: 1,
    keyboardType: TextInputType.multiline,
    autocorrect: false,
    enableSuggestions: false,
    style: mono(size: 13),
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      isDense: true,
      border: const OutlineInputBorder(),
      suffixIcon: ValueListenableBuilder(
        valueListenable: widget.st.historyVersion,
        builder: (ctx, _, _) {
          final h = widget.st.payloadHistory;
          return MenuAnchor(
            builder: (context, controller, child) => IconButton(
              tooltip: h.isEmpty ? '载荷历史(空)：运行后自动记入' : '从载荷历史选择 (${h.length})',
              onPressed: h.isEmpty
                  ? null
                  : () {
                      if (controller.isOpen) {
                        controller.close();
                      } else {
                        controller.open();
                      }
                    },
              icon: const Icon(Icons.history),
            ),
            menuChildren: [
              // Bind the actual value, never the changing index of a peer's list.
              for (final value in h)
                MenuItemButton(
                  onPressed: () => _set(value),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(440.0, MediaQuery.sizeOf(ctx).width - 72),
                    ),
                    child: Text(
                      value.replaceAll('\n', ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mono(size: 13),
                    ),
                  ),
                ),
              if (h.isEmpty)
                const MenuItemButton(child: Text('载荷历史为空'))
              else
                MenuItemButton(
                  leadingIcon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      '清空载荷历史',
                      '清空所有窗口的载荷历史？已填写的正文不会改变。',
                    )) {
                      await widget.st.clearPayloadHistory();
                    }
                  },
                  child: const Text('清空载荷历史'),
                ),
            ],
          );
        },
      ),
    ),
    onChanged: widget.onChanged,
  );
}

Widget wrapRow(List<Widget> children) => Wrap(
  spacing: 8,
  runSpacing: 10,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);

Widget section(String title, List<Widget> children) => Container(
  margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
  padding: const EdgeInsets.all(16),
  decoration: cardDecoration(),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(
            switch (title) {
              'URL 历史' => Icons.history,
              '超时与证书' => Icons.verified_user_outlined,
              '出站方式' => Icons.route_outlined,
              '保存' => Icons.folder_outlined,
              _ => Icons.tune,
            },
            color: kSeed,
            size: 19,
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 15,
              color: kInk,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      ...children,
    ],
  ),
);

/// A function page: options on top (scrollable, collapsible to one line), an
/// always-visible action bar, an optional list and the page's live log.
/// The options height and the list/log split are dragged with the bars between
/// them (double-click a grip to reset) and are remembered per page.
class SplitPage extends StatefulWidget {
  const SplitPage({
    super.key,
    required this.top,
    required this.st,
    this.maxFraction = 0.55,
    this.middle,
    this.actions,
    this.logSrc,
    this.summary,
  });
  final Widget top;

  /// The log area shows only this page's entries; the 日志 page shows all of them.
  final LogSrc? logSrc;
  final Widget? middle;

  /// Always-visible bar below the scrollable options.
  final Widget? actions;
  final AppState st;

  /// Default maximum height share of the options (shorter options use less).
  final double maxFraction;

  /// Shown in place of the options while they are collapsed.
  final String Function()? summary;

  /// Default share of the list in list + log.
  static const midDefault = 0.6;

  /// Space always left for the action bar, list and log below the options.
  static const minRest = 160.0;
  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  final _topKey = GlobalKey(), _contentKey = GlobalKey();
  final _midKey = GlobalKey(), _logKey = GlobalKey();
  double _total = 0, _drag = 0, _area = 0, _before = 0;

  AppState get st => widget.st;
  String get _id => widget.logSrc?.name ?? 'page';
  String get _topKeyName => '$_id.top';
  String get _midKeyName => '$_id.mid';
  bool get _collapsed => st.collapsedPanels.contains(_id);
  double get _topShare => st.layout[_topKeyName] ?? widget.maxFraction;
  double get _midShare =>
      (st.layout[_midKeyName] ?? SplitPage.midDefault).clamp(0.1, 0.9);

  static double _h(GlobalKey k) =>
      (k.currentContext?.findRenderObject() as RenderBox?)?.size.height ?? 0;

  void _setCollapsed(bool v) => setState(() => st.setPanelCollapsed(_id, v));

  // ---- options height
  void _topStart() {
    _before = _topShare;
    if (_collapsed) {
      st.setPanelCollapsed(_id, false);
      _drag = 0;
      st.setLayout(_topKeyName, 0);
    } else {
      _drag = _h(_topKey);
    }
    setState(() {});
  }

  void _topUpdate(double dy) {
    if (_total <= 0) return;
    // Never taller than the options themselves, so the bar follows the pointer.
    final content = _h(_contentKey);
    final limit = max(0.0, _total - SplitPage.minRest);
    _drag = (_drag + dy).clamp(0.0, content > 0 ? min(content, limit) : limit);
    setState(() => st.setLayout(_topKeyName, _drag / _total));
  }

  void _topEnd() {
    if (_drag < 40) {
      // Dragged (almost) shut: collapse, and reopen later at the earlier size.
      setState(() {
        st.setLayout(
          _topKeyName,
          _before > 0.05 ? _before : widget.maxFraction,
        );
        st.setPanelCollapsed(_id, true);
      });
    }
  }

  void _topReset() => setState(() {
    st.resetLayout(_topKeyName);
    st.setPanelCollapsed(_id, false);
  });

  // ---- list / log split
  void _midStart() {
    _drag = _h(_midKey);
    _area = _drag + _h(_logKey);
  }

  void _midUpdate(double dy) {
    if (_area <= 0) return;
    _drag = (_drag + dy).clamp(_area * 0.1, _area * 0.9);
    setState(() => st.setLayout(_midKeyName, _drag / _area));
  }

  Widget _optionsBar(bool allowColumns) {
    final summary = _collapsed ? widget.summary?.call() ?? '' : '';
    const small = TextStyle(fontSize: 12, color: Colors.black54);
    return _DragBar(
      key: ValueKey('options-bar-$_id'),
      height: 28,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      onStart: _topStart,
      onUpdate: _topUpdate,
      onEnd: _topEnd,
      onReset: _topReset,
      tooltip: '拖动调整参数区高度，拖到顶部可收起；双击恢复默认',
      left: _collapsed
          ? Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                summary.isEmpty ? '参数已收起' : summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            )
          : allowColumns
          ? Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => st.setLayout('$_id.columns', 1)),
                icon: const Icon(Icons.view_column_outlined, size: 16),
                label: const Text('左右布局', style: small),
              ),
            )
          : null,
      right: TextButton.icon(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: Theme.of(context).textTheme.labelMedium,
        ),
        onPressed: () => _setCollapsed(!_collapsed),
        icon: Icon(
          _collapsed ? Icons.unfold_more : Icons.unfold_less,
          size: 16,
        ),
        label: Text(_collapsed ? '展开参数' : '收起参数'),
      ),
    );
  }

  Widget _actions() => Material(
    color: Colors.white,
    child: Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: kCardBorder)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: widget.actions,
    ),
  );

  List<Widget> _output(int mid) => [
    if (widget.middle != null) ...[
      Expanded(
        flex: mid,
        child: Material(
          key: _midKey,
          color: Colors.white,
          child: widget.middle!,
        ),
      ),
      _DragBar(
        key: ValueKey('split-bar-$_id'),
        height: 10,
        color: kBg,
        onStart: _midStart,
        onUpdate: _midUpdate,
        onReset: () => setState(() => st.resetLayout(_midKeyName)),
        tooltip: '拖动调整列表和日志的高度；双击恢复默认',
      ),
    ],
    Expanded(
      flex: 1000 - mid,
      child: _Console(st, widget.logSrc, key: _logKey),
    ),
  ];

  Widget _columns(int mid, BoxConstraints box) {
    final width = box.maxWidth;
    final key = '$_id.width';
    final left = (width * (st.layout[key] ?? 0.46)).clamp(394.0, width - 394);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: left,
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  height: 46,
                  padding: const EdgeInsets.only(left: 14, right: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.tune_rounded, color: kSeed, size: 18),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '测试配置',
                          style: TextStyle(
                            color: kInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '上下布局',
                        icon: const Icon(Icons.view_agenda_outlined, size: 18),
                        onPressed: () =>
                            setState(() => st.setLayout('$_id.columns', 0)),
                      ),
                      TextButton.icon(
                        onPressed: () => _setCollapsed(true),
                        icon: const Icon(Icons.chevron_left, size: 16),
                        label: const Text('收起参数'),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    primary: false,
                    child: KeyedSubtree(key: _contentKey, child: widget.top),
                  ),
                ),
                if (widget.actions != null) _actions(),
              ],
            ),
          ),
        ),
        MouseRegion(
          key: ValueKey('width-grip-$_id'),
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () => setState(() => st.resetLayout(key)),
            onHorizontalDragStart: (_) => _drag = left,
            onHorizontalDragUpdate: (d) {
              _drag = (_drag + d.delta.dx).clamp(394.0, width - 394);
              setState(() => st.setLayout(key, _drag / width));
            },
            child: const SizedBox(
              width: 12,
              child: Center(
                child: ColoredBox(
                  color: Color(0xFFBBC9D1),
                  child: SizedBox(width: 3, height: 36),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Column(children: _output(mid)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      _total = box.maxHeight;
      final topMax = min(
        _total * _topShare,
        max(0.0, _total - SplitPage.minRest),
      );
      final mid = (_midShare * 1000).round();
      final allowColumns = box.maxWidth >= 850 && box.maxHeight >= 520;
      if (allowColumns && !_collapsed && st.layout['$_id.columns'] != 0) {
        return _columns(mid, box);
      }
      return Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(box.maxWidth >= 700 ? 12 : 0),
        child: Column(
          children: [
            Offstage(
              offstage: _collapsed,
              child: ConstrainedBox(
                key: _topKey,
                constraints: BoxConstraints(maxHeight: topMax),
                child: SingleChildScrollView(
                  primary: false,
                  child: KeyedSubtree(key: _contentKey, child: widget.top),
                ),
              ),
            ),
            _optionsBar(allowColumns),
            if (widget.actions != null) _actions(),
            ..._output(mid),
          ],
        ),
      );
    },
  );
}

class _Console extends StatelessWidget {
  const _Console(this.st, this.src, {super.key});
  final AppState st;
  final LogSrc? src;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final view = LogView(st, src: src);
      if (box.maxHeight < 110) return view;
      return Column(
        children: [
          Container(
            height: 38,
            color: kLogBar,
            padding: const EdgeInsets.only(left: 14, right: 6),
            child: Row(
              children: [
                const Icon(
                  Icons.terminal_rounded,
                  size: 18,
                  color: Color(0xFF71EBD2),
                ),
                const SizedBox(width: 8),
                const Text(
                  '实时日志',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder(
                  valueListenable: st.logVersion,
                  builder: (_, _, _) => Text(
                    '${st.logsFor(src).length} 条',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '保存本页日志',
                  color: Colors.white70,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  onPressed: () => st.saveLog(src),
                ),
                IconButton(
                  tooltip: '清空本页日志',
                  color: Colors.white70,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => st.clearLog(src),
                ),
              ],
            ),
          ),
          Expanded(child: view),
        ],
      );
    },
  );
}

class _DragBar extends StatelessWidget {
  const _DragBar({
    super.key,
    required this.height,
    required this.color,
    required this.onStart,
    required this.onUpdate,
    required this.onReset,
    required this.tooltip,
    this.onEnd,
    this.left,
    this.right,
  });
  final double height;
  final Color color;
  final VoidCallback onStart, onReset;
  final VoidCallback? onEnd;
  final ValueChanged<double> onUpdate;
  final String tooltip;
  final Widget? left, right;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.resizeRow,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Count the movement from the press, so the bar stays under the pointer
      // instead of lagging by the drag slop (noticeable with touch).
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) => onStart(),
      onVerticalDragUpdate: (d) => onUpdate(d.delta.dy),
      onVerticalDragEnd: (_) => onEnd?.call(),
      child: Container(
        height: height,
        color: color,
        child: Row(
          children: [
            Expanded(child: left ?? const SizedBox.shrink()),
            Tooltip(
              message: tooltip,
              waitDuration: const Duration(milliseconds: 600),
              // Double-tap only on the grip, so taps on the buttons stay instant.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: onReset,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: max(0.0, (height - 4) / 2),
                  ),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: right ?? const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

const kindColors = {
  'tx': Color(0xFF4FC1FF),
  'rx': Color(0xFFB5CEA8),
  'err': Color(0xFFF48771),
  'state': Color(0xFFDCDCAA),
  'close': Color(0xFFDCDCAA),
  'http': Color(0xFFC586C0),
  'info': Color(0xFF9CDCFE),
  'done': Color(0xFFC586C0),
  'tls': Color(0xFFCE9178),
};

class LogView extends StatefulWidget {
  const LogView(this.st, {super.key, this.src});
  final AppState st;

  /// null = every entry (日志 page); otherwise only entries from that function page.
  final LogSrc? src;
  @override
  State<LogView> createState() => _LogViewState();
}

// The live tail is a real zero-offset boundary, not an estimated maxScrollExtent.
// Correct during layout so resizing/rebasing cannot paint an intermediate jump.
class _LogScrollController extends ScrollController {
  _LogScrollController(this.pinToTail) : super(keepScrollOffset: false);
  final bool Function() pinToTail;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _LogScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    pinToTail: pinToTail,
  );
}

class _LogScrollPosition extends ScrollPositionWithSingleContext {
  _LogScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.pinToTail,
  }) : super(initialPixels: 0, keepScrollOffset: false);
  final bool Function() pinToTail;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (pinToTail() && pixels != 0) {
      correctPixels(0);
      return false;
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

class _LogViewState extends State<LogView> {
  late final sc = _LogScrollController(() => _pinToTail);
  Key _tailKey = UniqueKey();
  LogItem? _anchor;
  bool _following = true, _userScrolling = false, _pinToTail = true;
  late bool _autoScroll = widget.st.autoscroll;

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.st != widget.st || oldWidget.src != widget.src) {
      _anchor = null;
      _following = true;
      _userScrolling = false;
      _autoScroll = widget.st.autoscroll;
    }
  }

  bool _onScroll(ScrollNotification notification) {
    // A payload's horizontal scrolling must not pause vertical tail-following.
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification) {
      _userScrolling = true;
      _pinToTail = false;
    } else if (notification is ScrollUpdateNotification && _userScrolling) {
      _following = notification.metrics.extentAfter <= 40;
    } else if (notification is ScrollEndNotification) {
      _userScrolling = false;
      _following = notification.metrics.extentAfter <= 40;
      if (_following && widget.st.autoscroll) setState(() {});
    }
    return false;
  }

  Widget _logList(List<LogItem> source) {
    // Freeze each delegate's data until the next logVersion, including on cap
    // eviction. Keys and the split anchor preserve the history being browsed.
    final logs = List<LogItem>.of(source, growable: false);
    final enabled = widget.st.autoscroll;
    if (enabled && !_autoScroll) _following = true;
    _autoScroll = enabled;
    if (logs.isEmpty) {
      _anchor = null;
      _following = true;
      _userScrolling = false;
      _pinToTail = false;
      return Center(
        child: Text(
          widget.src == null ? '暂无日志' : '等待连接事件…',
          style: const TextStyle(color: Colors.white38),
        ),
      );
    }

    final previousAnchor = _anchor;
    _pinToTail = enabled && _following && !_userScrolling;
    if (_anchor == null || _pinToTail) _anchor = logs.last;
    final indices = {for (var i = 0; i < logs.length; i++) logs[i]: i};
    // If the user's entire anchor was evicted, clamp to the oldest surviving
    // content rather than silently returning to live output.
    if (!indices.containsKey(_anchor)) _anchor = logs.first;
    final split = indices[_anchor]! + 1;
    if (!identical(previousAnchor, _anchor)) {
      // A changed zero boundary is a new coordinate system. Do not let a
      // SliverList reuse stale layout offsets and counteract the tail correction.
      _tailKey = UniqueKey();
    }

    int? childIndex(Key key, bool before) {
      if (key is! ObjectKey) return null;
      final index = indices[key.value];
      if (index == null || (before ? index >= split : index < split)) {
        return null;
      }
      return before ? split - index - 1 : index - split;
    }

    Widget entry(int index) =>
        KeyedSubtree(key: ObjectKey(logs[index]), child: _row(logs[index]));
    return SelectionArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            controller: sc,
            primary: false,
            anchor: 1,
            center: _tailKey,
            semanticChildCount: logs.length,
            slivers: [
              // History grows upwards; zero stays at the bottom of the panel.
              SliverList(
                key: ObjectKey(_anchor),
                delegate: SliverChildBuilderDelegate(
                  (c, i) => entry(split - i - 1),
                  childCount: split,
                  findChildIndexCallback: (key) => childIndex(key, true),
                  semanticIndexCallback: (_, i) => split - i - 1,
                ),
              ),
              // While paused, keep the boundary fixed. New logs grow BELOW it,
              // leaving the visible history unmoved, even when old logs expire.
              SliverList(
                key: _tailKey,
                delegate: SliverChildBuilderDelegate(
                  (c, i) => entry(split + i),
                  childCount: logs.length - split,
                  findChildIndexCallback: (key) => childIndex(key, false),
                  semanticIndexOffset: split,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: kLogBg,
    child: ValueListenableBuilder(
      valueListenable: widget.st.logVersion,
      builder: (c, _, _) => _logList(widget.st.logsFor(widget.src)),
    ),
  );

  Widget _row(LogItem l) {
    final st = widget.st;
    final pt = st.showPayload ? AppState.payloadText(l, st.showHex) : null;
    final lineStyle = mono(size: 12, height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppState.head(l),
            style: lineStyle.copyWith(
              color: kindColors[l.e.kind] ?? Colors.white70,
            ),
          ),
          if (pt != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Padding(
                padding: const EdgeInsets.only(left: 18),
                child: Text(
                  pt,
                  style: lineStyle.copyWith(color: const Color(0xFFA5B7C8)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
