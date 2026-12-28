<div align="center">

<img src="docs/assets/logo.svg" width="84" height="84" alt="NetTest Toolkit Logo" />

# NetTest Toolkit

**面向 Windows 与 Android 的网络协议分步诊断与多连接测试工作台**

[![CI](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/Emptysky281/NetTest-Toolkit?sort=date&label=Release&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20Android-11273A)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%20%7C%20Dart%203.13-02569B?logo=flutter&logoColor=white)](pubspec.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-29CA9A.svg)](LICENSE)

[![累计下载](https://img.shields.io/github/downloads/Emptysky281/NetTest-Toolkit/total?style=flat-square&label=%E7%B4%AF%E8%AE%A1%E4%B8%8B%E8%BD%BD&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases)
[![最新版下载](https://img.shields.io/github/downloads/Emptysky281/NetTest-Toolkit/latest/total?style=flat-square&label=%E6%9C%80%E6%96%B0%E7%89%88%E4%B8%8B%E8%BD%BD&color=2563EB)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)

**简体中文** · [English](README.en.md)

[下载 Windows 便携版](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) · [使用指南](docs/usage.md) · [项目架构](docs/architecture.md) · [开发与测试](docs/development.md) · [更新记录](CHANGELOG.md)

</div>

---

一次请求慢在 DNS 解析、TCP 建连、TLS 握手，还是等待首字节？NetTest 把各阶段耗时和收发日志放在同一个工作台里，方便你对比新建连接与复用连接的表现。

<sub>下载量统计 GitHub Release 附件的下载次数，包含程序包、源码包和校验文件，不代表独立用户数。</sub>

## 快速开始

1. 从[最新发布页](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)下载 `NetTest-windows-x64-*.zip`，完整解压到可写目录，运行 `nettest.exe`。请保留同目录的 DLL 和 `data/`，无需安装 Flutter。
2. 在「设置」中选择直连、SOCKS5、HTTP CONNECT 或系统代理，按需调整超时和保存目录。
3. 打开「单连接」，填入你有权测试的 URL，点击「建立连接并请求」。在「连接概览」查看耗时和状态码，在「实时日志」检查收发内容。

**Android** 需[从源码构建](docs/development.md)。当前构建使用测试签名，正式分发前需更换签名。

> [!WARNING]
> 默认不校验 HTTPS 证书。检查证书链、有效期和主机名时，请勾选「强制校验证书」。开启「不做 TLS 握手」会明文发送请求，即使 URL 以 `https://` 开头。

## 选哪种测试方式？

| 想回答的问题 | 选择页面 | 操作与结果 |
| --- | --- | --- |
| 一次请求慢在哪里？ | **单连接** | 只建立 TCP 连接，或发送完整请求，查看 DNS、TCP、首字节耗时和收发量。 |
| 多条独立连接表现一致吗？ | **多连接** | 每行独立建连，最多 5,000 行。支持重复地址、批量粘贴和首行补空，可对比成功率、p50、p95 和吞吐量并导出 CSV。 |
| 复用连接后，后续请求快了多少？ | **连接复用** | 在一条 TCP/TLS 连接上顺序请求最多 500 个资源，逐条查看状态码、耗时和保存路径。 |
| 握手或请求在哪一步停住了？ | **分阶段** | 手动推进 TCP、TLS 和 HTTP 各阶段，查看回包或发送自定义字节。 |

<details>
<summary>示例：用同一组地址对比新建连接与连接复用</summary>

假设本地服务已在 `127.0.0.1:8080` 提供以下两个路径，且支持 HTTP keep-alive：

```text
http://127.0.0.1:8080/health
http://127.0.0.1:8080/api/status
```

- 在「多连接」中批量粘贴两行，将并发上限设为 `1`、每连接请求数设为 `1`，分别建连并请求。
- 在「连接复用」中按相同顺序粘贴两行，使用一条连接依次请求。第一条 URL 决定连接目标，后续可简写为 `/api/status`。所有地址必须使用相同协议和端口。
- 对照两页的连接信息和第二个请求的首字节耗时。可分别导出 CSV，保留多轮测试结果。

</details>

<details>
<summary>分阶段操作顺序</summary>

```text
① TCP 握手 → ② 发 ClientHello → 等服务器回包 → ③ 继续 TLS 握手
          → ④ 请求行 → ⑤ 请求头 → ⑥ 空行
```

Windows 通过 OpenSSL 3 的内存 BIO 处理手动握手，Android 使用系统 `SSLEngine`。HTTP 可跳过②③。HTTPS 需要等握手完成后再发送请求，③可能需要点击多次。①执行完整的 TCP 三次握手，不能只发送一个 SYN。

</details>

## 工作台预览

宽屏下左侧配置请求，右侧对照连接结果和日志。拖动分隔条可调整布局，窄屏自动上下排列。各页任务独立，「停止」只影响当前页。

![多连接工作台：逐行编辑地址，在右侧对照每条连接的状态、耗时和日志](docs/screenshots/workbench-multi.png)

<details>
<summary>查看单连接概览与收发日志</summary>

![单连接工作台：DNS、TCP、首字节耗时、状态码和收发量](docs/screenshots/workbench-single.png)

</details>

日志可按来源筛选、切换 HEX 显示、保存或清空。响应正文支持流式下载，中断的文件会标记为 `.incomplete`。

## Windows 多开与历史同步

点击「多开」，输入 `nettest_A` 或 `nettest_B.exe`，再点「启动新实例」。可在任务管理器的「详细信息」中按进程名和 PID 区分窗口。

| 范围 | 行为 |
| --- | --- |
| 窗口间共享 | 同一主程序及其多开窗口共享最近 20 条 URL、20 条载荷和退出清理选项。历史列表会自动刷新，不会改写正在编辑的内容或自动发请求。 |
| 各窗口独立 | 表单、代理配置、运行任务、日志和下载目录各自独立。新实例默认关闭固定端口段，避免端口冲突。 |
| 测试文件 | 多开结果默认保存在主窗口保存目录的 `多开/进程名/日期_时间_编号/` 下。点击右上角文件夹图标可打开当前保存目录。 |

**主窗口正常退出时默认清空共享 URL 历史**，不清空载荷历史、表单或下载。如需跨次保留 URL，在任一窗口「设置 → URL 历史」取消勾选「主窗口退出时清空共享 URL 历史」。

<details>
<summary>从旧版升级、查找历史文件与安全分享</summary>

如需保留旧链接，请先在旧主窗口关闭退出清空选项，再退出所有旧窗口。启动新版后，程序会尝试导入旧记录，不覆盖已有的便携历史文件。请从新版主窗口重新多开。详见[便携历史版说明](docs/releases/2026-12-24.md)。

主程序 `nettest.exe` 旁按需生成 `url_history.json`、`payload_history.json` 和 `history_settings.json`。历史以明文保存，可能包含令牌或请求正文。分享时请使用原始 ZIP，不要直接发送用过的程序目录；导出日志前也请脱敏。

</details>

## 从源码运行

项目已用 Flutter 3.47.7 和 Dart 3.13.5 验证。Windows 需要 Visual Studio 的「使用 C++ 的桌面开发」组件，Android 需要 Android SDK 和 JDK。

```powershell
git clone https://github.com/Emptysky281/NetTest-Toolkit.git
cd NetTest-Toolkit
flutter pub get
flutter run -d windows
```

<details>
<summary>本地回归、可选公网测试与打包命令</summary>

```powershell
# 静态分析和本地回归，默认不访问公网测试目标
.\tool\check.ps1

# 仅在需要公网测试时执行
.\tool\check.ps1 -IncludeExternalNetworkTests

# Windows 打包示例，日期需要对应 docs/releases/ 下的说明文件
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# Android 按架构构建 APK
flutter build apk --release --split-per-abi
```

Windows 包输出到 `dist/archive/windows/<发布日期>/`，不会覆盖同名文件。SDK 路径、签名与设备测试见[开发说明](docs/development.md)。

</details>

[项目架构与目录](docs/architecture.md) · [测试说明](test/README.md) · [文档索引](docs/README.md)

仅测试获得授权的目标。直连仍受系统 VPN、TUN 和路由影响。`test/fixtures/` 中的证书和私钥仅用于本地测试。代理口令也可能以明文保存在本机。

## 许可证

本项目源码基于 [MIT License](LICENSE) 开源。随附的 OpenSSL 3 运行库（Apache License 2.0）及其他第三方依赖许可说明详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
