# Gemini Web Studio

**Gemini Web Studio** (`gemini-web-app`) is a native macOS 14+ SwiftUI desktop app and menu bar hub for the Gemini Web ecosystem. It replaces standalone cookie-refresh helpers with a unified control center for installing and configuring modular services (`api` / `mcp` / `approve`), tuning the live gateway queue and scheduler, monitoring usage and high-readability logs, and managing macOS permissions with a System Settings-docked drag bar.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/studio-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/studio-light.png">
  <img alt="Gemini Web Studio Light & Dark UI" src="docs/assets/studio-light.png">
</picture>

<details>
<summary>View both Light & Dark themes</summary>

| Light Mode (Monochrome Liquid Glass) | Dark Mode (Midnight Obsidian Glass) |
| :---: | :---: |
| ![Light Mode](docs/assets/studio-light.png) | ![Dark Mode](docs/assets/studio-dark.png) |

</details>

## Install Prebuilt macOS App (Recommended)

Download the latest signed macOS archive (`GeminiWebStudio-v*.zip` or `.dmg` + `SHA256SUMS.txt`) from [**GitHub Releases**](https://github.com/Luckycat133/gemini-web-app/releases), drag `Gemini Web Studio.app` into `~/Applications`, and use built-in **one-click SHA-256 verified hot updates** from inside the app thereafter.

## Features

| Area | What It Does |
| --- | --- |
| **Menu Bar & Dashboard** | Live gateway health, 1-click self-test (RTT + ready models), auth status, localized quota buckets, sticky-session cache hit rate, token estimates, and per-model latency. |
| **Queue & Scheduler** | Real-time active/queued request monitor with hot-reloading controls for `max_concurrency` (`1..16`), `max_queue` (`null` or `0..1000`), and `queue_timeout_seconds` (`0..3600`). |
| **Modular Lifecycle (`api` / `mcp` / `approve`)** | Install, upgrade (`uv tool`), start, stop, and configure `LaunchAgent` services and `~/.config/gemini-auto-approver/config.json` from one place, including Studio-hosted native auto-approval (`--run-approver`). |
| **Built-in Cookie Refresh (`--once`)** | Absorbs standalone macOS cookie-refresh helpers; supports both interactive refresh and headless `--once` CLI execution for scheduled tasks. |
| **High-Readability Logs** | Tail service logs and inspect recent structured gateway request metadata with expandable details and zero prompt/cookie logging. |
| **GitHub Releases Hot-Updates & Launch at Login** | One-click binary updates directly from GitHub Releases (SHA-256 verified via `CryptoKit`, auto re-signed with your local signing cert so macOS TCC permissions survive updates) plus native `SMAppService` Launch at Login. |
| **Authentic Gemini macOS Design (`DESIGN.md`)** | Reverse-engineered GM3v13 Light & Dark palettes with midnight-indigo radial aurora, translucent glass cards, live **Auto / 中文 / EN** language switcher, and Light / Dark / Auto theme switcher. |
| **Docked macOS Permission Drag Bar** | Tracks `System Settings` via `CGWindowListCopyWindowInfo`, docks a frosted `NSVisualEffectView` drag bar across its bottom margin, hides automatically once dragging starts so it never blocks the drop list, and auto-switches the approver to native mode upon grant. |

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

## License

Licensed under the GNU Affero General Public License v3.0 only ([`AGPL-3.0-only`](LICENSE)).
