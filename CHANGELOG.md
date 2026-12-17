# Changelog

All notable changes to **Gemini Web Studio** (`gemini-web-app`) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-15

### Added

- **Workspace & Core Kit (`GeminiWebCoreKit`)**: Pure Foundation library with HTTP Control Plane client (`127.0.0.1:18090`), gateway models, LaunchAgent/module lifecycle management (`api` / `mcp` / `approve`), `config.json` editor, cookie-refresh runner, macOS permissions diagnostics, log tailer, and `@MainActor` `AppStore`.
- **macOS SwiftUI App (`GeminiWebStudio`)**: Native macOS 14+ desktop dashboard and `MenuBarExtra` hub with live Queue & Scheduler controls, dedicated **Web Conversation Auto-Approver** status/toggle card, usage/quota monitoring, high-readability logs, Permissions hub, and headless `--once` cookie-refresh compatibility.
- **App Bundle Packager (`scripts/bundle_app.sh`)**: Automated SwiftPM release/debug builder, `Info.plist` generator (`com.gemini-web-mcp.studio`), vector-rendered `.icns` app icon generator, codesign + verification pipeline, and `--install` support for `~/Applications/Gemini Web Studio.app`.
- **Open Control Plane Spec (`docs/CONTROL_PLANE_SPEC.md`)**: Complete HTTP/JSON v1 API reference for `gemini-web-gateway` (`>= 0.1.13`) covering `/health`, `/v1/models`, `/v1/quota`, `/v1/gateway/queue`, `/v1/gateway/config` (including runtime `web_task_approvals_enabled` & `task_prefer_conversation_allow` toggles), `/v1/gateway/stats` (including `web_task_approvals` telemetry), and `/v1/gateway/requests` for community Windows, Web, and TUI clients.
- **Repository Documentation**: Initial `README.md` and `CHANGELOG.md` under `AGPL-3.0-only`.

### Fixed

- **Quota & Health Telemetry (`GatewayClient`, `GatewayModels`, `AppStore`, `OverviewView`)**: Added support for live `gemini-web-core 0.1.11` `/v1/quota` schema (`current_5h`, `weekly`, `ai_credits_remaining`, `tier.label`) with fallback to prior schemas, decoded HTTP 503 quota JSON errors onto `QuotaSummary` instead of silently dropping them, and decoded/surfaced degraded health (`degraded_reasons`, `oldest_running_ms`, `oldest_queued_ms`) as a warning state rather than green `"Online"`.
- **Module & LaunchAgent Lifecycle (`ModuleManager`)**: Shared `bootstrapWithRetry` (300ms backoff, up to 5 retries) across service install and gateway approval-flag reconciliation, preserved custom `ProgramArguments` when reconciling or updating the `.api` plist, added `LimitLoadToSessionType: Aqua` and `ProcessType: Interactive` to the `.approve` plist, distinguished zero detected MCP clients and JSON parse errors from "already registered", and narrowed MCP unregister matching so unrelated `"gemini"` servers are never removed.
- **Cookie Refresh Runner (`CookieRefreshService`)**: Captured stdout and stderr concurrently to avoid pipe deadlocks, parsed sanitized structured JSON errors (`error.message` / `error.auth_reason`) on non-zero exit, respected `GEMINI_COOKIE_PATH` and stdout `data.cache_path` with pre/post cache mtime verification, and added explicit timeout tracking with `SIGTERM` → `SIGKILL` escalation.
- **Store, Logs & UI Polish (`AppStore`, `LogTailer`, `DesignSystem`, SwiftUI Views)**: Guarded overlapping module/config mutations with re-entrancy checks, version/generation tokens, and `gatewayBaseURL` validation before `UserDefaults` persistence; validated Loguru log levels and classified `[UNVERIFIED]` approver lines as warnings; cached `Date.VerbatimFormatStyle` in `Formatters.clockTime`; validated numeric queue timeouts, `<60s` TTL formatting, and empty process-session badges; replaced hardcoded `127.0.0.1:18090` labels with `store.gatewayBaseURL`; stripped `gemini-4-` prefixes in model colors and added `argon` to log filters; wrapped relative `"Updated ..."` labels in `TimelineView(.periodic(from: .now, by: 5))`.
