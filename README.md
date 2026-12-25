# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**Use your Gemini Web subscription inside Claude Code, Codex, OpenCode, and Grok Build — locally on `127.0.0.1` with zero API billing.**

**Gemini Web Studio** (`gemini-web-app`) is a native macOS 14+ SwiftUI control hub and menu bar app modeled on Google's native macOS `Gemini.app` design language. In one lightweight window it manages your local Anthropic + OpenAI-compatible gateway (`gemini-web-gateway`), MCP server (`gemini-web-mcp`), and native macOS auto-approver — with live queue/concurrency tuning, sticky-session prompt caching, one-click Chrome cookie refresh, two-step macOS permission guidance, and SHA-256 verified hot updates.

> [!NOTE]
> **Unofficial & Local-Only Notice:** This ecosystem interacts with the consumer Gemini Web interface via your own signed-in browser session on `127.0.0.1` with zero telemetry. It is an unofficial community project not affiliated with Google and may be subject to Google's Terms of Service or upstream changes — use the official Gemini or Vertex AI API for production or ToS-compliant workloads.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/studio-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/studio-light.png">
  <img alt="Gemini Web Studio v0.4.4 Light & Dark UI" src="docs/assets/studio-light.png">
</picture>

| Light Mode (Gemini.app Monochrome) | Dark Mode (GM3v13 Obsidian + Aurora) | Native Menu Bar Popover |
| :---: | :---: | :---: |
| ![Light Mode](docs/assets/studio-light.png) | ![Dark Mode](docs/assets/studio-dark.png) | <img alt="Native Menu Bar Popover (Dark)" src="docs/assets/studio-menubar-dark.png" width="240"> |

## Install or Upgrade (macOS Apple Silicon)

Install via **Homebrew Cask**:

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

Or download directly from [**GitHub Releases (`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest), or install/upgrade into `~/Applications` with SHA-256 verification in one terminal command:

```bash
bash -c 'set -euo pipefail; T=$(mktemp -d); trap "rm -rf \"$T\"" EXIT; J=$(curl -fsSL https://api.github.com/repos/Luckycat133/gemini-web-app/releases/latest); Z=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+-macos-arm64\.zip" | head -n1); S=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n1); N=$(basename "$Z"); curl -fSL "$Z" -o "$T/$N" && curl -fsSL "$S" -o "$T/SHA256SUMS.txt"; (cd "$T" && grep -F "$N" SHA256SUMS.txt | shasum -a 256 -c -); ditto -x -k "$T/$N" "$T/app"; mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Gemini Web Studio.app" && mv "$T/app/Gemini Web Studio.app" "$HOME/Applications/"; open "$HOME/Applications/Gemini Web Studio.app"'
```

After installation, use built-in **one-click SHA-256 verified hot updates** from **Settings & Updates**.

## Connect Claude Code / Codex / OpenCode in 10 Seconds

Once `gemini-web-gateway` is running locally via Studio on `http://127.0.0.1:18090`:

```bash
# Point Claude Code at your local Anthropic-compatible Gemini Web gateway
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

Or connect any OpenAI-compatible client (Codex, OpenCode, Grok Build, Zed, Devin Desktop, Open WebUI) to `http://127.0.0.1:18090/v1`, or register `gemini-web-mcp` from the **Modules** tab for one-click Deep Research, Nano Banana 3 image generation/editing, and web grounding inside your IDE.

## Features

| Area | What It Does |
| --- | --- |
| **Overview & Menu Bar** | Live gateway health, 1-click connectivity self-test (RTT + ready models), localized quota buckets, sticky-session cache hit rate, token estimates, and per-model telemetry for **Gemini 4** (`Auto`, `Helium` / `氦`, `Neon`, `Carbon`). |
| **Real-Time Queue & Concurrency** | Live active/queued monitor with zero-restart `PATCH /v1/gateway/config` tuning for `max_concurrency` (`1..16`), `max_queue`, and `queue_timeout_seconds` (`helium` & `auto` share open slots; `neon` and `carbon` use per-model lanes). |
| **Requests & Service Logs (Separated)** | Dedicated **Requests** telemetry stream (sticky hits, tool-call counts, `helium` filter with legacy `hydrogen` compatibility, 1-click error filter & expandable latency details) and dedicated **Service Logs** tailer (`Gateway` vs `Approver`, classifying gateway errors, canned/tool-amnesia refusal retries, and approver warnings), with zero prompt or cookie logging. |
| **Modular Lifecycle (`api` / `mcp` / `approve`)** | Install, upgrade (`uv tool`), start, stop, register MCP clients (`Claude Code`, `Claude Desktop`, `Antigravity`, `Grok Build`, `Devin Desktop`), and switch the background approver to Studio-hosted native mode (`--run-approver`). |
| **Two-Step macOS Permission Guide** | Docks a frosted `NSVisualEffectView` drag bar across the bottom of System Settings, live-detects macOS Privacy & Security vs Full Disk Access sub-pane transitions via `AXUIElement`, hides automatically during drags, and enables zero-prompt Chrome cookie refresh (`--once`). |
| **Native Gemini.app Design & Hot Updates** | GM3v13 Light & Dark palettes (`#FFFFFF` / `#131314`, `#F5F5F7` / `#1E1F20`, Dark-mode-only aurora, Liquid Glass hero capsule), instant **Auto / 中文 / EN** switching, Launch at Login (`SMAppService`), and SHA-256 verified GitHub Releases hot updates. |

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

- **`GeminiWebCoreKit`** (`Sources/GeminiWebCoreKit/`): Pure Foundation library (zero SwiftUI imports) containing the HTTP Control Plane client, LaunchAgent/module lifecycle manager, `config.json` editor, cookie-refresh runner, permissions diagnostics, log tailer, and `@MainActor` `AppStore`.
- **`GeminiWebStudio`** (`Sources/GeminiWebStudio/`): Native macOS 14+ SwiftUI application (`MenuBarExtra` + `WindowGroup` + headless `--once` mode).
- **Open Control Plane Spec** (`docs/CONTROL_PLANE_SPEC.md`): Documented HTTP/JSON contract for `gemini-web-gateway` (`>= 0.1.9`) so community developers can build Windows, Web, and TUI frontends.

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
