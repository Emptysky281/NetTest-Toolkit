<div align="center">

<img src="docs/assets/logo.svg" width="84" height="84" alt="NetTest Toolkit Logo" />

# NetTest Toolkit

**Step-by-Step TCP/TLS Protocol Workbench & Multi-Connection Network Diagnostics for Windows & Android**

[![CI](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/Emptysky281/NetTest-Toolkit/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/Emptysky281/NetTest-Toolkit?include_prereleases&label=Release&color=087D71)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20Android-11273A)](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%20%7C%20Dart%203.13-02569B?logo=flutter&logoColor=white)](pubspec.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-29CA9A.svg)](LICENSE)

**English** · [简体中文](README_ZH.md)

[Download Windows Portable](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest) · [Usage Guide (ZH)](docs/usage.md) · [Architecture (ZH)](docs/architecture.md) · [Development & Testing (ZH)](docs/development.md) · [Changelog (ZH)](CHANGELOG.md)

</div>

---

## Why NetTest Toolkit?

When debugging tricky client-side network issues—split-tunnel VPN rules, middlebox TLS resets, proxy handshake failures, or silent Keep-Alive drops—`curl` lacks interactive step-by-step state control and multi-connection visual comparison, while Wireshark alone does not give you a controllable traffic generator.

**NetTest Toolkit** is a zero-backend, native desktop and mobile diagnostics client built with Flutter that turns hard-to-reproduce network scenarios into an interactive workbench:

- **Step-by-Step TCP / TLS Handshake Dissection**: Powered by **OpenSSL 3 FFI + Memory BIO** on Windows and native **`SSLEngine`** bridging on Android. Step manually through TCP connect, `ClientHello` (with optional record fragmentation), per-record TLS handshake inspection, and staged HTTP request sending—or intentionally **skip the TLS handshake on `https://` targets** to send raw cleartext HTTP and observe middlebox/server behavior.
- **Real Named-Process Multi-Instance on Windows**: Spawn genuine independent executables (`nettest_A.exe`, `nettest_B.exe`) with distinct process names and PIDs in Task Manager—purpose-built for testing per-process VPN/TUN split-tunneling, firewall rules, and endpoint traffic policies, with real-time cross-process history sync and automatic cleanup of temporary runtime bundles.
- **Single-Socket Keep-Alive Reuse vs. Batch Multi-Connection**: Sequentially request up to 500 resources over **one persistent TCP/TLS socket** (including switching `Host` headers on the same port and holding idle connections to measure server Keep-Alive timeouts), or launch up to 5,000 separate connections with live `avg / p50 / p95 / max` breakdowns (`DNS / TCP / Proxy / TTFB`), throughput metrics, and CSV export.
- **Full Proxy Chain & Capture-Friendly Controls**: Supports Direct (compatible with transparent TUN/VPN hijacking), `SOCKS5`, `HTTP CONNECT`, and System Proxy; configurable local source port ranges (default `40000-40999` for clean Wireshark filtering), strict vs. permissive certificate verification, isolated per-tab HEX/text live logs, and streaming downloads (`.incomplete` tagging on interruption).

---

## Workbench Preview

On wide screens, configure requests on the left while inspecting live connection states and packet logs on the right. Drag dividers freely, collapse the parameter bar, or switch to a vertical split layout.

![Multi-connection workbench: per-row target URLs with side-by-side connection metrics and live logs](docs/screenshots/workbench-multi.png)

<details>
<summary><b>Expand: Single-Connection Timing Breakdown & Live Packet Log</b></summary>
<br />

![Single-connection workbench: DNS, TCP, TTFB latency, status code, and byte counters](docs/screenshots/workbench-single.png)

</details>

---

## Four Diagnostic Modes

Green status dots on the navigation rail indicate active tasks or held sockets. Every mode runs independently with isolated log buffers—clicking **Stop** affects only the current tab:

| Mode | Best For | Key Capabilities & Telemetry |
| --- | --- | --- |
| **Single Connection** | Quick endpoint checks or raw TCP reachability | Breaks down `DNS`, `TCP`, and `TTFB` latency, HTTP status, and TX/RX bytes; supports Keep-Alive loops and passive idle hold timing. |
| **Multi-Connection** | Batch probing, concurrency tests & latency comparison | Up to 5,000 URL rows (bulk paste / fill), configurable concurrency limit and connect interval; aggregates `p50/p95/max` percentiles and exports CSV. |
| **Connection Reuse** | Testing persistent sockets, connection pooling & virtual hosts | Sends up to 500 sequential requests over **a single** TCP/TLS connection (supports `/` relative paths and `Host` header switching on the same port). |
| **Staged TCP/TLS** | TLS handshake debugging, SNI/cert checks & custom byte framing | Step manually through each handshake and HTTP stage, inspect decoded TLS records and certificate chains, send escaped payloads (`\r \n \0 \xNN`), or half-close. |

The **Staged TCP/TLS** state flow works as follows:

```text
① TCP 3-Way Handshake ──▶ ② Send ClientHello (pause & wait, optional fragmentation) ──▶ ③ Advance TLS Handshake
                                                                                              │
                    ⑥ Send Empty Line (CRLF) ◀── ⑤ Send Headers ◀── ④ Send Request Line ◀─────┘
```

> **Tip**: Skip steps ②–③ for `http://` targets. For `https://`, wait until the TLS handshake completes before sending HTTP data (step ③ may take multiple clicks depending on handshake round-trips). Certificate verification is permissive by default so self-signed or expired targets can still be inspected; enable **Enforce Certificate Verification** in Settings or on the Staged tab to validate full chain, expiry, and hostname.

---

## Quick Start

### 1. Portable Installation (No SDK Required)

- **Windows x64 (Portable)**: Download the latest `NetTest-windows-x64-*.zip` from [GitHub Releases](https://github.com/Emptysky281/NetTest-Toolkit/releases/latest), extract **all files together into a writable folder**, and run `nettest.exe` (keep the EXE, DLLs, and `data/` directory side by side; no Flutter or Python installation needed).
- **Android**: Build per-ABI APKs from source (the repository uses test signing by default; configure your own signing key before formal distribution).

> **Upgrading from an older release**: To preserve previously saved URLs, disable the *"Clear on exit"* option in the old main window first and close all old instances. On first launch, the new build automatically imports legacy AppData history without overwriting existing portable files. Recreate any multi-instance windows from the new main executable.

### 2. Three Steps to Run a Diagnosis

1. In **Settings**, select your outbound mode (Direct / `SOCKS5` / `HTTP CONNECT` / System Proxy), connect & response timeouts (set `0` for unlimited wait to measure peer-initiated idle disconnects), and download folder.
2. Open **Single Connection**, **Multi-Connection**, or **Connection Reuse**, enter target URLs (or pick from **URL History** in the top bar), click Start, and inspect live packet logs in text or HEX view.
3. To test per-process proxy or firewall rules on Windows, click **Multi-Instance** (`多开`) in the top right and enter `nettest_A` or `nettest_B.exe` to launch a real named process.

<details>
<summary><b>How Windows Named-Process Multi-Instance & Portable History Work</b></summary>

- **Genuine Independent Executables**: Multi-instance does not merely rename a window title—it creates an isolated runtime copy with the chosen `.exe` filename and its own profile (verifiable under Task Manager → *Details* by EXE name and PID). Fixed local source port ranges are disabled by default on child instances to prevent port binding conflicts.
- **Real-Time Cross-Process Sync**: The main executable and all child instances share `url_history.json`, `payload_history.json` (up to 20 entries each), and `history_settings.json` alongside `nettest.exe`, synchronized via directory watchers and atomic cross-process lock files without overwriting active form edits.
- **Privacy-First Exit Cleanup**: Closing the main window **clears shared URL history by default** (leaving form inputs, payload history, logs, and downloads intact). Uncheck *"Clear shared URL history when main window exits"* under *Settings → URL History* if you want URLs persisted across sessions.
- **Organized Outputs & Bundle Reclamation**: Multi-instance downloads and CSV/log exports are grouped under `多开/<process_name>/<date_time_id>/`. Temporary ~35 MB runtime copies of closed instances are automatically reclaimed on the next launch or exit.

</details>

---

## Build & Test from Source

Verified toolchain: **Flutter 3.47.7** and **Dart 3.13.5** (Windows builds require Visual Studio with *Desktop development with C++*; Android builds require Android SDK & JDK).

```powershell
# Clone and fetch dependencies
git clone https://github.com/Emptysky281/NetTest-Toolkit.git
cd NetTest-Toolkit
flutter pub get

# Run Windows desktop app
flutter run -d windows

# Run static analysis and local regression suite (excludes public internet tests by default)
.\tool\check.ps1

# Include external network & badssl certificate end-to-end tests
.\tool\check.ps1 -IncludeExternalNetworkTests

# Build & package portable Windows x64 release ZIP with SHA-256 verification
.\tool\package-windows.ps1 -ReleaseDate 2026-12-24

# Build Android Release APKs split by ABI
flutter build apk --release --split-per-abi
```

---

## Project Layout & Documentation

```text
NetTest-Toolkit/
├── lib/core/          Networking engine: TCP/TLS sessions, multi/reuse runners, incremental HTTP parser, SOCKS5/CONNECT, OpenSSL FFI & portable history
├── lib/ui/            Workbench UI: 4 diagnostic modes, resizable split panes, bottom-anchored log scroller & multi-instance manager
├── windows/           Windows C++ runner and bundled OpenSSL 3 runtime DLLs
├── android/           Android project and Kotlin SSLEngine TLS bridge
├── test/              Unit, state, and widget regression suites plus local TLS fixtures
├── integration_test/  Desktop window and device end-to-end integration tests
├── tool/              Verification (check.ps1) and reproducible packaging scripts (package-windows.ps1)
└── docs/              Architecture, usage, development, and release documentation
```

- **Further Reading (Chinese)**: [Documentation Index](docs/README.md) · [Architecture & Module Boundaries](docs/architecture.md) · [Full Usage Guide](docs/usage.md) · [Development & Release Guide](docs/development.md) · [Test Suite Guide](test/README.md)

---

## Security & Usage Notes

- **Authorized Testing Only**: Only test endpoints and networks you are authorized to access. Direct mode may still follow system VPN/TUN routes; NetTest is a client diagnostic tool, not a packet capture driver or VPN service.
- **Cleartext Warning**: Checking *"Skip TLS Handshake"* transmits unencrypted plaintext even when the URL starts with `https://`. Never send real credentials or sensitive payloads in that mode.
- **Local Data Hygiene**: Proxy passwords, URL history, and payload history are stored locally in plaintext, and exported logs may contain tokens. Scrub sensitive data before sharing logs, and always distribute clean release ZIPs built via `package-windows.ps1` rather than zipping a used directory.
- **Test Certificates**: Certificates and private keys under `test/fixtures/` are public loopback test fixtures and must never be used in production.

---

## License

Source code in this repository is licensed under the [MIT License](LICENSE). Bundled OpenSSL 3 binaries (Apache License 2.0) and third-party dependency notices are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
