<div align="center">

<img src="docs/assets/logo.svg" width="84" height="84" alt="NetTest Toolkit Logo" />

# NetTest Toolkit

**面向 Windows 与 Android 的网络协议分步诊断与多连接测试工作台**

[![CI](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/Emptysky281/NetTest-Toolkit?include_prereleases&label=Release&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20Android-11273A)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%20%7C%20Dart%203.13-02569B?logo=flutter&logoColor=white)](pubspec.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-29CA9A.svg)](LICENSE)

**简体中文** · [English](README_EN.md)

[下载 Windows 便携版](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) · [使用指南](docs/usage.md) · [项目架构](docs/architecture.md) · [开发与测试](docs/development.md) · [更新记录](CHANGELOG.md)

</div>

---

## 为什么做 NetTest？

在排查复杂的客户端网络问题（代理分流异常、TLS 握手被重置、网关超时、连接复用掉线）时，`curl` 往往难以直观对比多连接与单步停顿状态，而直接上 Wireshark 又缺少灵活可控的发包端。

**NetTest Toolkit** 是一个零后端依赖的原生桌面与移动端网络诊断客户端，把日常最难复现的网络测试场景做成了开箱即用的可视化工作台：

- **TCP / TLS 握手分步解剖**：Windows 端通过 FFI 驱动原生 **OpenSSL 3 内存 BIO**，Android 端桥接系统 **`SSLEngine`**。支持手动单步推进 TCP 建连、`ClientHello`（支持分片）、TLS 逐记录握手解析与分段 HTTP 发送；还可对 `https://` 目标勾选**「不做 TLS 握手」**直接发送明文请求，精准验证中间设备拦截与服务端容错表现。
- **Windows 真实命名进程多开**：一键生成 `nettest_A.exe`、`nettest_B.exe` 等**真实独立进程**（独立 EXE 名称与 PID），专为测试 VPN / TUN 按应用分流、防火墙策略及终端流量管控规则设计；多窗口间自动同步共享历史，关闭后自动回收临时运行副本。
- **连接复用 vs 多连接并发对照**：既能只建**一条** TCP/TLS 连接并通过 Keep-Alive 顺序请求多达 500 个资源（支持同端口切换 `Host` 头与空闲保持，实测服务端断连阈值），也能批量发起多达 5000 行多连接测试，实时汇总 `DNS / TCP / 代理 / TTFB` 的 `avg / p50 / p95 / max` 与吞吐量并导出 CSV。
- **完整代理链路与抓包友好**：支持直连（兼容透明 TUN 劫持）、`SOCKS5`、`HTTP CONNECT` 与系统代理；支持固定本地源端口段（默认 `40000-40999`，便于 Wireshark 过滤）、证书强校验/忽略切换、分页实时 HEX/文本日志与流式落盘（中断自动标记 `.incomplete`）。

---

## 工作台预览

宽屏下默认左侧配置参数、右侧对照连接结果与实时报文日志；支持任意拖动分隔条调节比例、一键折叠参数区或切换为上下布局。

![多连接工作台：逐行编辑测试地址，右侧对照连接结果和实时日志](docs/screenshots/workbench-multi.png)

<details>
<summary><b>展开查看：单连接耗时拆解与实时收发日志</b></summary>
<br />

![单连接工作台：DNS、TCP、首字节耗时、状态码及收发量](docs/screenshots/workbench-single.png)

</details>

---

## 四大测试模式

导航栏绿点实时指示后台运行中的任务或保持中的连接，各页面独立运行、互不抢占日志，「停止」仅停止当前页：

| 模式 | 适用场景 | 核心能力与观测指标 |
| --- | --- | --- |
| **单连接** | 快速验证单个目标或仅测 TCP 连通性 | 直观拆解 `DNS`、`TCP`、`TTFB（首字节）` 耗时、状态码与收发字节；支持 Keep-Alive 多轮请求与空闲存活观测。 |
| **多连接** | 批量探测、并发压测与多目标耗时对比 | 最多 5000 行（支持批量粘贴/首行填充），可控并发上限与建连间隔；汇总成功率、`p50/p95/max` 分位数并导出 CSV。 |
| **连接复用** | 验证长连接稳定性、管道复用与虚拟主机路由 | 在**同一条** TCP/TLS 连接上顺序请求最多 500 个资源（支持 `/` 相对路径与同端口切换 `Host` 头），逐项记录状态与保存路径。 |
| **TCP/TLS 分阶段** | 握手排障、SNI/证书校验诊断、畸形/分段报文测试 | 手动逐步驱动握手与请求各阶段，实时解析每条 TLS 记录与证书链信息，支持自定义转义载荷（`\r \n \0 \xNN`）及半关闭。 |

其中 **「TCP/TLS 分阶段」** 的单步控制流程如下：

```text
① TCP 三次握手 ──▶ ② 发送 ClientHello（停住等待回包，可选分片） ──▶ ③ 继续推进 TLS 握手
                                                                          │
               ⑥ 发送空行结束头部 ◀── ⑤ 发送请求头 ◀── ④ 发送请求行 ◀──────┘
```

> **提示**：`http://` 目标可跳过 ②③；`https://` 需等握手完成后再发请求（③ 视握手往返可能需要点击多次）。默认不校验证书以便诊断自签名/过期环境，需严格检查证书链、有效期与主机名时请在「设置」或分阶段页勾选**「强制校验证书」**。

---

## 快速开始

### 1. 下载即用（无需开发环境）

- **Windows x64（便携版）**：前往 [GitHub Releases](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) 下载最新的 `NetTest-windows-x64-*.zip`，**完整解压到可写目录**后直接运行 `nettest.exe`（请保持 EXE、DLL 与 `data/` 目录在同一层级，无需安装 Flutter 或 Python）。
- **Android**：支持从源码构建多架构 APK（工程默认使用测试签名，正式分发前请替换为自有签名）。

> **旧版升级提示**：如需保留旧版历史链接，请先在旧版主窗口关闭「退出清空」选项并退出全部旧窗口；新版首次启动会自动尝试迁移旧记录（不会覆盖已有的便携历史文件），随后请从新版主窗口重新创建多开实例。

### 2. 三步完成一次诊断

1. 在 **「设置」** 中选择出站方式（直连 / `SOCKS5` / `HTTP CONNECT` / 系统代理）、连接与回包超时（填 `0` 可测不限时等待与对端主动断连）及下载保存目录。
2. 切到 **「单连接」**、**「多连接」** 或 **「连接复用」** 填入目标 URL（或从右上角「链接历史」选取），点击开始并在右侧实时日志中按来源或 HEX 视图检查收发细节。
3. 需要对比不同进程分流规则时，点击右上角 **「多开」**，输入 `nettest_A` 或 `nettest_B.exe` 启动真实独立进程实例。

<details>
<summary><b>了解 Windows 命名进程多开与便携历史机制</b></summary>

- **真实独立 EXE**：多开并非仅改窗口标题，而是创建对应文件名的独立运行副本与独立配置（可在任务管理器「详细信息」页核对进程名与 PID），新实例默认关闭固定端口段以避免端口冲突。
- **跨进程实时同步**：主程序及所有子窗口默认共享 `nettest.exe` 同级目录下的 `url_history.json`、`payload_history.json`（各最多 20 条）与 `history_settings.json`，基于目录监听与跨进程锁原子更新，互不覆盖正在编辑的表单。
- **隐私默认清理**：主窗口正常退出时**默认清空共享 URL 历史**（不影响表单、载荷历史、日志与已下载文件）；如需跨次保留，可在任意窗口「设置 → URL 历史」取消勾选。
- **结果归档与空间回收**：多开下载与导出自动按 `多开/<进程名>/<日期_时间_编号>/` 归档保存；已关闭实例约 35 MB 的临时运行副本会在下次启动或退出时自动清理。

</details>

---

## 源码编译与测试

已验证工具链：**Flutter 3.47.7**、**Dart 3.13.5**（Windows 构建需安装 Visual Studio C++ 桌面开发组件；Android 构建需配置 Android SDK 与 JDK）。

```powershell
# 克隆仓库并安装依赖
git clone https://github.com/Emptysky281/NetTest-Toolkit.git
cd NetTest-Toolkit
flutter pub get

# 启动 Windows 桌面端调试
flutter run -d windows

# 运行静态分析与本地回归测试套件（默认排除依赖公网的外部测试）
.\tool\check.ps1

# 运行包含公网连接与证书场景的完整测试
.\tool\check.ps1 -IncludeExternalNetworkTests

# 构建 Windows x64 Release 便携包并校验 SHA-256（输出至 dist/archive/windows/<日期>/）
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# 按 ABI 构建 Android Release APK
flutter build apk --release --split-per-abi
```

---

## 目录结构与文档导航

```text
NetTest-Toolkit/
├── lib/core/          核心网络栈：连接会话、并发与复用调度、HTTP 增量解析、代理握手、OpenSSL FFI 与跨进程历史
├── lib/ui/            工作台界面：四大测试模式页面、自适应分栏、固定底部锚点日志与多开管理
├── windows/           Windows C++ Runner 与随附 OpenSSL 3 运行库
├── android/           Android 工程与 Kotlin SSLEngine 原生 TLS 桥接
├── test/              核心网络、状态迁移、界面交互回归套件及本地 TLS 测试夹具
├── integration_test/  真实桌面窗口与移动设备端到端集成测试
├── tool/              自动化检查（check.ps1）与防乱码可复现打包脚本（package-windows.ps1）
└── docs/              架构说明、使用指南与历史版本发布记录
```

- **深入阅读**：[文档总索引](docs/README.md) · [项目架构与目录职责](docs/architecture.md) · [完整使用指南](docs/usage.md) · [开发与发布规范](docs/development.md) · [测试分类说明](test/README.md)

---

## 安全与使用须知

- **合规测试**：请仅对拥有合法授权的目标服务执行连接与负载测试。直连模式仍可能受本机系统 VPN / TUN 网卡及路由表影响，本工具不是抓包驱动或 VPN 客户端。
- **明文风险**：开启「不做 TLS 握手」后，即便目标 URL 为 `https://` 也会直接发送未加密明文，切勿在其中携带真实口令或敏感数据。
- **本地脱敏**：代理密码、URL 与载荷历史以明文保存在本机，导出的日志也可能包含 Token 或凭证；对外分享截图、日志或压缩包前请务必脱敏（分发程序请使用 `package-windows.ps1` 生成的干净归档，不要直接打包运行过的目录）。
- **测试证书**：`test/fixtures/` 内置的证书与私钥均为公开的本地回环测试夹具，严禁用于任何真实线上服务。

---

## 许可证

本项目源码基于 [MIT License](LICENSE) 开源。随附的 OpenSSL 3 运行库（Apache License 2.0）及其他第三方依赖许可说明详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
