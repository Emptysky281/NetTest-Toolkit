import 'package:flutter/material.dart';

import '../core/runner.dart';
import 'app_state.dart';
import 'theme.dart';
import 'run_pages.dart';
import 'url_list_editor.dart';
import 'widgets.dart';

/// Single kept-alive TCP/TLS connection sending multiple resource URLs in sequence.
class ReusePage extends StatefulWidget {
  const ReusePage(this.st, {super.key, this.editorKey});
  final GlobalKey<UrlListEditorState>? editorKey;
  final AppState st;
  @override
  State<ReusePage> createState() => _ReusePageState();
}

class _ReusePageState extends State<ReusePage> {
  String _summary() {
    final o = widget.st.reuse;
    final urls = o.nonEmptyUrls();
    final head = urls.isEmpty
        ? '（未填写 URL）'
        : '${urls.length} 个链接（${urls.first}）';
    return [
      '${o.method} $head',
      if (o.rounds > 1) '${o.rounds} 轮',
      if (o.holdForever) '完成后一直保持' else if (o.hold > 0) '保持 ${o.hold}s',
      if (o.noTls) '不做 TLS',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final o = st.reuse;
    return SplitPage(
      st: st,
      logSrc: LogSrc.reuse,
      maxFraction: MediaQuery.sizeOf(context).width >= 800 ? 0.5 : 0.36,
      summary: _summary,
      top: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UrlListEditor(st, reuse: true, key: widget.editorKey),
            const Divider(height: 28),
            wrapRow([
              Drop(
                '方法',
                o.method,
                httpMethods,
                (v) => setState(() => o.method = v),
                width: 110,
              ),
              NumField(
                '循环轮数',
                o.rounds,
                (v) => o.rounds = v.toInt(),
                isInt: true,
                min: 1,
                max: 1000,
                width: 96,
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
              Check(
                '完成后一直保持',
                o.holdForever,
                (v) => setState(() => o.holdForever = v),
              ),
              Check(
                '末条发 Connection: close',
                o.closeOnLast,
                (v) => setState(() => o.closeOnLast = v),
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
            RequestContent(st, o),
            const SizedBox(height: 4),
            Check(
              '仅 TCP 握手后直接发请求（不做 TLS 握手）',
              o.noTls,
              (v) => setState(() => o.noTls = v),
            ),
            if (o.noTls)
              const Padding(
                padding: EdgeInsets.only(top: 2, left: 8),
                child: Text(
                  'https:// 的连接也不做 TLS 握手：TCP 握手完成后直接发送明文 HTTP 请求，端口和 Host 头不变。',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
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
                onPressed: st.reuseBusy ? null : () => st.runReuse(context),
                icon: const Icon(Icons.play_arrow),
                label: const Text('建立连接并依次请求'),
              ),
              OutlinedButton.icon(
                onPressed: st.reuseBusy ? () => st.stop(LogSrc.reuse) : null,
                icon: const Icon(Icons.stop),
                label: const Text('停止'),
              ),
              OutlinedButton.icon(
                onPressed: st.exportReuseCsv,
                icon: const Icon(Icons.table_view),
                label: const Text('导出 CSV'),
              ),
            ]),
            if (st.lastReuseSummary != null) ...[
              const SizedBox(height: 4),
              RunSummary(st.lastReuseSummary!),
            ],
          ],
        ),
      ),
      middle: _ReusePanel(st),
    );
  }
}

class _ReusePanel extends StatelessWidget {
  const _ReusePanel(this.st);
  final AppState st;

  static const _colors = {
    '完成': Colors.green,
    '已建立': Colors.green,
    '传输中': Colors.indigo,
    '发送中': Colors.indigo,
    '接收中': Colors.indigo,
    '保持中': Colors.teal,
    '连接中': Colors.blueGrey,
    '等待中': Colors.black45,
    '部分': Colors.orange,
    '对端断开': Colors.deepOrange,
    '失败': Colors.red,
    '保存失败': Colors.red,
    '已取消': Colors.blueGrey,
    '跳过': Colors.blueGrey,
  };

  Widget _connBanner(BuildContext context, ReuseConnInfo? info) {
    const small = TextStyle(fontSize: 12);
    if (info == null) {
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(
            children: [
              Icon(Icons.link, size: 16, color: Colors.black45),
              SizedBox(width: 6),
              Text(
                '单条复用连接状态：未启动',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      );
    }
    final col = _colors[info.status] ?? Colors.blueGrey;
    final endpoint = info.localPort != null
        ? '本地:${info.localPort} → ${info.remoteEndpoint ?? info.target}'
        : info.target;
    final hs = [
      if (info.dns != '-') 'DNS ${info.dns}',
      if (info.tcp != '-') 'TCP ${info.tcp}',
      if (info.proxy != '-') '代理 ${info.proxy}',
      if (info.tls != '-') 'TLS ${info.tls}',
    ].join(' · ');
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link, size: 16, color: col),
                const SizedBox(width: 4),
                Text(
                  '连接 #${info.cid} · ${info.status}',
                  style: small.copyWith(
                    fontWeight: FontWeight.w600,
                    color: col,
                  ),
                ),
              ],
            ),
            Text(endpoint, style: mono()),
            Text(
              '请求 ${info.done}/${info.total}',
              style: small.copyWith(fontWeight: FontWeight.w600),
            ),
            if (hs.isNotEmpty)
              Text(hs, style: small.copyWith(color: Colors.black54)),
            Text(
              '发 ${info.tx} / 收 ${info.rx}',
              style: small.copyWith(color: Colors.black54),
            ),
            if (info.uptime > 0)
              Text(
                '持续 ${fmtMs(info.uptime)} · 空闲 ${fmtMs(info.idle)}',
                style: small.copyWith(color: Colors.black54),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: st.reuseRowsVersion,
    builder: (c, _, _) {
      final conn = st.reuseConn;
      final list = st.reuseRows.values.toList()
        ..sort((a, b) => a.idx.compareTo(b.idx));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _connBanner(context, conn),
          const Divider(height: 1),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      '填写多个同目标链接后，点「建立连接并依次请求」，所有请求将在同一条 TCP/TLS 连接上按顺序发送。',
                      style: TextStyle(fontSize: 12.5, color: Colors.black45),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    key: const ValueKey('reuse-rows'),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = list[i];
                      final col = _colors[r.status] ?? Colors.blueGrey;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '#${r.idx}${r.round > 1 || (st.reuseRunner?.rounds ?? 1) > 1 ? ' (第${r.round}轮)' : ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                                ),
                                Text(
                                  r.status,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: col,
                                  ),
                                ),
                                Text('HTTP ${r.code}', style: mono(size: 12)),
                                Text(
                                  'TTFB ${r.ttfb}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                                Text(
                                  '耗时 ${r.duration}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                                Text(
                                  '正文 ${r.bodySize}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                                if (r.speed != '-')
                                  Text(
                                    r.speed,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.black54,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: mono(size: 11.5, color: Colors.black87),
                            ),
                            if (r.savedFile.isNotEmpty)
                              Text(
                                '已保存: ${r.savedFile}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.teal,
                                ),
                              ),
                            if (r.error.isNotEmpty)
                              Text(
                                r.error,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.red,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
}
