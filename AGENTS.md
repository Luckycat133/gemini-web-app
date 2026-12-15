# gemini-web-app (Gemini Web Studio)

Standalone macOS SwiftUI desktop app and menu bar hub for the Gemini Web ecosystem (`api` / `mcp` / `approve`), absorbing cookie-refresh (`--once` compatible) and providing a live Dashboard, Queue & Scheduler controller, Module manager, Log viewer, and Permissions hub.

## Architecture
- `Sources/GeminiWebCoreKit/`: Pure Foundation library (zero SwiftUI dependency) for HTTP Control Plane client (`127.0.0.1:18090`), module/LaunchAgent lifecycle, `config.json` editing, cookie refresh, macOS permissions diagnostics, log tailing, and `@MainActor` `AppStore`.
- `Sources/GeminiWebStudio/`: SwiftUI macOS 14+ application (`MenuBarExtra` + `WindowGroup` Dashboard + headless `--once` cookie refresh mode).
- `Tests/GeminiWebCoreKitTests/`: Offline unit tests (never touch live user `~/Library/LaunchAgents`, `~/.config`, or live localhost ports unless mocked).
- `scripts/bundle_app.sh`: Builds release binary and assembles `dist/Gemini Web Studio.app` with icon and codesign.
- `docs/CONTROL_PLANE_SPEC.md`: Open HTTP Control Plane contract for community Windows / Web / TUI clients.

## Rules
- Never store or log prompt/response bodies or raw cookie values in UI logs, telemetry, or git commits.
- Keep `GeminiWebCoreKit` free of SwiftUI imports so `swift test` runs headless cleanly.
- All file paths (`~/Library/LaunchAgents`, `~/.config/gemini-auto-approver/config.json`, `~/.local/state/...`) must be injectable in services for isolated unit testing.
- Verify changes with `swift build` and `swift test` before committing.
