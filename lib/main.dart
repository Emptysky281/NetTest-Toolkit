import 'package:flutter/material.dart';

import 'ui/app_state.dart';
import 'ui/history_drawer.dart';
import 'ui/instance_dialog.dart';
import 'ui/reuse_page.dart';
import 'ui/run_pages.dart';
import 'ui/settings_page.dart';
import 'ui/step_log_pages.dart';
import 'ui/theme.dart';
import 'ui/url_list_editor.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Load the last-used settings first so every page opens with them.
  runApp(NetTestApp(await AppState.create()));
}

class NetTestApp extends StatelessWidget {
  const NetTestApp(this.st, {super.key});
  final AppState st;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: st.desktopInstance.isolated
        ? 'NetTest · ${st.desktopInstance.label}'
        : 'NetTest',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: st.messenger,
    theme: appTheme(),
    home: Home(st),
  );
}

class Home extends StatefulWidget {
  const Home(this.st, {super.key});
  final AppState st;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 1;
  static const titles = ['设置', '单连接', '多连接', '连接复用', 'TCP/TLS 分阶段', '日志'];

  static const _dest = [
    (Icons.settings_outlined, '设置'),
    (Icons.call_made, '单连接'),
    (Icons.hub_outlined, '多连接'),
    (Icons.link, '连接复用'),
    (Icons.stairs, '分阶段'),
    (Icons.terminal, '日志'),
  ];

  Widget _tabIcon(int i) {
    final st = widget.st;
    return ValueListenableBuilder(
      valueListenable: st.status,
      child: Icon(_dest[i].$1),
      builder: (context, _, icon) {
        final active = switch (i) {
          1 => st.singleBusy,
          2 => st.multiBusy,
          3 => st.reuseBusy,
          4 => st.stepBusy || st.stepSess?.state == 'established',
          _ => false,
        };
        return Badge(
          isLabelVisible: active,
          backgroundColor: const Color(0xFF29CA9A),
          smallSize: 8,
          child: icon,
        );
      },
    );
  }

  static const _order = [1, 2, 3, 4, 5, 0];
  final _pagesKey = GlobalKey();
  final _multi = GlobalKey<UrlListEditorState>();
  final _reuse = GlobalKey<UrlListEditorState>();

  Future<void> _history() async {
    final st = widget.st;
    st.refreshHistory();
    final url = await showGeneralDialog<String>(
      context: context,
      barrierLabel: '关闭历史',
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: child,
      ),
      pageBuilder: (_, _, _) =>
          Align(alignment: Alignment.centerRight, child: HistoryDrawer(st)),
    );
    if (!mounted || url == null) return;
    setState(() {
      switch (tab) {
        case 2:
          st.setPanelCollapsed('multi', false);
          _multi.currentState?.insertHistory(url);
        case 3:
          st.setPanelCollapsed('reuse', false);
          _reuse.currentState?.insertHistory(url);
        case 4:
          st.step.url = url;
          st.setPanelCollapsed('step', false);
        default:
          tab = 1;
          st.single.url = url;
          st.setPanelCollapsed('single', false);
      }
    });
  }

  Widget _rail(bool extended) => NavigationRail(
    extended: extended,
    minExtendedWidth: 160,
    minWidth: 76,
    scrollable: true,
    groupAlignment: -1,
    leading: SizedBox(
      height: 76,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 35,
            height: 35,
            decoration: BoxDecoration(
              color: const Color(0xFF53DDC0),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.monitor_heart_outlined,
              color: kRail,
              size: 24,
            ),
          ),
          if (extended) ...[
            const SizedBox(width: 10),
            const Text(
              'NetTest',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    ),
    selectedIndex: _order.indexOf(tab),
    onDestinationSelected: (i) => setState(() => tab = _order[i]),
    labelType: extended
        ? NavigationRailLabelType.none
        : NavigationRailLabelType.all,
    destinations: [
      for (final i in _order)
        NavigationRailDestination(icon: _tabIcon(i), label: Text(_dest[i].$2)),
    ],
  );

  Widget _header(bool wide) {
    final st = widget.st;
    return Material(
      color: Colors.white,
      child: Container(
        height: wide ? 66 : 52,
        padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 8),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: kCardBorder)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SelectableText(
                    titles[tab],
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: wide ? 19 : 16,
                      color: kInk,
                    ),
                  ),
                  if (wide || st.desktopInstance.isolated)
                    SelectableText(
                      st.desktopInstance.label,
                      maxLines: 1,
                      style: mono(size: 11, color: kMuted),
                    ),
                ],
              ),
            ),
            if (wide)
              ValueListenableBuilder(
                valueListenable: st.status,
                builder: (context, _, _) {
                  final proxy = st.settings.proxy.mode;
                  return TextButton.icon(
                    onPressed: () => setState(() => tab = 0),
                    icon: const Icon(Icons.route_outlined, size: 17),
                    label: Text(proxy == 'direct' ? '直连' : proxy.toUpperCase()),
                  );
                },
              ),
            if (wide)
              const SizedBox(height: 22, child: VerticalDivider(width: 20)),
            if (wide)
              TextButton.icon(
                onPressed: _history,
                icon: const Icon(Icons.history, size: 19),
                label: const Text('链接历史'),
              )
            else
              IconButton(
                tooltip: '链接历史',
                onPressed: _history,
                icon: const Icon(Icons.history),
              ),
            if (st.supportsNamedInstances)
              IconButton(
                tooltip: '打开当前保存目录',
                icon: const Icon(Icons.folder_open_outlined, size: 21),
                onPressed: st.openOutputFolder,
              ),
            NamedInstanceButton(st),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final pages = IndexedStack(
      key: _pagesKey,
      index: tab,
      children: [
        SettingsPage(st),
        SinglePage(st),
        MultiPage(st, editorKey: _multi),
        ReusePage(st, editorKey: _reuse),
        StepPage(st),
        LogPage(st),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 800;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                if (wide) _rail(box.maxWidth >= 1090),
                Expanded(
                  child: Column(
                    children: [
                      _header(wide),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.all(wide ? 12 : 0),
                          child: pages,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _order.indexOf(tab),
                  height: 64,
                  onDestinationSelected: (i) => setState(() => tab = _order[i]),
                  destinations: [
                    for (final i in _order)
                      NavigationDestination(
                        icon: _tabIcon(i),
                        label: _dest[i].$2,
                      ),
                  ],
                ),
        );
      },
    );
  }
}
