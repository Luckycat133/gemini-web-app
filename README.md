# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**Use your Gemini Web subscription inside Codex, Claude Code, OpenCode, Zed, and Grok Build — locally on `127.0.0.1` with zero API billing.**

**Gemini Web Studio** (`gemini-web-app`) is a native macOS 14+ Universal (Apple Silicon + Intel) SwiftUI control hub and menu bar app modeled on Google's native macOS `Gemini.app` design language. In one lightweight window it manages your local Anthropic + OpenAI / Responses-compatible gateway (`gemini-web-gateway`), MCP server (`gemini-web-mcp`), and native macOS auto-approver — with 1-click IDE setup, live TTFT & queue/concurrency telemetry, sticky-session prompt caching, LAN multi-device sharing, one-click Chrome cookie refresh, two-step macOS permission guidance, and SHA-256 verified hot updates.

> [!NOTE]
> **Unofficial & Local-Only Notice:** This ecosystem interacts with the consumer Gemini Web interface via your own signed-in browser session on `127.0.0.1` with zero telemetry. It is an unofficial community project not affiliated with Google and may be subject to Google's Terms of Service or upstream changes — use the official Gemini or Vertex AI API for production or ToS-compliant workloads.

### 26-Second Walkthrough (1-Click Setup · Live TTFT Streaming · Queue & Menu Bar)

<p align="center">
  <img alt="Gemini Web Studio Demo — 1-Click Codex/Claude Code/OpenCode/Zed Setup, Live TTFT Streaming, Queue & Menu Bar" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
  <sub>Prefer full 1440×900 30fps HD? Download <a href="https://github.com/Luckycat133/gemini-web-app/releases/latest/download/gemini-web-studio-demo.mp4"><code>gemini-web-studio-demo.mp4</code></a> from the latest GitHub Release.</sub>
</p>

| Light Mode (Gemini.app Monochrome) | Dark Mode (GM3v13 Obsidian + Aurora) | 1-Click Connect Hub (Codex · Claude · OpenCode · Zed) | Native Menu Bar |
| :---: | :---: | :---: | :---: |
| ![Light Mode](docs/assets/studio-light.png) | ![Dark Mode](docs/assets/studio-dark.png) | ![Connect Apps](docs/assets/studio-connect-dark.png) | <img alt="Native Menu Bar Popover (Dark)" src="docs/assets/studio-menubar-dark.png" width="210"> |

## Why Gemini Web Studio?

| Capability | Gemini Web Studio (`v0.5.5`) | Raw Proxy Scripts | Pay-As-You-Go Official API |
| --- | :---: | :---: | :---: |
| **API Billing** | **$0 (uses existing Gemini Web plan)** | $0 | Per-token billing |
| **1-Click IDE Config (`.bak` safe)** | **Codex · Claude Code · OpenCode · Zed** | Manual JSON/TOML edits | Manual API keys |
| **Protocols Supported** | **OpenAI `/v1/responses`, `/v1/chat/completions`, Anthropic `/v1/messages`, MCP** | Usually single endpoint | Provider-specific |
| **Real-Time TTFT, Queue & Prompt Cache UI** | **Native macOS SwiftUI + Menu Bar** | Terminal logs only | Cloud console |
| **Auto-Heal (Refusal / Tool Recovery)** | **Built-in structural recovery + retries** | Fails on formatting drift | Native |
| **macOS Architecture** | **Universal (Apple Silicon + Intel)** | CLI only | N/A |

## Install or Upgrade (macOS 14+ Universal: Apple Silicon & Intel)

Install via **Homebrew Cask**:

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

Or download directly from [**GitHub Releases (`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest), or install/upgrade into `~/Applications` with SHA-256 verification in one terminal command:

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

After installation, use built-in **one-click SHA-256 verified hot updates** from **Settings & Updates**.

## Connect Codex / Claude Code / OpenCode / Zed in 10 Seconds

Open **Connect Apps** inside Gemini Web Studio and click **One-Click Configure** (automatically backs up your config to `.bak` and creates an isolated provider without overwriting your GPT or official API defaults).

Or connect manually via environment variables:

```bash
# Claude Code (Anthropic Messages API)
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# Any OpenAI / Responses-compatible app (Codex, OpenCode, Zed, Grok Build, Devin Desktop, Open WebUI)
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## Features

| Area | What It Does |
| --- | --- |
| **Overview & Menu Bar** | Live gateway health, 1-click **Connect Apps** shortcut, connectivity self-test (RTT + ready models), localized quota buckets, sticky-session cache hit rate, token estimates, and per-model **TTFT & latency** telemetry for **Gemini 4** (`Auto`, `Helium`, `Neon`, `Carbon`). |
| **1-Click Connect & LAN Sharing** | Auto-detect and configure **Codex**, **Claude Code**, **OpenCode**, and **Zed** with `.bak` backups; tier-aware model filtering (`Free` / `Plus` / `Pro` / `Ultra`); 1-click **LAN Multi-Device Sharing** (`0.0.0.0` + 32-hex API key). |
| **Real-Time Queue & Concurrency** | Live active/queued monitor with zero-restart `PATCH /v1/gateway/config` tuning for `max_concurrency` (`1..16`), `max_queue`, and `queue_timeout_seconds`. |
| **Requests & Service Logs (Separated)** | Dedicated **Requests** telemetry stream (live **TTFT**, sticky hits, tool-call counts, 1-click error filter & expandable details) and dedicated **Service Logs** tailer (`Gateway` vs `Approver`) with 1-click **Copy Diagnostics** (sanitized, zero secrets). |
| **Modular Lifecycle (`api` / `mcp` / `approve`)** | Install, upgrade (`uv tool`), start, stop, register MCP clients (`Claude Code`, `Claude Desktop`, `Antigravity`, `Grok Build`, `Devin Desktop`), and run the background approver in Studio-hosted native mode (`--run-approver`). |
| **Two-Step macOS Permission Guide** | Docks a frosted `NSVisualEffectView` drag bar across System Settings, live-detects Privacy & Security → Full Disk Access transitions via `AXUIElement`, and enables zero-prompt Chrome cookie refresh (`--once`). |
| **Native Gemini.app Design & 6 Languages** | GM3v13 Light & Dark palettes, instant **System / EN / 简体中文 / 繁體中文 / 日本語 / 한국어 / Español** switching, Launch at Login (`SMAppService`), and SHA-256 verified GitHub Releases hot updates. |

## Ecosystem Architecture

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |   Shared auth, transport & web client    |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|  Local HTTP API +   |         |   MCP Server for IDEs   |        |  macOS/Web approval   |
|  Control Plane v1   |         |   & coding agents       |        |  automation helper    |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | Open Control Plane HTTP API (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         | Community Windows |          | Community Web /   |
| Gemini Web Studio   |         |  Desktop Clients  |          |   TUI Clients     |
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`** (`Sources/GeminiWebCoreKit/`, 39 Swift files + bundled `Resources/Localization/catalog.json`): Pure Foundation library (zero SwiftUI imports) with the HTTP Control Plane client, parallel `ModuleManager` LaunchAgent lifecycle, `config.json`/TOML/JSONC editors, cookie-refresh runner, macOS permissions diagnostics, fast `LogTailer`, `SecureFileIO` (`O_NOFOLLOW`/`0o600`), `@MainActor` `AppStore`, and a bundled 6-language JSON localization catalog loaded via `Bundle.module`.
- **`GeminiWebStudio`** (`Sources/GeminiWebStudio/`, 25 Swift files): Native macOS 14+ SwiftUI application (`MenuBarExtra` + `WindowGroup` + headless `--once` / `--run-approver` modes) built on unified Studio theme components (`StudioSurface`, `StudioMetricTile`, `StudioInputBox`, `StudioFilterPopover`).
- **v2 Lean-Fast Footprint & Performance**: `-50.9%` source LOC (`11,721L` across `Sources/` + `scripts/`, every Swift file `<= 350L`) and `-53.7%` total LOC (`13,908L` including tests) with **0 compiler warnings** in debug and release builds, delivering **143×–390×** release hot-path speedups (cookie sanitization, clean redaction, ISO-8601 parsing, interpolated localization) and **5.1×** faster parallel `ModuleManager` status scans.
- **Open Control Plane Spec** (`docs/CONTROL_PLANE_SPEC.md`): Documented HTTP/JSON contract for `gemini-web-gateway` (`>= 0.1.9`) so community developers can build Windows, Web, and TUI frontends.
- **[flow-music-mcp](https://github.com/Luckycat133/flow-music-mcp)**: Standalone MCP server & CLI for Google Flow Music (Lyria 4 full songs, Producer Chat, stems, uploads, projects/playlists, AI music videos, zero-touch Studio Chrome cookie auto-sync).
- **[google-flow-mcp](https://github.com/Luckycat133/google-flow-mcp)**: Standalone MCP server & CLI for Google Flow (`flow.google.com` credits, 221-model catalog, projects/scenes/collections, media search/download, status polling & applets).

## Quickstart

### Requirements

- macOS 14.0 (Sonoma) or later
- Swift 6.0+ toolchain (Xcode 16+ or Command Line Tools)
- Running `gemini-web-gateway` (`>= 0.1.9`) on `http://127.0.0.1:18090` (optional for offline tests)

### Run Unit Tests

All tests in `GeminiWebCoreKitTests` run offline with injected paths and mocked HTTP transport:

```bash
swift test
```

### Build & Install `.app` Bundle

Build a release binary, generate the macOS app icon, assemble `dist/Gemini Web Studio.app`, codesign it, and install it into `~/Applications/Gemini Web Studio.app`:

```bash
./scripts/bundle_app.sh --install
```

Optional flags:

```bash
./scripts/bundle_app.sh --debug                     # Debug build in dist/
./scripts/bundle_app.sh --sign "Developer ID ..."   # Custom codesign identity (or set CODESIGN_IDENTITY)
```

### Headless Cookie Refresh (`--once`)

Gemini Web Studio supports headless one-shot cookie refresh compatible with LaunchAgent / cron automation:

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## Building Community Clients (Windows / Web / TUI)

Want to build a cross-platform frontend or terminal dashboard? See [`docs/CONTROL_PLANE_SPEC.md`](docs/CONTROL_PLANE_SPEC.md) for the complete Open Control Plane HTTP API v1 contract, polling cadence guidance, authentication headers, and `GEMINI_API_CORS_ORIGINS` setup.

## Privacy & Security

- **Local-only:** Communicates exclusively with your local gateway (`127.0.0.1:18090`) and local service files.
- **Zero telemetry upload:** No analytics, crash-reporting beacons, or third-party trackers.
- **Zero prompt or cookie logging:** Neither the Control Plane API nor Gemini Web Studio stores or displays prompt bodies, response text, or raw cookie values in logs or UI state.

## Roadmap & Contributing

- **Roadmap:** See [`ROADMAP.md`](ROADMAP.md) for shipped `v0.4.x` highlights and upcoming milestones (Homebrew Cask, notarized distribution, Windows / Web / TUI Control Plane clients, multi-profile support).
- **Contributing:** PRs and bug reports are welcome — read [`CONTRIBUTING.md`](CONTRIBUTING.md) before opening a pull request.
- **Security & Privacy:** Never paste browser cookies or `__Secure-*PSID` tokens in issues; see [`SECURITY.md`](SECURITY.md) for private disclosure and local-only security guarantees.
- **Community Q&A:** Join [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions) for setup help, ideas, and ecosystem client proposals.

## Frequently Asked Questions (FAQ)

- **How do I connect Claude Code, Codex, OpenCode, or Zed to my Gemini Web subscription?** Install Gemini Web Studio via Homebrew (`brew install --cask luckycat133/tap/gemini-web-studio`), open the **Connect Apps** tab, and click **One-Click Configure** — Studio writes an isolated provider (auto `.bak` backup) without overwriting your GPT or official API defaults.
- **Does Gemini Web Studio support Intel Macs as well as Apple Silicon?** Yes. Starting with `v0.4.5`, Releases and Homebrew Cask distribute a macOS Universal (`arm64` + `x86_64`) binary for macOS 14+ (Sonoma and newer).
- **Which Gemini subscription tiers are supported?** Verified `Free`, `Plus`, `Pro`, and `Ultra` accounts are detected automatically via `/health` (`account_tier`), and unavailable Gemini 4 models are filtered automatically.
- **Can I share one Mac's gateway with other Macs, Windows PCs, or phones on my LAN?** Yes — enable **LAN Multi-Device Sharing** in the **Connect Apps** tab to bind `0.0.0.0`, auto-generate a 32-hex Bearer API key, and keep browser cookie refreshes exclusively on the host Mac.
- **Is this affiliated with Google?** No. It is an unofficial, local-only community project with zero telemetry. Use the official Gemini or Vertex AI API for production or ToS-compliant workloads.

## License

Licensed under the GNU Affero General Public License v3.0 only ([`AGPL-3.0-only`](LICENSE)).
