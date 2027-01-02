# gemini-web-app (Gemini Web Studio)

Standalone macOS SwiftUI desktop app and menu bar hub for the Gemini Web ecosystem (`api` / `mcp` / `approve`), absorbing cookie-refresh (`--once` compatible) with a live Dashboard, Queue & Scheduler controller, Module manager, Log viewer, and Permissions hub.

## Architecture (v2 Lean-Fast)
- `Sources/GeminiWebCoreKit/` (39 Swift files + `Resources/Localization/catalog.json`): Pure Foundation library (zero SwiftUI dependency) for the HTTP Control Plane client (`127.0.0.1:18090`), parallel `ModuleManager` / LaunchAgent lifecycle, `config.json`/TOML/JSONC editing, cookie refresh, macOS permissions diagnostics, fast `LogTailer`, `SecureFileIO` (`O_NOFOLLOW`/`0o600`), `@MainActor` `AppStore` (`@ObservationIgnored` internal bookkeeping), and bundled 6-language JSON localization loaded via `Bundle.module`.
- `Sources/GeminiWebStudio/` (25 Swift files): SwiftUI macOS 14+ application (`MenuBarExtra` + `WindowGroup` Dashboard + headless `--once` / `--run-approver` modes) built on unified `Theme/` components (`StudioSurface`, `StudioMetricTile`, `StudioInputBox`, `StudioFilterPopover`).
- `Tests/GeminiWebCoreKitTests/` (18 Swift files): Offline unit & release benchmark tests using shared `TestSupport.swift` (`TestHTTPProtocol`, `InMemoryUserDefaults`, 0 leaked plists in `~/Library/Preferences/`). Never touch live user `~/Library/LaunchAgents`, `~/.config`, or live localhost ports unless mocked.
- `scripts/bundle_app.sh`: Builds release binary, copies SwiftPM `*.bundle` resources (including `catalog.json`) into `Contents/Resources/`, and assembles `dist/Gemini Web Studio.app` with icon and codesign.
- `docs/CONTROL_PLANE_SPEC.md`: Open HTTP Control Plane contract for community Windows / Web / TUI clients.

## Rules
- Never store or log prompt/response bodies or raw cookie values in UI logs, telemetry, or git commits.
- Keep `GeminiWebCoreKit` free of SwiftUI imports so `swift test` runs headless cleanly.
- All file paths (`~/Library/LaunchAgents`, `~/.config/gemini-auto-approver/config.json`, `~/.local/state/...`) must be injectable in services for isolated unit testing.
- **Mac `Gemini.app` Bridge Auto-Heal Gate**: Active health/heartbeat probes must detect dead modules or disconnected Mac `Gemini.app` bridges, auto-reconnect or send a recovery handshake, and verify live re-attachment without manual user intervention.
- **Auto-Heal Pre-Release Gate**: Any change touching module lifecycle, `gemini-auto-approver`, or Mac bridge routing must include an automated disconnect/re-attach recovery test in `GeminiWebCoreKitTests`.
- Keep Connect / Hub UI compact and non-destructive: write only isolated provider blocks (`[model_providers.gemini-web]`, OpenCode `providers.gemini-web`), and never lock top-level `model` in `~/.codex/config.toml`.
- Never remove non-local/third-party `ANTHROPIC_BASE_URL` or `ANTHROPIC_API_KEY` unless matching Studio's active gateway URL.
- Unify desktop and web-chat auto-approver settings with per-rule toggles, and use locale-agnostic card matching rather than brittle per-locale hardcoded lists.
- Keep version numbers single-sourced across sidebar, main view, and updater; provide monitoring/observability across all product lines (including MCP, not only API).
- On transient external API failures, retry or mitigate rather than silently switching away from the user-requested method.
- Parse external TOML/JSONC configs defensively (preserving comments, multiline arrays/strings, child subtables, and CRLF via `.isNewline`), keep Swift files `<= 350` lines, and sync all 6 locales (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`) in `Sources/GeminiWebCoreKit/Resources/Localization/catalog.json` whenever UI copy changes.
- Verify changes with `swift build` (0 warnings), `swift build -c release` (0 warnings), and `swift test` (0 leaked plists in `~/Library/Preferences/`) before committing.
