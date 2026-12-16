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
