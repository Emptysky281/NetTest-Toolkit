<div align="center">

<img src="docs/assets/logo.svg" width="84" height="84" alt="NetTest Toolkit Logo" />

# NetTest Toolkit

**Step-by-Step TCP/TLS Protocol Workbench & Multi-Connection Network Diagnostics for Windows & Android**

[![CI](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/Emptysky281/NetTest-Toolkit?sort=date&label=Release&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20Android-11273A)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%20%7C%20Dart%203.13-02569B?logo=flutter&logoColor=white)](pubspec.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-29CA9A.svg)](LICENSE)

[![All downloads](https://img.shields.io/github/downloads/Emptysky281/NetTest-Toolkit/total?style=flat-square&label=Total%20downloads&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases)
[![Latest release downloads](https://img.shields.io/github/downloads/Emptysky281/NetTest-Toolkit/latest/total?style=flat-square&label=Latest%20downloads&color=2563EB)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)

[简体中文](README.md) · **English**

[Download Windows Portable](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) · [Usage Guide (ZH)](docs/usage.md) · [Architecture (ZH)](docs/architecture.md) · [Development & Testing (ZH)](docs/development.md) · [Changelog (ZH)](CHANGELOG.md)

</div>

---

NetTest is a network diagnostics client for **Windows and Android**. Inspect DNS, TCP, TLS and time to first byte (TTFB), or compare fresh connections with requests sent over one persistent connection.

<sub>Downloads count GitHub Release assets, including app packages, source archives and checksums. They are not unique users.</sub>

## Quick start

1. Download `NetTest-windows-x64-*.zip` from the [latest release](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest). Extract the entire archive to a writable folder and run `nettest.exe`. Keep the DLLs and `data/` with the executable. Flutter is not required to run the app.
2. In Settings (设置), select a direct connection, SOCKS5, HTTP CONNECT or the system proxy. Adjust timeouts and the output directory as needed.
3. In Single connection (单连接), enter a URL you are authorized to test and click **建立连接并请求**. Check the timing summary and live traffic log.

**Android** requires a source build. The current release configuration uses a test signing key. Replace it before distributing an APK.

> [!WARNING]
> HTTPS certificate verification is off by default. Enable **强制校验证书** to check the chain, validity and hostname. Skipping the TLS handshake (**不做 TLS 握手**) sends plaintext even for `https://` URLs.

## Choose a test mode

| Mode | What it does |
| --- | --- |
| Single connection · 单连接 | Open TCP only or send an HTTP request. Inspect DNS, TCP, TTFB, status codes and byte counts. |
| Multiple connections · 多连接 | Open one connection per row, up to 5,000 rows. Paste repeated URLs, compare success rates, p50, p95 and throughput, and export CSV. |
| Connection reuse · 连接复用 | Request up to 500 resources sequentially over one TCP/TLS connection. Inspect timing and saved files per resource. |
| Manual stages · 分阶段 | Step through TCP, TLS and HTTP, inspect replies or send custom bytes. |

<details>
<summary>Compare new connections with connection reuse</summary>

If your local HTTP server supports keep-alive and serves both paths, paste these URLs into both test modes:

```text
http://127.0.0.1:8080/health
http://127.0.0.1:8080/api/status
```

In **多连接**, set concurrency and requests per connection to `1`. In **连接复用**, the first URL determines the connection target. Later entries may use relative paths such as `/api/status`. All URLs must share the same scheme and port. Compare the connection details and TTFB for the second request, or export both runs as CSV.

</details>

<details>
<summary>Manual handshake sequence</summary>

Manual TLS uses OpenSSL 3 memory BIOs on Windows and the system `SSLEngine` on Android.

1. Establish TCP. This completes the three-way handshake, not just a SYN.
2. For HTTPS, send ClientHello and wait for the server. Continue the TLS handshake until it completes. Plain HTTP skips this step.
3. Send the request line, headers and terminating blank line.

</details>

## Workbench

On wide screens, configure requests on the left and inspect results and logs on the right. Drag the dividers to resize the panes. Narrow screens use a stacked layout. Stopping a test affects only its own tab.

![Multiple connections with per-connection timing and live logs](docs/screenshots/workbench-multi.png)

<details>
<summary>Single connection overview and traffic log</summary>

![Single connection showing DNS, TCP, TTFB, status and byte counts](docs/screenshots/workbench-single.png)

</details>

Filter logs by source, switch to HEX, save or clear entries. Interrupted downloads are marked `.incomplete`.

## Windows instances and shared history

Click **多开**, enter a name such as `nettest_A` or `nettest_B.exe`, then click **启动新实例**. Use the Details tab in Task Manager to identify processes by name and PID.

- **Shared:** the 20 most recent URLs, 20 payloads and URL cleanup preference. Changes appear in other windows launched from the same main executable, including nested instances. They never replace drafts or trigger requests.
- **Independent:** forms, proxy settings, running tests, logs and output directories. Fixed local port ranges are disabled in new instances by default.
- **Output:** files are grouped under `多开/<process>/<date_time_id>/` in the main output directory. The folder icon opens the current instance’s output directory.

**Closing the main window normally clears URL history by default.** Payload history, forms and downloads are retained. To keep URLs between sessions, uncheck **主窗口退出时清空共享 URL 历史** under **设置 → URL 历史** in any window.

<details>
<summary>Upgrading and sharing safely</summary>

To keep old URLs, disable cleanup in the old main window before closing it. Close all old windows, start the new executable and recreate child instances. The first upgrade attempts to import old records without overwriting existing portable files.

`url_history.json`, `payload_history.json` and `history_settings.json` are created beside the main `nettest.exe` as needed. History is plaintext and may contain tokens or request bodies. Share the original ZIP, not a used application directory. Redact logs before sharing.

</details>

## Build from source

Tested with Flutter 3.47.7 and Dart 3.13.5. Windows builds require the Visual Studio **Desktop development with C++** workload. Android builds require the Android SDK and a JDK.

```powershell
git clone https://github.com/Emptysky281/NetTest-Toolkit.git
cd NetTest-Toolkit
flutter pub get
flutter run -d windows
```

<details>
<summary>Checks and packaging</summary>

```powershell
# Static analysis and local regression tests
.\tool\check.ps1

# Optional: include tests that contact external servers
.\tool\check.ps1 -IncludeExternalNetworkTests

# Windows: use a date with matching notes under docs/releases/
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# Android: build separate APKs by architecture
flutter build apk --release --split-per-abi
```

Windows packages land in `dist/archive/windows/<date>/`. The script refuses to overwrite an existing archive.

</details>

[Architecture (中文)](docs/architecture.md) · [Testing (中文)](test/README.md) · [Documentation (中文)](docs/README.md)

Only test authorized targets. System VPNs, TUN interfaces and routing can affect direct connections. Certificates and keys in `test/fixtures/` are for local tests only. Proxy passwords may also be stored locally in plaintext.

## License

Source code in this repository is licensed under the [MIT License](LICENSE). Bundled OpenSSL 3 binaries (Apache License 2.0) and third-party dependency notices are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
