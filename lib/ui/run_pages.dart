import 'package:flutter/material.dart';

import '../core/runner.dart';
import 'app_state.dart';
import 'theme.dart';
import 'url_list_editor.dart';
import 'widgets.dart';

/// HTTP request options shared by single and multi pages.
class HttpOptsForm extends StatefulWidget {
  const HttpOptsForm(this.st, this.o, {super.key});
  final AppState st;
  final HttpOpts o;
  @override
  State<HttpOptsForm> createState() => _HttpOptsFormState();
}

class _HttpOptsFormState extends State<HttpOptsForm> {
  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        wrapRow([
          Drop('方法', o.method, httpMethods, (v) => o.method = v, width: 110),
          Check(
            'keep-alive',
            o.keepAlive,
            (v) => setState(() => o.keepAlive = v),
          ),
          NumField(
            '每连接请求数',
            o.requests,
            (v) => o.requests = v.toInt(),
            isInt: true,
            min: 1,
            max: 1000,
            width: 110,
          ),
          NumField(
            '请求间隔(s)',
            o.interval,
            (v) => o.interval = v.toDouble(),
            max: 60,
            width: 100,
          ),
          NumField(
            '保持(s)',
            o.hold,
            (v) => o.hold = v.toDouble(),
            max: 3600,
            width: 90,
          ),
          Check('请求分段发送', o.split, (v) => setState(() => o.split = v)),
          if (o.split)
            NumField(
              '段间延迟(s)',
              o.splitDelay,
              (v) => o.splitDelay = v.toDouble(),
              max: 30,
              width: 100,
            ),
        ]),
        if (o == widget.st.multi && o.keepAlive)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '保持 0 秒时连接会一直保留，直到停止或对端断开。空闲连接不占并发上限。',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        RequestContent(widget.st, o),
      ],
    );
  }
}

/// Keep optional HTTP data out of the main flow, but never hide configured
/// headers or a request body without indicating that they will be sent.
class RequestContent extends StatefulWidget {
  const RequestContent(this.st, this.fields, {super.key});
  final AppState st;
  final RequestFields fields;
  @override
  State<RequestContent> createState() => _RequestContentState();
}

class _RequestContentState extends State<RequestContent> {
  bool get _configured =>
      widget.fields.headers.isNotEmpty || widget.fields.payload.isNotEmpty;
  late bool _expanded = _configured;

  @override
  Widget build(BuildContext context) {
    final o = widget.fields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: () => setState(() => _expanded = !_expanded),
          icon: Icon(
            _expanded ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text('请求头与正文${!_expanded && _configured ? ' · 已设置' : ''}'),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          TextIn(
            '附加请求头（每行一个）',
            o.headers,
            (v) => o.headers = v,
            lines: 3,
            mono: true,
            hint: 'User-Agent: curl/8.0',
          ),
          const SizedBox(height: 10),
          PayloadField(
            widget.st,
            r'自定义载荷（正文，支持 \r \n \t \xNN）',
            o.payload,
            (v) => o.payload = v,
            hint: '留空不发正文，右侧按钮选历史',
          ),
        ],
      ],
    );
  }
}

class SinglePage extends StatelessWidget {
  const SinglePage(this.st, {super.key});
  final AppState st;
  @override
  Widget build(BuildContext context) => SplitPage(
    st: st,
    logSrc: LogSrc.single,
    summary: () => [
      '${st.single.method} ${_urlOrHint(st.single.url)}',
      if (st.single.requests > 1) '每连接 ${st.single.requests} 个请求',
      if (st.single.keepAlive) 'keep-alive',
      if (st.sNoTls) '不做 TLS',
    ].join(' · '),
    top: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageUrl(st, st.single.url, (v) => st.single.url = v.trim()),
          const SizedBox(height: 10),
          HttpOptsForm(st, st.single),
          const SizedBox(height: 4),
          _NoTlsCheck(st, single: true),
          const Divider(height: 28),
          ValueListenableBuilder(
            valueListenable: st.singleResult,
            builder: (_, row, _) => _ResultSummary(row),
          ),
        ],
      ),
    ),
    actions: ValueListenableBuilder(
      valueListenable: st.status,
      builder: (c, _, _) => wrapRow([
        FilledButton.icon(
          onPressed: st.singleBusy ? null : () => st.runSingle(),
          icon: const Icon(Icons.play_arrow),
          label: const Text('建立连接并请求'),
        ),
        OutlinedButton(
          onPressed: st.singleBusy
              ? null
              : () => st.runSingle(connectOnly: true),
          child: const Text('仅建立 TCP'),
        ),
        OutlinedButton.icon(
          onPressed: st.singleBusy ? () => st.stop(LogSrc.single) : null,
          icon: const Icon(Icons.stop),
          label: const Text('停止'),
        ),
      ]),
    ),
  );
}

class _ResultSummary extends StatelessWidget {
  const _ResultSummary(this.row);
  final RowData? row;
  @override
  Widget build(BuildContext context) {
    final r = row;
    final metrics = [
      ('DNS', r?.dns),
      ('TCP', r?.tcp),
      ('首字节', r?.ttfb),
      ('状态码', r?.codes),
      ('已发送', r?.tx),
      ('已接收', r?.rx),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.insights_rounded, color: kSeed, size: 19),
            const SizedBox(width: 8),
            const Text('连接概览', style: TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(
              r?.status ?? '尚未开始',
              style: TextStyle(
                color: r == null
                    ? kMuted
                    : r.error.isEmpty
                    ? kSeed
                    : Colors.red.shade700,
                fontSize: 12,
              ),
            ),
          ],
        ),
        if (r != null)
          Text(
            r.url,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono(size: 12, color: kMuted),
          ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: kBg,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              for (final (i, group) in [
                metrics.take(3),
                metrics.skip(3),
              ].indexed) ...[
                Row(
                  children: [
                    for (final (name, value) in group)
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontSize: 12,
                                color: kMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Tooltip(
                              message: value ?? '等待连接',
                              child: Text(
                                value ?? '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: mono(
                                  size: 14,
                                  color: kInk,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (i == 0)
                  const Divider(height: 20, indent: 14, endIndent: 14),
              ],
            ],
          ),
        ),
        if (r != null && r.error.isNotEmpty)
          SelectableText(
            r.error,
            style: TextStyle(color: Colors.red.shade700, fontSize: 12),
          ),
      ],
    );
  }
}

/// "Send right after the TCP handshake, no TLS" option, shared by the single and multi pages.
class _NoTlsCheck extends StatefulWidget {
  const _NoTlsCheck(this.st, {required this.single});
  final AppState st;
  final bool single;
  @override
  State<_NoTlsCheck> createState() => _NoTlsCheckState();
}

class _NoTlsCheckState extends State<_NoTlsCheck> {
  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final on = widget.single ? st.sNoTls : st.mNoTls;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Check(
          '仅 TCP 握手后直接发请求（不做 TLS 握手）',
          on,
          (v) => setState(() => widget.single ? st.sNoTls = v : st.mNoTls = v),
        ),
        if (on)
          const Padding(
            padding: EdgeInsets.only(top: 2, left: 8),
            child: Text(
              'https:// 的连接也不做 TLS 握手：TCP 握手完成后直接发送明文 HTTP 请求，端口和 Host 头不变。'
              '用于测试明文请求打到 TLS 端口、或被中间设备拦截时的表现。http:// 的连接不受影响。',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
      ],
    );
  }
}

class MultiPage extends StatefulWidget {
  const MultiPage(this.st, {super.key, this.editorKey});
  final GlobalKey<UrlListEditorState>? editorKey;
  final AppState st;
  @override
  State<MultiPage> createState() => _MultiPageState();
}

class _MultiPageState extends State<MultiPage> {
  late final _addresses = widget.editorKey ?? GlobalKey<UrlListEditorState>();

  void _start() {
    final st = widget.st;
    st.runMulti(
      context,
      onInvalid: (index) {
        setState(() => st.setPanelCollapsed('multi', false));
        _addresses.currentState?.showIssue(index);
      },
    );
  }

  String _summary() {
    final st = widget.st;
    final targets = st.effectiveMultiUrls().toSet()..remove('');
    return [
      '${st.multi.method} ${targets.length > 1 ? '${targets.length} 个不同 URL' : _urlOrHint(st.mUrlAt(0))}',
      '${st.mCount} 个连接',
      '并发 ${st.mConc}',
      if (st.multi.requests > 1) '每连接 ${st.multi.requests} 个请求',
      if (st.multi.keepAlive) 'keep-alive',
      if (st.mNoTls) '不做 TLS',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return SplitPage(
      st: st,
      logSrc: LogSrc.multi,
      maxFraction: MediaQuery.sizeOf(context).width >= 800 ? 0.52 : 0.42,
      summary: _summary,
      top: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UrlListEditor(st, key: _addresses),
            const Divider(height: 28),
            wrapRow([
              NumField(
                '并发上限',
                st.mConc,
                (v) => st.mConc = v.toInt(),
                isInt: true,
                min: 1,
                max: 1000,
                width: 90,
              ),
              NumField(
                '建连间隔(s)',
                st.mStagger,
                (v) => st.mStagger = v.toDouble(),
                max: 10,
                width: 100,
              ),
              Check(
                '日志显示每个连接的收发包',
                st.mVerbose,
                (v) => setState(() => st.mVerbose = v),
              ),
            ]),
            const SizedBox(height: 10),
            HttpOptsForm(st, st.multi),
            _NoTlsCheck(st, single: false),
          ],
        ),
      ),
      actions: ValueListenableBuilder(
        valueListenable: st.status,
        builder: (c, _, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            wrapRow([
              FilledButton.icon(
                onPressed: st.multiBusy ? null : _start,
                icon: const Icon(Icons.play_arrow),
                label: const Text('开始'),
              ),
              OutlinedButton.icon(
                onPressed: st.multiBusy ? () => st.stop(LogSrc.multi) : null,
                icon: const Icon(Icons.stop),
                label: const Text('停止'),
              ),
              OutlinedButton.icon(
                onPressed: st.exportCsv,
                icon: const Icon(Icons.table_view),
                label: const Text('导出 CSV'),
              ),
            ]),
            if (st.lastSummary != null) ...[
              const SizedBox(height: 4),
              RunSummary(st.lastSummary!),
            ],
          ],
        ),
      ),
      middle: _Rows(st),
    );
  }
}

String _urlOrHint(String url) => url.trim().isEmpty ? '（未填写 URL）' : url.trim();

/// The last run's result: one line by default, the full summary on request,
/// so it does not push the connection list down.
class RunSummary extends StatefulWidget {
  const RunSummary(this.summary, {super.key});
  final Map<String, Object?> summary;
  @override
  State<RunSummary> createState() => _RunSummaryState();
}

class _RunSummaryState extends State<RunSummary> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final metricsStyle = mono(size: 11.5);
    final text = widget.summary['text'] as String? ?? '';
    final short = widget.summary['short'] as String? ?? text.split('\n').first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('上次结果：', style: TextStyle(fontSize: 12)),
            Expanded(
              child: Text(
                short,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: metricsStyle,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: Theme.of(context).textTheme.labelMedium,
              ),
              onPressed: () => setState(() => _open = !_open),
              child: Text(_open ? '收起汇总' : '完整汇总'),
            ),
          ],
        ),
        if (_open)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: SingleChildScrollView(
              child: SelectableText(text, style: metricsStyle),
            ),
          ),
      ],
    );
  }
}

String fmtMs(double secs) {
  if (secs < 1) return '${(secs * 1000).toStringAsFixed(0)}ms';
  if (secs < 60) return '${secs.toStringAsFixed(1)}s';
  return '${(secs ~/ 60)}m${(secs % 60).toStringAsFixed(0)}s';
}

/// The 多连接 connection list (between the actions and the log). Follows the
/// newest connection while rows are added; scrolling away pauses following
/// until the user returns to the end or clicks 回到最新.
class _Rows extends StatefulWidget {
  const _Rows(this.st);
  final AppState st;
  static const _colors = {
    '完成': Colors.green,
    '失败': Colors.red,
    '保存失败': Colors.red,
    '已取消': Colors.blueGrey,
    '无响应': Colors.red,
    '部分': Colors.orange,
    '保持中': Colors.teal,
    '对端断开': Colors.deepOrange,
  };

  /// Header order: in progress first, then results.
  static const _order = [
    '连接中',
    '已建立',
    '传输中',
    '接收中',
    '保持中',
    '完成',
    '部分',
    '无响应',
    '失败',
    '保存失败',
    '对端断开',
    '已取消',
  ];

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  // No PageStorage restore: a new run starts from its own first row.
  final _sc = ScrollController(keepScrollOffset: false);

  /// 跟随最新 checkbox (the user's choice).
  bool _auto = true;

  /// The user scrolled away from the newest row.
  bool _paused = false;
  bool _dragging = false, _jumping = false, _queued = false;
  bool get _following => _auto && !_paused;

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (_jumping || n.depth != 0 || n.metrics.axis != Axis.vertical) {
      return false;
    }
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _dragging = true;
    } else if (n is ScrollEndNotification) {
      _dragging = false;
      final paused = n.metrics.extentAfter > 16;
      if (paused != _paused) setState(() => _paused = paused);
    }
    return false;
  }

  void _scheduleFollow() {
    if (_queued || !_following) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      _toEnd(4);
    });
  }

  void _toEnd(int tries) {
    if (!mounted || !_following || _dragging || !_sc.hasClients) return;
    final p = _sc.position;
    // Also when past the end: a jump to an estimated end can overshoot once
    // the last rows are measured; snap instead of letting it spring back.
    if ((p.maxScrollExtent - p.pixels).abs() < 0.5) return;
    _jumping = true;
    try {
      _sc.jumpTo(p.maxScrollExtent);
    } finally {
      _jumping = false;
    }
    // Rows are built lazily, so the end can still move once the last rows are
    // measured; check again after the next layout.
    if (tries > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(tries - 1));
    }
  }

  void _resume() {
    setState(() {
      _auto = true;
      _paused = false;
    });
    _scheduleFollow();
  }

  Widget _header(Map<int, RowData> rows) {
    final st = widget.st;
    final counts = <String, int>{};
    for (final r in rows.values) {
      counts[r.status] = (counts[r.status] ?? 0) + 1;
    }
    final names = [
      for (final s in _Rows._order)
        if (counts.containsKey(s)) s,
      for (final s in counts.keys)
        if (!_Rows._order.contains(s)) s,
    ];
    final planned = st.multiRunner?.count ?? st.mCount;
    const small = TextStyle(fontSize: 12);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '连接 ${rows.length}/$planned',
                    style: small.copyWith(fontWeight: FontWeight.w600),
                  ),
                  for (final s in names)
                    Text(
                      '$s ${counts[s]}',
                      style: small.copyWith(
                        color: _Rows._colors[s] ?? Colors.blueGrey,
                      ),
                    ),
                ],
              ),
            ),
            if (_auto && _paused)
              TextButton.icon(
                onPressed: _resume,
                icon: const Icon(Icons.vertical_align_bottom, size: 16),
                label: const Text('回到最新', style: small),
              ),
            Tooltip(
              message: '新连接出现时自动滚动到列表底部；手动上翻时暂停，滚回底部后继续',
              child: Check('跟随最新', _auto, (v) {
                if (v) {
                  _resume();
                } else {
                  setState(() => _auto = false);
                }
              }),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.st.rowsVersion,
    builder: (c, _, _) {
      final st = widget.st;
      final keys = st.rows.keys.toList()..sort();
      if (keys.isEmpty) {
        // A new run starts following again even if the last one was paused.
        _paused = false;
        _dragging = false;
        return const Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hub_outlined, size: 30, color: Color(0xFF8FA7B6)),
                SizedBox(height: 8),
                Text(
                  '连接列表',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF405B6B),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '开始后在这里查看各连接的状态和耗时',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        );
      }
      _scheduleFollow();
      return Column(
        children: [
          _header(st.rows),
          const Divider(height: 1),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView.separated(
                key: const ValueKey('multi-rows'),
                controller: _sc,
                itemCount: keys.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (c, i) => _row(st.rows[keys[i]]!),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _row(RowData r) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '#${r.idx}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Text(
                r.status,
                style: TextStyle(
                  color: _Rows._colors[r.status] ?? Colors.blueGrey,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: '状态码 ${r.codes}  成功 ${r.ok}',
                  child: Text(
                    '状态码 ${r.codes}  成功 ${r.ok}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              Text(
                'conn ${r.cid}',
                style: const TextStyle(fontSize: 11, color: Colors.black45),
              ),
            ],
          ),
          if (r.url.isNotEmpty)
            Text(
              r.url,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: kSeed),
            ),
          Text(
            'DNS ${r.dns}  TCP ${r.tcp}  代理 ${r.proxy}  TTFB ${r.ttfb}  ↑${r.tx} ↓${r.rx}  ${r.speed}',
            style: mono(size: 11.5),
          ),
          if (r.status == '保持中' ||
              r.status == '已建立' ||
              r.status == '接收中' ||
              r.status == '对端断开')
            Text(
              r.status == '对端断开'
                  ? '存活 ${fmtMs(r.uptime)} 后被服务器关闭（最后空闲 ${fmtMs(r.idle)}）'
                  : '持续 ${fmtMs(r.uptime)}   空闲 ${fmtMs(r.idle)}   (被动读取，未发包)',
              style: const TextStyle(fontSize: 11, color: Colors.blueGrey),
            ),
          if (r.error.isNotEmpty)
            Text(
              r.error,
              style: const TextStyle(fontSize: 11.5, color: Colors.red),
            ),
        ],
      ),
    );
  }
}
