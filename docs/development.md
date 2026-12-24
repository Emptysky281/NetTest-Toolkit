# 开发与发布

## 工具链

- 已验证：Flutter 3.47.7、Dart 3.13.5（以 `pubspec.yaml` 的 SDK 约束为准）。
- Windows：Visual Studio 2022 或对应生成工具，启用「使用 C++ 的桌面开发」。
- Android：Android SDK、兼容的 JDK。发布签名由维护者自行配置；仓库不包含 keystore。

不要提交 `android/local.properties`；在自己的机器上运行 `flutter pub get` 并设置 SDK，Flutter 会生成本机配置。

## 检查

```powershell
flutter pub get
.\tool\check.ps1
# SDK 没有加入 PATH 时：
.\tool\check.ps1 -FlutterPath C:\dev\flutter\bin\flutter.bat
# 包含公网连接和 badssl 证书测试：
.\tool\check.ps1 -IncludeExternalNetworkTests
```

`check.ps1` 执行依赖解析、静态分析和回归测试，递归发现测试文件，默认排除整个 `test/external/` 目录。Windows 下自动设置项目内 OpenSSL 路径，并在结束后恢复原环境变量和工作目录。测试辅助代码统一放在 `test/support/`，不再位于应用源码 `lib/` 中；设备集成测试复用同一份辅助代码。详见 [测试说明](../test/README.md)。

当前验证环境的 Flutter 3.47.7 在中文项目路径下执行 `flutter analyze` 时出现 LSP 消息解析异常；同一 SDK 的 `dart analyze` 可以正常完成。遇到此问题可显式指定分析器，不必修改 SDK 或移动整个项目：

```powershell
.\tool\check.ps1 -FlutterPath C:\dev\flutter\bin\flutter.bat -DartPath C:\dev\flutter\bin\dart.bat
```

`-DartPath` 只替换静态分析入口（执行 `dart analyze --fatal-infos`），依赖解析和测试仍使用指定的 Flutter；未传入时继续使用 `flutter analyze --no-pub`。已执行过 `flutter pub get` 且依赖缓存完整时，可加 `-SkipPubGet`。

- `test/core/instance_test.dart`、`test/ui/instance_ui_test.dart`：自定义进程名、独立配置、启动错误、界面流程，以及已关闭实例清理（含真实运行进程、准备中锁、链接不跟随、下载保留）。
- `test/core/reuse_runner_test.dart`、`test/ui/reuse_page_test.dart`：连接复用 URL 校验、单连接多资源顺序下载与落盘、对端中途关闭、桌面与 Android 窄屏界面及日志隔离。
- `test/ui/multi_rows_test.dart`：多连接连接列表的自动跟随、手动上翻暂停、回到最新和新一轮运行。
- `test/ui/split_page_test.dart`：参数区收起/摘要、拖动调整高度、记住与双击恢复，运行汇总折叠。
- `integration_test/multi_list_test.dart`：在真实 Windows 窗口中对本地服务器发起 120 个连接，确认连接列表全程跟随最新连接；使用 `flutter test integration_test/multi_list_test.dart -d windows`，只用临时设置目录。
- `test/ui/log_scroll_test.dart`：Windows 平台模式的逐帧尾部跟随、长响应、阅读位置与日志淘汰。
- `test/core/download_stability_test.dart`、`test/core/stability_test.dart`：本地下载、取消、DNS、状态与证书回归。
- `test/state/prefs_test.dart`、`test/ui/log_pages_test.dart`、`test/ui/pages_independent_test.dart`、`test/ui/ui_stability_test.dart`：设置和实际界面。
- `test/external/core_test.dart`：还会连接公网服务器；网络阻断、服务器提前关闭等情况应单独分析，不应直接视为本地功能回归。
- `integration_test/app_test.dart`：需要设备或模拟器，使用 `flutter test integration_test/app_test.dart -d <设备ID>`。

## Windows 构建和打包

```powershell
# 构建并打包便携历史版（读取 docs/releases/2026-12-24.md）
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# 若已经构建好对应的 Windows Release，可在首次打包时追加 -SkipBuild
```

按发布日期准备 `docs/releases/<yyyy-MM-dd>.md`；同日多个版本可传入 `-Variant <名称>`，此时说明文件为 `docs/releases/<yyyy-MM-dd>-<名称>.md`，ZIP 文件名也带相同后缀。日期标签与 `pubspec.yaml` 的应用版本号分开管理。

脚本在 `dist/archive/windows/<发布日期>/` 生成 ZIP 和 SHA-256 校验文件，校验包内运行文件并拒绝覆盖同名包。ZIP 包含使用说明、变更记录和第三方许可材料。发布时使用 GitHub Release 附件，不把 `dist/` 或 `build/` 加入 Git。

## Android 构建

```powershell
flutter build apk --release --split-per-abi
```

当前工程的 release 配置仍使用测试签名，仅用于测试；正式分发前需自行设置签名。`tool/dev.ps1` 是可选的 Android 辅助脚本，包含安装/输入/截图动作；常规检查和 Windows 打包不会调用这些动作。

## 数据和多开目录

- Windows 应用支持目录下的 `settings.json` 是主窗口偏好。链接、载荷及历史清理选项分别位于主程序 EXE 同目录的 `url_history.json`、`payload_history.json` 和 `history_settings.json`。更新使用独立的 `.lock` 和 `.tmp`，多开及嵌套多开均指向主程序目录。打包脚本只收集根目录的运行文件及 `data/`，避免带入测试历史。
- `instances/<实例ID>/bundle/` 存放临时运行副本，`profile/` 存放独立设置。测试结果默认位于主窗口保存目录的 `多开/<进程名>/<日期_时间_编号>/`，不随运行副本清理。
- 主窗口正常退出时按设置清空共享 URL 历史（默认开启），并清理已关闭实例的临时副本。任一窗口启动或打开「多开」时也会检查临时副本。运行中的实例与旧版 `profile/downloads/` 里的下载不会被自动删除。
- 测试和审核记录保留在本地，不随源码上传；`test/fixtures/` 是明确标注的专用测试材料，不是真实服务密钥。

## 仓库边界

源码只维护本项目；旧 Python 客户端和其他工具不在此仓库。旧安装包和本机缓存未删除，只是不纳入 Git。不要上传代理口令、实际 URL 历史、抓包文件、日志、用户下载内容或系统本机路径。
