# NetTest Toolkit

NetTest 是一款用 Flutter 开发的 Windows / Android 网络调试工具。你可以对比不同连接的请求耗时，也可以在同一条连接上依次请求多个资源，或手动分步检查 TCP、TLS 和 HTTP 收发过程。

[下载 Windows 版](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) · [便携历史版说明](docs/releases/2026-12-24.md) · [使用指南](docs/usage.md) · [开发与测试](docs/development.md) · [更新记录](CHANGELOG.md)

## 选择测试方式

| 页面 | 适合做什么 |
| --- | --- |
| 单连接 | 发送一次请求或只建立 TCP 连接，查看 DNS、TCP、首字节耗时、状态码和收发量。 |
| 多连接 | 每行单独建连，批量粘贴地址，比较各连接的状态和耗时，导出 CSV。 |
| 连接复用 | 在同一条 TCP/TLS 连接上顺序请求多个资源，按资源查看耗时和保存路径。 |
| 分阶段 | 逐步执行 TCP 建连、TLS 握手及 HTTP 请求发送，或发送自定义字节。 |

## 工作台预览

宽屏下左侧配置请求，右侧查看连接结果和实时日志。拖动分隔条调整宽度，也可切换到上下布局。以下预览来自 `main` 分支的本地回环测试，已发布的安装包可能与之不同。

![多连接工作台：逐行编辑测试地址，右侧对照连接结果和实时日志](docs/screenshots/workbench-multi.png)

<details>
<summary>查看单连接概览与收发日志</summary>

![单连接工作台：DNS、TCP、首字节耗时、状态码及收发量](docs/screenshots/workbench-single.png)

</details>

## 下载安装

- **Windows x64**：从 [Releases](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) 下载 `NetTest-windows-x64-*.zip`，完整解压到可写文件夹后运行 `nettest.exe`。不要分开 EXE、DLL 和 `data` 目录。无需安装 Python 或 Flutter SDK。
- **Android**：从源码编译。工程目前使用测试签名，正式分发前需更换签名。

**从旧版升级**：要保留旧版的链接，先在旧主窗口关闭退出清空选项，再退出所有旧窗口。运行新版后，首次升级会尝试导入旧记录，不覆盖已有的便携历史文件。请从新版主窗口重新多开。

## 使用

1. 在「设置」里选择出站方式、超时和保存目录。
2. 在「单连接」里填 URL，点击「建立连接并请求」。在实时日志中查看收发内容。
3. 需要分别建连时，在「多连接」逐行填写或批量粘贴链接；需要在同一连接中顺序请求多个资源时选「连接复用」。导航图标上的绿点表示该页有任务或保持中的分阶段连接，「停止」只停本页。

出站方式支持直连、SOCKS5、HTTP CONNECT 和系统代理。日志可以按来源筛选、切换 HEX 显示并导出。下载中断时正文文件标记为 `.incomplete`。

分阶段测试使用「TCP/TLS 分阶段」页：

```text
① TCP 握手 → ② 发 ClientHello → 等服务器回包 → ③ 继续 TLS 握手
          → ④ 请求行 → ⑤ 请求头 → ⑥ 空行
```

HTTP 目标可以跳过②③。HTTPS 需要等握手完成后再发请求，③可能要点多次。①执行的是完整 TCP 三次握手，不能只发一个 SYN。

默认不校验证书。需要检查证书链、有效期和主机名时，请勾选「强制校验证书」。

### Windows 多开

点击右上角「多开」，输入 `nettest_A` 或 `nettest_B.exe`，再点「启动新实例」。这会创建实际的独立进程，进程名在任务管理器的「详细信息」页查看。顶部标题也可以选中复制。

从同一主程序启动的窗口默认共享 URL 历史、载荷历史（各 20 条）和退出清理选项，包括从子窗口再次多开的实例。任一窗口的增删会自动刷新其他窗口的历史列表，不会覆盖正在编辑的表单或自动发送请求。取消「复制当前设置与表单」不影响共享。

历史以明文保存在主程序 `nettest.exe` 同级目录的 `url_history.json`、`payload_history.json` 和 `history_settings.json` 中。请解压到可写目录；分发程序时使用打包脚本，不要直接分享用过的整个目录。

**主窗口正常退出时默认清空共享 URL 历史**，不影响表单、载荷历史、日志或下载。如需跨次保留，请在任一窗口「设置 → URL 历史」取消勾选「主窗口退出时清空共享 URL 历史」。

新实例默认关闭固定端口段，避免端口冲突。下载和导出默认放在主窗口保存目录的 `多开/进程名/日期_时间_编号/` 下。右上角文件夹图标打开当前窗口的保存目录；「多开 → 打开多开结果目录」查看所有实例结果。运行副本和临时设置与结果分开清理。

## 编译与测试

已验证环境：Flutter 3.47.7、Dart 3.13.5。Windows 需要 Visual Studio 的 C++ 桌面开发组件，Android 需要 SDK/JDK。

```powershell
git clone https://github.com/Emptysky281/NetTest-Toolkit.git
cd NetTest-Toolkit
flutter pub get
flutter run -d windows
```

```powershell
# 静态分析和本地测试，默认不跑公网测试
.\tool\check.ps1

# 包含公网测试
.\tool\check.ps1 -IncludeExternalNetworkTests

# 构建 Windows Release 并打包
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# 按设备架构构建 Android APK
flutter build apk --release --split-per-abi
```

Windows 包输出到 `dist/archive/windows/<发布日期>/`，不会覆盖已有同名包。发布其他日期的版本时，传入 `-ReleaseDate yyyy-MM-dd` 并准备对应发布说明。SDK 路径、签名和设备测试见[开发说明](docs/development.md)。

## 目录

```text
lib/core/          网络连接、协议、下载和平台接口
lib/ui/            页面、状态和日志组件
windows/           Windows runner 和 OpenSSL
android/           Android 工程和 SSLEngine 桥接
test/              核心、状态、界面及公网测试
integration_test/  设备集成测试
tool/              检查和打包脚本
docs/              使用、开发和发布说明
```

更多说明：[项目架构](docs/architecture.md)、[测试说明](test/README.md)、[更新记录](CHANGELOG.md)、[文档索引](docs/README.md)。

## 注意事项

- 只测试有授权的目标。直连仍可能受系统 VPN/TUN 和路由影响，本程序不是 VPN 或抓包工具。
- 「不做 TLS 握手」会直接发送明文，即使 URL 是 `https://`，不要用它发送敏感内容。
- 代理密码、URL 和载荷历史保存在本机，日志也可能含有口令或 Token，分享前请脱敏。
- `test/fixtures/` 里的证书和私钥仅用于本地测试，不要用于实际服务。

本项目暂未添加项目许可证。第三方组件说明及许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
