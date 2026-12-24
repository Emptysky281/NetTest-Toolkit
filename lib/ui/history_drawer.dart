import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'theme.dart';

/// A live view, not the snapshot from when the drawer was opened.
class HistoryDrawer extends StatefulWidget {
  const HistoryDrawer(this.st, {super.key});
  final AppState st;
  @override
  State<HistoryDrawer> createState() => _HistoryDrawerState();
}

class _HistoryDrawerState extends State<HistoryDrawer> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Drawer(
      width: 410,
      backgroundColor: Colors.white,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.history, color: kSeed),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '最近使用的链接',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭历史',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                st.supportsNamedInstances
                    ? '同一主程序的窗口实时同步 · 最近 20 条'
                    : '所有页面共享 · 最近 20 条',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                decoration: const InputDecoration(
                  hintText: '搜索域名或路径',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: st.historyVersion,
                  builder: (context, _, _) {
                    final urls = st.history
                        .where((s) => s.toLowerCase().contains(_query))
                        .toList();
                    if (urls.isEmpty) {
                      return Center(
                        child: Text(
                          _query.isEmpty ? '运行测试后，链接会出现在这里' : '未找到匹配的链接',
                          style: const TextStyle(color: kMuted),
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: urls.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (context, index) {
                        final url = urls[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.link,
                            size: 20,
                            color: kSeed,
                          ),
                          minLeadingWidth: 20,
                          title: Text(
                            url,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: mono(size: 13),
                          ),
                          onTap: () => Navigator.pop(context, url),
                          trailing: IconButton(
                            tooltip: '复制链接',
                            icon: const Icon(Icons.copy_outlined, size: 18),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: url));
                              if (mounted) st.toast('链接已复制');
                            },
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              const Divider(),
              const SizedBox(height: 8),
              const Text(
                '点击链接填入测试页，不会自动发送请求。',
                style: TextStyle(color: kMuted, fontSize: 12),
              ),
              TextButton.icon(
                onPressed: () async {
                  if (st.history.isEmpty) return;
                  if (await confirm(
                    context,
                    '清空 URL 历史',
                    '所有窗口的历史链接将被清空，当前表单不会改变。',
                  )) {
                    await st.clearHistory();
                  }
                },
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('清空共享历史'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
