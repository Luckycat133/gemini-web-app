# Changelog

All notable changes to **Gemini Web Studio** (`gemini-web-app`) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- **v2 Lean-Fast Swift Architecture (`Sources/`, `Tests/`, `scripts/bundle_app.sh`)**:
  - **Codebase & Modularity**: Reduced `Sources/ + scripts/` by **50.9%** (`23,855L → 11,721L`, 68 files) and `Tests/` by **64.5%** (`6,154L → 2,187L`, 18 files with shared `TestSupport.swift`), for a **53.7%** total reduction (`30,009L → 13,908L`); every Swift source file is `<= 350` lines (max `329L`) with **0 compiler warnings** in both debug and release builds.
  - **Bundled 6-Language JSON Catalog (`Resources/Localization/catalog.json`)**: Replaced 12 compiled Swift lookup tables with a single packaged JSON catalog (475 exact keys + 96 ordered patterns across `zh-Hant`, `ja`, `ko`, `es`) loaded via `Bundle.module` and copied into `Contents/Resources/` by `scripts/bundle_app.sh`.
  - **Hot-Path Performance & Parallel `ModuleManager`**: Delivered **143×–390×** release speedups on cookie sanitization (`390×`), clean redaction (`355×`), ISO-8601 parsing (`256×`), and interpolated localization (`143×`), alongside **6.9×** log parsing, **5.1×** parallel cold `ModuleManager` status scans, **3.3×** 4 MB cold log tailing, and `@ObservationIgnored` internal bookkeeping in `AppStore`.
  - **Unified Studio Theme Components**: Consolidated reusable `StudioFilterPopover`, `StudioMetricTile`, `StudioInputBox`, `StudioSurface`, and `NSPasteboard.copyString(_:)`, pruning dead views while preserving 100% of `SecureFileIO` (`lstat`/`O_NOFOLLOW`/`0o600`), 6-language parity, and release test/benchmark coverage.

## [0.5.5] - 2027-01-01

### Fixed
- **MCP Monitor Live SQLite Schema & Ledger Precedence (`MCPMonitorService+SQLite.swift`, `MCPMonitorService.swift`)**: Inspected `PRAGMA table_info` for `operations` and `operation_artifacts` so live tables without `updated_at`/`created_at` columns (`local_path`/`path` + `rowid` fallback) no longer fail `sqlite3_prepare_v2` silently; prioritized state-root `operations.sqlite3`/`cleanup.sqlite3` ahead of legacy `dsh/` fallback with `(operation_id, local_path)` artifact deduplication.
- **Gateway Payload & ISO-8601 Decoding (`MCPMonitorModels.swift`)**: Added resilient decoding for optional `artifact_count` and Unix epoch, standard ISO-8601, and fractional-second ISO-8601 `observed_at` timestamps.
- **State Sync, MCP UI & Log Viewer (`AppStore*`, `MCPMonitorView*`, `LogTailer.swift`, `LogsView*`, `RequestsView*`)**: Added `connectionGeneration` guard on `refreshMCPMonitor()`, cleared `mcpMonitor` in `clearTelemetryState()`, triggered MCP monitor refresh inside `refreshAll()`, consolidated 3x refresh coalescing loops via `runCoalescedRefresh`, fixed remote `"gateway"` source detection and `pending`/`accepted`/`canceled` filter coverage in `MCPMonitorView`, added Python stdlib timestamped log parsing (`YYYY-MM-DD HH:MM:SS LEVEL logger: message`) and approver downgrade/auto-heal & gateway suppressed post-emission `.warning` classification in `LogTailer`, aligned untimestamped log lines cleanly, and cancelled copy-feedback tasks on view disappear.
- **Test Hygiene (`TestUserDefaults.swift`)**: Replaced disk-backed test `UserDefaults` suites with `InMemoryUserDefaults` and `@MainActor` async `setUp`/`tearDown`, eliminating all Swift concurrency warnings and leaked test plists in `~/Library/Preferences/`.

### Changed
- Bumped `Gemini Web Studio` version defaults to `0.5.5` (build `11`) across `UpdateService`, `AppStore`, `scripts/bundle_app.sh`, `scripts/release.sh`, and localized READMEs.
- Added 6-language localization for `gemini_notebook_chat` (`Notebook Chat`) in the MCP Monitor tool list.
- Modularized all oversized Swift source files (`<= 343` lines across all files in `Sources/`) into cohesive extensions and models while keeping 6-language localization 100% aligned.

## [0.5.4] - 2026-12-31

### Changed
- Bumped `Gemini Web Studio` version defaults to `0.5.4` (build `10`) across `UpdateService`, `AppStore`, `scripts/bundle_app.sh`, and `scripts/release.sh`.
- Native macOS craft UI redesign: vibrancy sidebar, unified 12pt/8pt/7pt radius hierarchy, royal-blue dark/light accent, grouped `.switch` rows, `StudioTextField`/`StudioStepperControl`, hoisted Settings top-bar tabs, popover filter controls, MenuBar KPI layout fix, and privacy-safe `~/` path display.

## [0.5.3] - 2026-12-26

### Changed
- Bumped `gemini-web-app` version defaults from `0.5.2` to `0.5.3` across `scripts/bundle_app.sh`, `scripts/release.sh`, `AppStore`, and `UpdateService`.
- Added automatic migration for legacy `StartInterval` / `KeepAlive` cookie-refresh LaunchAgent plists and removed unused `GeminiAuroraBackdrop`.

## [0.5.2] - 2026-12-26

### Fixed
- Avoid nested vertical `ScrollView` inside `SettingsView` when `PermissionsView` is rendered with `embedded == true`.
- Enforce `0600` private permissions and symlink protection (`O_NOFOLLOW`) on `LANSharingService` plist writes via `SecureFileIO.writeAtomicPrivateFile`.
- Sync `ConnectView` LAN sharing draft controls on external `store.lanSharingEnabled` / `store.apiKey` updates when there are no pending local edits.
- Use `store.studioAppVersion` as the version fallback in `SettingsView` and bump version defaults to `0.5.2`.

## [0.5.1] - 2026-12-26

### Changed
- **Calm macOS HIG / Gemini.app Surface System (`DesignComponents.swift`)**: Removed dark-mode aurora radial glow wash in favor of pure `#131314` / `#FFFFFF` surfaces, added `InlineStatusDot`, tightened `SectionCard` (14pt radius, 16pt padding, hairline stroke, no drop shadows) and `GeminiPageHeader` (22pt semibold).
- **4 + 1 Sidebar & Unified Activity View (`ContentView.swift`)**: Consolidated navigation into Overview, Connect, Activity (segmented Requests / Queue / Logs), and Modules, with Settings & Access pinned at the bottom.
- **Screen-by-Screen Cleanups**: Streamlined Overview status strip, 2-column quota/load row, and model telemetry; put Endpoints, Clients, and collapsible LAN Sharing first in Connect; collapsed undetected MCP clients in Modules; added segmented Settings tabs with embedded Auth & Access.

## [0.5.0] - 2026-12-26

### Added & Redesigned
- **Comprehensive Studio UI/UX Overhaul (`ContentView`, `OverviewView`, `ConnectView`, `ModulesView`, `RequestsView`, `SettingsView`)**:
  - **Floating Auto-Dismiss Toasts & Clean Header**: Success notifications auto-dismiss after 3.5s in a non-blocking `.topTrailing` floating overlay; replaced overlapping top-right buttons with a single Gateway Status menu pill; clearly separated `Studio v0.5.0` from `Gateway v...` in the sidebar footer and Settings (zero version truncation).
  - **Percentage-First Account Quota**: Matches Gemini Web by showcasing remaining percentage (`97% left`) and progress bars prominently in both Overview KPIs and the 5h/Weekly strip.
  - **Redesigned Connect Apps Hub**: Eliminated crammed multi-app rows; dedicated one-click cards for **Codex CLI & Desktop**, **Claude Code**, **OpenCode**, **Zed**, and **Cline**, plus a clean **Generic OpenAI / Anthropic Clients** card and complete untruncated `curl` commands for `/v1/responses`, `/v1/chat/completions`, and `/v1/messages`.
  - **Codex Desktop Model Picker Sync**: Generates `~/.codex/gemini-web-models.json` + `~/.codex/gemini-web.config.toml` and adds a reversible **"Set Default & Sync Models" / "Restore OpenAI Default"** switch so Codex Desktop loads all Gemini 4 models after restart.
  - **Unified Auto-Approver & Rule Editor**: Merged Mac Gemini.app Native AX Approver and Web Conversation Task Auto-Approver into one cohesive module card with full interactive **Allow / Deny Blacklist (`extra_deny`) / Ignore Labels (`ignore_labels`)** rule controls.
  - **Selective Per-Client MCP Registration**: Individual toggles per detected MCP client (Claude Code, Claude Desktop, Codex TOML, Antigravity, OpenCode, Zed, Cline, Cursor, Windsurf) plus custom JSON config path registration.
  - **Reorganized macOS Settings**: Grouped General (Theme, Language, Launch at Login), Software & Component Updates (consolidated CLI upgrades), Control Plane & Remote Connection (with one-click Copy URL and RFC1918 LAN/mDNS support, removing redundant connectivity test buttons), and Diagnostics.
  - **Visible Request Errors**: Surfaces `requestsError`, offline state, and HTTP 401 mismatches clearly in Requests instead of silently rendering an empty tray.

### Fixed
- **LAN Multi-Device Sharing Gateway-Stop Bug & Custom API Key (`LANSharingService`, `GatewayClient`)**: Wait & retry `launchctl bootstrap` after `bootout` so toggling LAN sharing never leaves the gateway stopped; let users customize or disable LAN API keys instead of forcing an auto-generated key; added one-click multi-device sync bundle export.
- **Auto-Install `com.gemini-web-mcp.cookie-refresh` LaunchAgent (#5)**: Automatically writes and bootstraps the on-demand `--once` LaunchAgent when the API module is installed/started or Full Disk Access is granted.
- **Canonical Antigravity MCP Path & Symlink Preservation (#4)**: Prefer `~/.gemini/config/mcp_config.json` and resolve symlinks before backup/atomic write so symlinks remain intact.

## [0.4.6] - 2026-12-26

### Added
- **Zed One-Click Configuration (`ClientConnectService`, `ConnectView`)**: Added first-class JSONC-safe one-click configuration (`~/.config/zed/settings.json` `language_models.openai_compatible["Gemini Web Studio"]`) with automatic `.bak` backup and clean removal alongside Codex, Claude Code, and OpenCode.
- **Real-Time TTFT Latency Visibility (`GatewayModels`, `OverviewView+Telemetry`, `RequestsView`, `MenuBarView`)**: Surfaces time-to-first-token (`TTFT`) chips across Overview per-model telemetry, Request History rows/details, and the native Menu Bar Popover while staying 100% compatible with older gateways.
- **Overview Quick-Connect Shortcut & Privacy Tilde Paths (`OverviewView`, `ConnectView`)**: Added a direct **Connect Apps** button to the Overview hero capsule and abbreviated displayed config paths to `~/` so screen shares and screenshots never expose local usernames.
- **One-Click Sanitized Diagnostics Export (`AppStore+Connect`, `LogsView`)**: Added **Copy Diagnostics** in Service Logs to export OS/arch, Studio/gateway/approver versions, tier, concurrency, and permission state with zero API keys, cookies, or custom hostnames.
- **GEO & Visual Showcase (`llms.txt`, `docs/assets/demo.webp`, `README*.md`)**: Added root `llms.txt`, an animated walkthrough demo (`docs/assets/demo.webp` + full 1440×900 MP4 attached to releases), refreshed Light/Dark/Connect/Menu Bar screenshots, and Universal (Apple Silicon + Intel) install instructions.

## [0.4.5] - 2026-12-25

### Added
- **Dedicated Connect Apps Hub (`ConnectView`, `ClientConnectService`, `ClientConnectModels`, `AppStore+Connect`)**:
  - Added a top-level **Connect** (`接入应用`) sidebar destination with copy-ready OpenAI/Responses (`/v1`), Anthropic root, API Key, and Gemini 4 default model controls plus a one-click `curl` `/v1/responses` test command.
  - Added live config detection, atomic one-click auto-configuration (with automatic `.bak` backup), preview, and clean removal for **Codex** (`~/.codex/config.toml` `[model_providers.gemini-web]` + `[profiles.gemini-web]`), **Claude Code** (`~/.claude/settings.json`), and **OpenCode** (`~/.config/opencode/opencode.json`).
  - Added guided setup rows for current AI IDEs (**Grok Build / Zed / Devin Desktop**) and generic OpenAI / Responses / Anthropic apps (Cherry Studio, Chatbox, Open WebUI, Continue), and updated MCP client auto-detection to **Claude Code, Claude Desktop, Antigravity, Grok Build, and Devin Desktop**.
  - Added **Subscription-Tier Model Filtering** (`account_tier` from `/health` for Free / Plus / Pro / Ultra accounts) and **LAN Multi-Device Sharing** (`LANSharingService`: toggle `0.0.0.0`, auto-generate 32-hex API key, display LAN endpoint with host-Mac cookie guidance).
  - Added **macOS Universal (`arm64` + `x86_64`)** release packaging (`scripts/bundle_app.sh --universal`, `scripts/release.sh`, `scripts/install.sh`) supporting both Apple Silicon and Intel Macs.
  - Localized all new strings across all 6 Studio languages (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`) and added unit tests in `ClientConnectServiceTests` and `LANSharingAndTierTests`.

### Changed
- Added explicit accessibility labels on icon-only controls in `MenuBarView`, `ContentView`, and `LogsView`, and guarded copy-feedback `Task.sleep` resets against cancellation in `LogsView` and `ModulesView`.
- Added workflow-level `concurrency` (`cancel-in-progress: true`) to `.github/workflows/release.yml` while keeping release publishing strictly tag/manual-dispatch gated.
- Verified zero per-render `DateFormatter`/`NumberFormatter` allocations in `Sources/GeminiWebStudio` and confirmed all relative Markdown links across `README*.md`, `AGENTS.md`, and `docs/`.

## [0.4.4] - 2026-12-20

### Added
- **6-Language Native Localization (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`)**:
  - Expanded Studio UI localization, `CFBundleLocalizations`, and README docs to 6 languages with automatic macOS system-language detection (`AppLanguageMode.system`) and live switcher.
- **One-Command SHA-256 Verified Installer & Agent Skill (`scripts/install.sh`, `.agents/skills/gemini-web-studio/SKILL.md`)**:
  - Added `scripts/install.sh` with automatic `SHA256SUMS.txt` verification against GitHub Releases and published the companion `gemini-web-studio` skill.
- **Community Governance & Templates**: Added `CONTRIBUTING.md`, `ROADMAP.md`, `SECURITY.md`, PR template, and GitHub Issue forms.

### Changed
- **Modular SwiftUI & CoreKit Refactoring**:
  - Split `StudioLocalizationCatalog.swift` (`2425L`) into per-locale catalog modules under `Sources/GeminiWebCoreKit/Localization/`.
  - Split `ModuleManager.swift`, `UpdateService.swift`, `AppStore.swift`, `DesignSystem.swift`, `LogsView.swift`, `OverviewView.swift`, and `PermissionGuidePanel.swift` into cohesive sub-files (every Swift source file now `<= 752` lines) with zero behavioral regressions (`86/86` Swift tests passing).
  - Bumped `scripts/bundle_app.sh`, `scripts/release.sh`, and version fallbacks to `0.4.4` (build `9`).

## [0.4.3] - 2026-12-19

### Added
- **Custom Gemini 4-Point Sparkle Menu Bar Template Icon (`MenuBarIconRenderer`, `MenuBarStatusHelper`, `GeminiWebStudioApp`)**:
  - Replaced generic SF Symbols with a cached `18×18pt` Retina-crisp CoreGraphics vector template icon (`isTemplate = true`) matching official `Gemini.app` sparkle geometry across 4 live states: `.onlineIdle` (solid sculpted sparkle), `.onlineBusy` (sparkle + mini-sparkle + tabular count badge), `.degraded` (negative-space halo dot), and `.offline` (hollow sparkle with clean diagonal slash).
  - Added 4 unit tests in `MenuBarStatusHelperTests` covering all state transitions, auth-expiry degradation, and `active·queued` badge formatting.
- **Control Plane v1.1 Telemetry & Live Lane Limits (`GatewayModels`, `LogsView`, `QueueSchedulerView`, `OverviewView`, `GatewayClient`)**:
  - Decoded optional `retry_count` / `retry_reason` on `GatewayRequestRecord` (surfacing self-healed `tool_amnesia` / `canned_refusal` retry tags and copy metadata in `RequestsView`) and `tool_amnesia_retries` / `canned_refusal_retries` on `UsageCounters`.
  - Bound `QueueSchedulerView` concurrency lane helper copy to live `model_concurrency_limits` from `GET/PATCH /v1/gateway/config` (with fallback for older gateways) and added `request_slow` / `queue_wait_high` EN/ZH degraded reason labels in `OverviewView`.
  - Expanded `GatewayClient` with `fetchModelEntries()` (`name`, `effort_levels`, `upstream_model_id`), a `25s` timeout on `/v1/quota` (keeping `10s` on fast local endpoints), and structured `retry_cooldown_seconds` + `hint` extraction in error messages.

### Changed
- **GM3v13 Menu Bar Popover & Main Window Visual Polish (`MenuBarView`, `DesignSystem`, `ContentView`, `docs/assets/`)**:
  - Redesigned the `344pt` Menu Bar popover with a squircle Gemini emblem header (`version · tier · models`), hairline-separated 3-column KPI strip (`Active`, `Requests`, `Avg Latency`), 1-click Copy endpoint capsule, conditional offline/auth/degraded recovery strip, live service rows with status dots & PIDs, and balanced Cookies / Open Studio actions.
  - Bottom-aligned subtitles across all 4 `KPICard` Bento tiles in `OverviewView`, added hover feedback to `GeminiPillButtonStyle` and `GeminiIconCircleButtonStyle`, and refreshed `docs/assets/studio-light.png` and `docs/assets/studio-dark.png` with live `Gemini 4 Helium` captures.
  - Bumped `scripts/bundle_app.sh` and version fallbacks to `0.4.3` (build `8`).

### Fixed
- **Menu Bar Forced Dark Mode Contrast & `LogTailer` Retry Precedence (`MenuBarView`, `ContentView`, `LogTailer`)**:
  - Propagated `.environment(\.colorScheme, effectiveScheme)` explicitly on `MenuBarView` and `ContentView` so `StatusBadge` and pill buttons always match forced Dark appearance inside macOS `MenuBarExtra(.window)` on Light macOS.
  - Fixed `LogTailer` plain-line precedence so `Retrying confirmed` / `Retrying Gemini Web request` stay `.warning` even when `reason=` contains `failed:` or `失败`, and added `.warning` classification for `gateway_slow_request`, `gateway_request_cancelled` (`499`), and `processSession continuation rejected`.

## [0.4.2] - 2026-12-19

### Added
- **Bilingual Documentation (`README.zh-CN.md`, `README.md`, `docs/CONTROL_PLANE_SPEC.md`)**: Added full Simplified Chinese `README.zh-CN.md` with EN/ZH switcher, synced `README.md` to `v0.4.2` + Gemini 4 (`Auto`, `Helium` / `氦`, `Neon`, `Carbon`), and updated Control Plane API examples to `gemini-4-*` models.
- **Error & Refusal Observability (`LogsView`, `LogTailer`, `OverviewView`, `ContentView`)**:
  - Added 1-click error-count filter pill, `errorCode` + `cachedTokensEst` detail fields, error metadata in Copy, and direct **Service Logs** jump on failed rows in `RequestsView`.
  - Added 1-click warn/error count filter pill and 1-click raw-line Copy action on warning/error rows in `ServiceLogsView`, plus `LogTailer` `.warning` classification for `tool_amnesia` / `tool-amnesia`, `canned_refusal` / `Retrying refusal`, and approver `tree_truncated`.
  - Added slim 48pt inline recovery banners on `OverviewView` when the gateway is offline (1-click **Start Gateway** / **View Logs**) or when session auth expires (1-click **Refresh Cookies** / **Auth & Access**), plus EN/ZH localization for degraded health reasons.
  - Added 1-click **Open Settings** recovery CTA inside `ContentView` error toasts when HTTP 401 or invalid gateway URL occurs.

### Changed
- **Live 4-Model Filter & Bilingual Polish (`LogsView`, `AppStore`, `ModulesView`, `SettingsView`, `UpdateService`)**:
  - Cleaned `RequestsView` model dropdown to the 4 live models (`auto`, `helium`, `neon`, `carbon`) while retaining backward-compatible legacy `hydrogen` matching under `helium`.
  - Localized remaining English-only `AppStore` banners/errors and `ModulesView` `ModuleManager` detail strings across EN/ZH.
  - Added inline `draftBaseURL` validation in `SettingsView` and synced valid unsaved connection edits before **Test Gateway**.
  - Updated `UpdateService` User-Agent and fallback versions (`SettingsView`, `UpdateService`, `scripts/bundle_app.sh`) to `0.4.2` (build `7`).

### Fixed
- **Menu Bar Semver Drift & Stale 401 Navigation Hint (`MenuBarView`, `AppStore`)**:
  - Aligned `MenuBarView` update banner to `hasEffectiveUpdate` (matching `ContentView` and `SettingsView`) so local builds newer than the latest release never prompt to downgrade.
  - Fixed HTTP 401 guidance in `AppStore` to point to **Settings & Updates** (`设置与更新`) instead of the legacy `Permissions & Auth` destination.

## [0.4.1] - 2026-12-19

### Changed
- **Gemini 4 Helium Adaptation (`OverviewView`, `LogsView`, `QueueSchedulerView`, tests, `bundle_app.sh`)**:
  - Updated `modelColor` to match both `"helium"` and legacy `"hydrogen"` to `palette.blue`.
  - Updated the `RequestsView` (`LogsView`) model filter dropdown from `hydrogen` to `helium` while keeping backward-compatible matching for older `"hydrogen"` telemetry records.
  - Updated `QueueSchedulerView` concurrency helper copy (`helium & auto share open slots` / `helium 与 auto 共享开放槽位`).
  - Updated domain test suites (`GatewayClientTests`, `AppStoreTests`, etc.) fixtures to `gemini-4-helium` / `helium`, and bumped `scripts/bundle_app.sh` to `0.4.1` (build `6`).

## [0.4.0] - 2026-12-19

### Changed
- **True Native macOS `Gemini.app` Design System & Clean Grouped Sidebar IA (`DesignSystem`, `ContentView`, `OverviewView`, `SettingsView`, `LogsView`, `PermissionsView`)**:
  - Aligned Light & Dark surface tokens to `/Applications/Gemini.app` `Assets.car` GM3v13 values (`#FFFFFF` / `#131314` canvas, `#F5F5F7` / `#1E1F20` sidebar, `#E5E5EA` / `white@0.11` active pill, frosted `.ultraThinMaterial` Liquid Glass hero capsule).
  - De-tangled mixed sidebar pages into clean, single-purpose destinations: Primary (`概览`, `实时队列`, `请求记录`), Services (`服务模块`, `运行日志`, `授权与凭据`), and a bottom-pinned `设置与更新` button mirroring `Gemini.app`'s bottom-left account/settings control (removing stacked language/theme toggle bars from the sidebar footer and duplicate quick-action buttons from `OverviewView`).
  - Split `LogsView.swift` into focused `RequestsView` and `ServiceLogsView`, moved Appearance/Language, Gateway Connection, Updates/Code Signing, and Launch at Login into dedicated `SettingsView`, and focused `PermissionsView` strictly on Auth & Access.

### Fixed
- **Two-Step Live macOS 27.3 Full Disk Access Permission Guide (`PermissionGuidePlacement`, `PermissionGuidePanel`)**:
  - Detected live System Settings window titles via `AXUIElement` (zero Screen Recording required) with `CGWindowName` fallback (`PermissionGuideStage`: `.navigateToSubpane` vs `.readyToDrop`).
  - When macOS 27.3 stops `Privacy_AllFiles` on the parent `隐私与安全` / `Privacy & Security` pane, the docked bar guides **Step 1 of 2** (click into `完全磁盘访问权限` first, dimming the drag tile) and automatically flips to **Step 2 of 2** (ready to drag up into the list) the instant the sub-list opens.
  - Added 5 unit tests in `PermissionGuidePlacementTests` covering Chinese/English macOS 27.3 window-title stage classification.

## [0.3.0] - 2026-12-19

### Changed
- **Monochrome Liquid Glass Redesign (aligned with native macOS `Gemini.app`)**: Replaced the cold baby-blue Light Mode sidebar, garish cobalt buttons, and heavy drop-shadow nested boxes with neutral `#F5F5F7` sidebar, neutral `#E5E5EA` active capsule, pure `#FFFFFF` Light canvas (retaining the midnight-indigo radial aurora exclusively in Dark Mode), near-black `#1C1C1E` primary ink pills, compact sidebar footer controls, and tight ~94pt `KPICard` tiles.
- **Flat Hairline Architecture across all 5 views**: Eliminated nested box-inside-box clutter in `OverviewView`, `QueueSchedulerView`, `ModulesView`, `LogsView`, and `PermissionsView`, replacing micro-boxes with crisp `0.5pt` hairline-separated rows, aligned equal-height scheduler controls, compact inline module metadata, and a slim single-row permission setup strip.
- **Complete Bilingual Parity**: Localized previously untranslated `launchd` and MCP client registration status strings in `ModulesView` and updated `QueueSchedulerView` refresh subtitle to reflect adaptive foreground/background cadence.

### Fixed
- **Prevented downgrade prompt on newer local builds (`PermissionsView`)**: Semver comparison (`UpdateService.compareSemver`) now shows a primary hot-update CTA only when `latest > current`, a quiet tonal reinstall when `latest == current`, and a clean `"Up to Date"` / `"已是最新"` badge with no reinstall/downgrade button when running a newer build.

## [0.2.6] - 2026-12-19

### Changed

- **Adaptive Idle Polling (`AppStore`, `GeminiWebStudioApp`, `ContentView`)**: Added foreground/background awareness (`isForegroundActive`, `setForegroundActive`) and log-view gating (`isViewingLogs`, `setViewingLogs`) to cut background CPU usage by 85%+. Fast polling switches from `2.5s` telemetry to `12s` health-only checks (`refreshHealthOnly`) when backgrounded; slow polling shifts from `15s` to `60s` quota-only checks and skips `LogTailer` and module/permission scans when idle.
- **Gateway Log Classification (`LogTailer`)**: Added early classification for `gateway_request_error` (`.error`, category `"gateway"`) and `Retrying canned refusal` (`.warning`, category `"canned_refusal"`).

## [0.2.5] - 2026-12-19

### Added

- **Launch at Login (`LaunchAtLoginService`, `PermissionsView`)**: Native macOS `SMAppService.mainApp` toggle (`开机自动启动 Studio` / `Launch Studio at Login`) with safe non-`.app` bundle guards.
- **Live Gateway Self-Test (`GatewayClient.fetchModels`, `AppStore.testGatewayConnection`, `OverviewView`)**: Added a 1-click **Test Gateway / 测试连通性** pill button in the Overview hero bar that pings `/health` + `/v1/models`, guards against mid-flight `connectionGeneration` changes, and reports live RTT latency and ready model count.
- **README Visual Showcase**: Added live macOS Retina screenshots and direct GitHub Releases installation instructions to `README.md`.

### Fixed

- **Overview Visual & i18n Polish (`OverviewView`, `PermissionsView`)**: Prevented Chinese Sticky Cache KPI subtitle truncation, localized quota bucket headers (`5 小时窗口` / `每周额度` / `AI 积分`), localized cookie refresh receipt labels, and added a `2.5s` grace fallback to `PermissionGuidePanel` when System Settings opens slowly or on another Space.

## [0.2.4] - 2026-12-18

### Added

- **Codex / DSH-Grade Docked Bottom-of-System-Settings Permission Drag Bar (`PermissionGuidePlacement`, `PermissionGuidePanel`)**: Replaced the side-floating wizard with a sleek frosted popover bar (`NSVisualEffectView`, 18pt rounded mask) that tracks `com.apple.systempreferences` via `CGWindowListCopyWindowInfo`, docks directly across the bottom margin of System Settings with a bold blue upward arrow pointing into the target list, exports `Gemini Web Studio.app` via a full-row `NSDraggingSource`, **auto-hides the instant dragging begins (`orderOut`) so it never blocks the drop list**, reappears if cancelled, and auto-switches `com.gemini-auto-approver.watch` to Native Studio Host upon approval.
- **Complete Bilingual Localization (`AppLanguageMode`, `ResolvedStudioLanguage`)**: Added instant `Auto / 中文 / EN` language switching in the sidebar footer with 100% localized UI across all 5 main views, `MenuBarView`, `PermissionGuidePanel`, and the macOS application menu — zero restart required and zero mixed-language leaks.

### Changed

- **Authentic `/Applications/Gemini.app` Visual Redesign (`DesignSystem`, `ContentView`, all views)**: Reverse-engineered exact GM3v13 Light & Dark color tokens directly from `/Applications/Gemini.app/Contents/Resources/Assets.car` and its live macOS window atmosphere — featuring a deep midnight-indigo radial aurora behind translucent smoky slate-blue glass cards with crisp `0.5pt` luminous rims, matte obsidian `#191A1D` sidebar with full-capsule selection, and top-right floating translucent glass action pills.

## [0.2.3] - 2026-12-18

### Added

- **Studio-Hosted Native Auto-Approver (`ApproverHostService`, `--run-approver`, `ModuleManager`)**: Added headless `--run-approver` mode so `com.gemini-auto-approver.watch` launches via the signed `Gemini Web Studio.app` binary as Responsible Process, letting `gemini-auto-approve` inherit Studio's macOS Accessibility grant natively (`backend=native`) with zero `cua-driver` dependency — surviving every future hot update.
- **2-Step Codex/DSH-Style Permission Onboarding Wizard (`PermissionGuidePanel`, `OverviewView`, `PermissionsView`)**: Added a unified top-of-Overview setup banner and a floating 2-step wizard (`1. Accessibility` → `2. Full Disk Access`) with a large dashed drop-source well, 1-2-3 numbered steps (including stale-entry `-` re-drag guidance), clean side-by-side System Settings opening (without blocking Apple alerts), `500ms` auto-detection, and automatic migration of the background approver to Native Studio Host upon approval.

## [0.2.2] - 2026-12-18

### Added

- **One-Click Guided Drag-to-Approve Permission Helper (`PermissionGuideWindowController`, `DraggableAppTile`, `PermissionsService`)**: Clicking **Grant Accessibility** or **Grant Full Disk Access** now automatically registers the app via `AXIsProcessTrustedWithOptions`, opens the exact macOS System Settings pane, and floats an always-on-top `NSPanel` alongside it featuring a real AppKit `NSDraggingSource` (`NSURL`) draggable `Gemini Web Studio.app` icon, animated drop hint, live `0.8s` auto-detection, and auto-dismiss on approval (matching Codex / ChatGPT / DSH).

## [0.2.1] - 2026-12-18

### Added

- **One-Click CLI Install & Upgrade (`ModuleManager`, `ModulesView`, `MenuBarView`)**: Install or upgrade `gemini-web-gateway`, `gemini-web-mcp`, and `gemini-auto-approver` directly inside Studio via `uv tool install --upgrade` (works out of the box on fresh Macs).
- **Live Hot-Update Progress & Native App Menu (`UpdateService`, `AppStore`, `GeminiWebStudioApp`, `PermissionsView`)**: Added real-time stage progress bars (`Downloading… → Verifying SHA-256… → Extracting… → Re-signing… → Installing…`), `⌘U` `Check for Updates…` in the macOS application menu, `MenuBarView` theme sync + update banner, and 1-click **Copy Signing Setup Command** / **Run Setup in Terminal** actions.
- **Multi-Bucket Quota Strip & Expandable Request Details (`OverviewView`, `LogsView`)**: Added multi-window quota strip (`5h Window` + `Weekly` + `AI Credits`), replaced native dropdown pickers inside the floating Logs search bar with borderless Gemini `Menu` pills, and added Pause/Resume live tail, search clear, and click-to-expand Request Detail inspection with 1-click copy.

### Fixed

- **GitHub Releases Asset Headers & Actions Runner (`UpdateService`, `.github/workflows/release.yml`)**: Scoped `Accept: application/vnd.github+json` strictly to `api.github.com` (using `*/*` for binary `.zip` downloads) and upgraded the release workflow runner to `macos-15`.
- **Visual Polish Across All 5 Views**: Fixed `Account Quota` card subtitle truncation, single-line badge wrapping in `Scheduler` and `Logs`, and duplicate chevron indicators on menu pills.

## [0.2.0] - 2026-12-18

### Added

- **Authoritative Google Gemini Design System (`DESIGN.md`)**: Codified Material 3 Expressive + Google Gemini macOS design tokens (YAML front-matter + design rules) covering Light (`#FAF9F9` warm off-white canvas, `#FFFFFF` borderless rail & cards, `#C2E2FD` radial sky-blue aurora glow, `#9DD2FF` primary pills with `#000000` ink) and Dark (`#131314` obsidian canvas, `#1B1C1E` rail, `#1E1F20` tonal cards, `#A8C7FA` primary pills) appearances.
- **GitHub Releases Binary Hot-Update Pipeline (`UpdateService`, `scripts/release.sh`, `.github/workflows/release.yml`)**:
  - In-app updater now checks `github.com/Luckycat133/gemini-web-app/releases/latest`, compares semantic versions, previews release notes & asset size, downloads the prebuilt `.zip` binary, verifies its SHA-256 digest via `CryptoKit`, automatically re-signs with any locally installed signing certificate (`Gemini Web Studio Local Signing` / Developer ID) so macOS TCC permissions persist across updates, atomically swaps the `.app` bundle, and relaunches in ~2 seconds (no Xcode/Swift build required for end users).
  - Added `scripts/release.sh` (packages `.zip`, `.dmg`, and `SHA256SUMS.txt` with optional `--publish`) and `.github/workflows/release.yml` for automated macOS release builds on `v*` tags.
  - Added 1-click **Auto / Light / Dark** appearance switcher in the left navigation rail.

### Changed

- **Full Google Gemini UI & Porcelain White App Icon Redesign**: Removed all hairline borders across cards, pills, badges, and rail; upgraded to `28px` borderless tonal cards with soft elevation shadows, `32px` floating Gemini hero & search pills over a radial aurora glow, light-weight (`300`) editorial display/page headers, symmetric 4-column Overview Bento KPI row with progress bars, calm tonal dot status rows, and a porcelain-white macOS squircle `.icns` icon with a sculpted 4-color Google Gemini sparkle matching first-party `Gemini.app`.

## [0.1.0] - 2026-12-15

### Added

- **One-Click In-App Updates & Persistent Code-Signing (`UpdateService`, `AppStore`, `ContentView`, `PermissionsView`, `bundle_app.sh`, `setup_local_signing_cert.sh`)**:
  - Added `UpdateService` and `App Updates & Code Signing` card in `Permissions & Auth` (plus a sidebar `Update Available` pill when behind `origin/main`) to check `origin/main` (with automatic GitHub API fallback and zero-TCC `~/.local/share/gemini-web-studio/src` mirror when `~/Documents` is protected), rebuild via `scripts/bundle_app.sh --install`, and cleanly relaunch `~/Applications/Gemini Web Studio.app`.
  - Added `scripts/setup_local_signing_cert.sh` and automatic certificate discovery (`Gemini Web Studio Local Signing` → `Developer ID Application` → `Apple Development` → ad-hoc `-`) in `scripts/bundle_app.sh` so macOS TCC Accessibility & Automation grants survive updates via a stable Designated Requirement (matching how Codex/ChatGPT preserves permissions across updates).
  - Embedded `StudioSourceRepoPath`, `StudioBuildCommit`, and `StudioRemoteURL` in `Info.plist`, plus 4 unit tests in `UpdateServiceTests`.
- **Workspace & Core Kit (`GeminiWebCoreKit`)**: Pure Foundation library with HTTP Control Plane client (`127.0.0.1:18090`), gateway models, LaunchAgent/module lifecycle management (`api` / `mcp` / `approve`), `config.json` editor, cookie-refresh runner, macOS permissions diagnostics, log tailer, and `@MainActor` `AppStore`.
- **macOS SwiftUI App (`GeminiWebStudio`)**: Native macOS 14+ desktop dashboard and `MenuBarExtra` hub with live Queue & Scheduler controls, dedicated **Web Conversation Auto-Approver** status/toggle card, usage/quota monitoring, high-readability logs, Permissions hub, and headless `--once` cookie-refresh compatibility.
- **App Bundle Packager (`scripts/bundle_app.sh`)**: Automated SwiftPM release/debug builder, `Info.plist` generator (`com.gemini-web-mcp.studio`), vector-rendered `.icns` app icon generator, codesign + verification pipeline, and `--install` support for `~/Applications/Gemini Web Studio.app`.
- **Open Control Plane Spec (`docs/CONTROL_PLANE_SPEC.md`)**: Complete HTTP/JSON v1 API reference for `gemini-web-gateway` (`>= 0.1.13`) covering `/health`, `/v1/models`, `/v1/quota`, `/v1/gateway/queue`, `/v1/gateway/config` (including runtime `web_task_approvals_enabled` & `task_prefer_conversation_allow` toggles), `/v1/gateway/stats` (including `web_task_approvals` telemetry), and `/v1/gateway/requests` for community Windows, Web, and TUI clients.
- **Repository Documentation**: Initial `README.md` and `CHANGELOG.md` under `AGPL-3.0-only`.

### Changed

- **Google Gemini-Inspired UI & App Icon Redesign (`DesignSystem`, `ContentView`, Views, `bundle_app.sh`)**: Adopted Google Gemini macOS obsidian dark/light palette (`#131314` canvas, `#1B1C1E` sidebar, `#1E1F20` 20px tonal cards), hidden-titlebar layout with custom pill navigation sidebar (`GeminiSparkleView` brand header + bottom gateway/tier status badge), Google Material 3 pill buttons (`.geminiPrimary` / `.geminiTonal` / `.geminiDestructive`), floating circular top-bar controls, hero Base URL copy strip, and a new obsidian ceramic macOS squircle `.icns` app icon featuring a smooth rounded-tip 4-color Gemini sparkle.
- **Gemini 4 Web Model Lineup (`LogsView`, `OverviewView`, `QueueSchedulerView`)**: Added `"auto"` (`gemini-4-auto`) to the request log model filter and badge color mapping (`.orange`) alongside `hydrogen`, `neon`, `carbon`, and `argon`, and updated the concurrency policy description to note that `hydrogen`/`auto` share open slots while `neon` (default 3) and `carbon` (default 2) run in per-model concurrency lanes.

### Fixed

- **Quota & Health Telemetry (`GatewayClient`, `GatewayModels`, `AppStore`, `OverviewView`)**: Added support for live `gemini-web-core 0.1.11` `/v1/quota` schema (`current_5h`, `weekly`, `ai_credits_remaining`, `tier.label`) with fallback to prior schemas, consolidated 2xx/503 quota JSON parsing via `parseQuotaSummary(from:fallbackError:forceNotOK:)` (forcing `ok = false` on HTTP 503 even when JSON reports `"ok": true`), prevented duplicate `AI Credits` subtitles in `OverviewView` when only `ai_credits_remaining` is returned, and decoded/surfaced degraded health (`degraded_reasons`, `oldest_running_ms`, `oldest_queued_ms`) as a warning state rather than green `"Online"`.
- **Module & LaunchAgent Lifecycle (`ModuleManager`)**: Shared `bootstrapWithRetry` (300ms backoff, up to 5 retries) across service install and gateway approval-flag reconciliation, preserved custom `ProgramArguments` and reconciled `GEMINI_TASK_MAC_APP_APPROVALS` even when the gateway plist references a custom binary path, added `LimitLoadToSessionType: Aqua` and `ProcessType: Interactive` to the `.approve` plist, added `SIGTERM` → `SIGKILL` escalation with bounded post-exit pipe draining in `defaultRunner`, distinguished zero detected MCP clients and JSON parse errors from "already registered", and tightened MCP key matching to exact `"gemini-web-mcp"` / `"gemini-web"` (plus command/args containing `gemini-web-mcp`) so unrelated `"gemini"` or `"gemini-web-search"` servers are never removed.
- **Cookie Refresh Runner (`CookieRefreshService`)**: Captured stdout and stderr via `readabilityHandler` with bounded post-exit pipe draining so inherited grandchild FDs cannot deadlock `runOnceSync()`, guarded exit vs. timeout atomically via `finished` under `RunState.lock`, parsed sanitized structured JSON errors (`error.message` / `error.auth_reason`) on non-zero exit while redacting `__Secure-1PSID`, `__Secure-3PSID`, `Cookie:`, `Set-Cookie:`, `SAPISID`, `SNlM0e`, `Authorization:`, and `Bearer` tokens, respected `GEMINI_COOKIE_PATH` and stdout `data.cache_path` with pre/post cache mtime verification, and added explicit timeout tracking with `SIGTERM` → `SIGKILL` escalation.
- **Store, Logs & UI Polish (`AppStore`, `LogTailer`, `DesignSystem`, SwiftUI Views)**: Replaced silent drop-guards in `refreshFastTelemetry()` and `refreshModulesAndPermissions()` with coalescing dirty-flag loops, cleared telemetry state on `gatewayBaseURL` change and re-hydrated `QueueSchedulerView` drafts, guarded `refreshQuota()` writes against offline transitions, kept HTTP 401 telemetry banners stable without 2s flicker, guarded overlapping module/config mutations with re-entrancy checks and version/generation tokens, and validated `gatewayBaseURL` before `UserDefaults` persistence; extracted leading `[YYYY-MM-DD HH:MM:SS] ` bracket timestamps in `LogTailer` so `gemini-auto-approver >= 0.1.5` warnings and startup banners classify accurately, validated Loguru log levels, and classified `[UNVERIFIED]` approver lines as warnings; cached `Date.VerbatimFormatStyle` in `Formatters.clockTime`; validated numeric queue timeouts, `<60s` TTL formatting, and empty process-session badges; replaced hardcoded `127.0.0.1:18090` labels with `store.gatewayBaseURL`; stripped `gemini-4-` prefixes in model colors and added `argon` to log filters; wrapped relative `"Updated ..."` labels in `TimelineView(.periodic(from: .now, by: 5))`.
