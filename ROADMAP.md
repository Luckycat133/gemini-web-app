# Gemini Web Studio Roadmap / 路线图

This roadmap tracks shipped milestones and planned work for **Gemini Web Studio** (`gemini-web-app`) and the open local Control Plane ecosystem. All work stays strictly within the local, reverse-engineered Gemini Web workflow (zero official Gemini/Vertex API key integration, zero telemetry).

## Shipped / 已交付 (`v0.4.x`)

- **Native GM3v13 macOS App & Menu Bar (`v0.4.0`–`v0.4.3`):** Light & Dark themes matching `Gemini.app`, adaptive custom sparkle menu bar icon, compact Obsidian popover, automatic system language (`en` / `zh-Hans`) + live switcher.
- **Real-Time Control Plane & Observability:** Live queue/concurrency tuning (`PATCH /v1/gateway/config`), Gemini 4 (`Auto`, `Helium`, `Neon`, `Carbon`) per-model telemetry, separated **Requests** & **Service Logs** views, and gateway error/refusal diagnostics.
- **Native Hosting & Hygiene:** Studio-hosted native macOS auto-approver (`--run-approver` supporting `watch` / `once` / `doctor`), LaunchAgent drift protection (`bootout` + `bootstrap`), logged headless cookie refresh (`--once` -> `gemini-cookie-refresh.log`), Launch at Login via user LaunchAgent, one-time first-run transparency notice, and SHA-256 verified GitHub Releases hot updates.

## Near-Term / 近期规划

- **Homebrew Cask Distribution:** Publish an official tap (`Luckycat133/homebrew-tap`) so macOS users can run `brew install --cask gemini-web-studio` alongside direct `.dmg` / 1-line installs.
- **Notarized & Signed Releases:** Evaluate Apple Developer ID signing + notarization for zero-Gatekeeper-friction installs while keeping local self-signing scripts for source builders.
- **Control Plane Catalog & Migrations:** Align with gateway Control Plane v1.2+ schema updates, cookie-refresh log viewer integration, and automated LaunchAgent health self-healing.

## Ecosystem / 跨平台生态

Built on the open HTTP contract in [`docs/CONTROL_PLANE_SPEC.md`](docs/CONTROL_PLANE_SPEC.md):

- **Windows Desktop Client:** Native tray + dashboard client managing `gemini-web-gateway`, `gemini-web-mcp`, and browser session refresh on Windows.
- **Web Dashboard & TUI Clients:** Lightweight browser and terminal UIs for headless Linux/macOS/SSH workflows.
- Want to build or list a community client? Open an [**Ecosystem Client Proposal**](https://github.com/Luckycat133/gemini-web-app/issues/new?template=ecosystem_client.yml).

## Long-Term / 长期方向

- **Multi-Profile Session Support:** Switch cleanly between isolated local browser profiles / accounts with per-profile quota visibility.
- **Gateway & Media Hardening:** Deeper observability for sticky-session prompt caching, long-running Deep Research operations, and local image/media artifact workflows.
- **One-Click Diagnostics Bundle:** Export strictly sanitized (zero-cookie, zero-prompt) health & version snapshots for faster community troubleshooting.
