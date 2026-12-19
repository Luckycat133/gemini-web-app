# Contributing to Gemini Web Studio

Thank you for helping improve **Gemini Web Studio** (`gemini-web-app`)!

## Scope

This repository is strictly a native macOS 14+ SwiftUI control hub and menu bar app for the local reverse-engineered Gemini Web ecosystem (`gemini-web-gateway`, `gemini-web-mcp`, `gemini-auto-approver`, `gemini-web-core`).

- **No official Gemini / Vertex AI API integration:** Do not add official Google API key workflows or billed API model routes.
- **Local-only & privacy-first:** Never upload telemetry, and never log or persist raw browser cookies, `SNlM0e` tokens, or prompt/response bodies.

## Architecture Rules

- `Sources/GeminiWebCoreKit/`: Pure Foundation core library — keep it free of `SwiftUI` imports so `swift test` runs cleanly headless.
- `Sources/GeminiWebStudio/`: SwiftUI views, menu bar popover, and macOS presentation layer. All user-visible strings must support both English and Simplified Chinese via `lang.text(zh:en:)`.
- `Tests/GeminiWebCoreKitTests/`: Offline unit tests with injected paths and mocked HTTP/process runners. Never mutate live `~/Library/LaunchAgents`, `~/.config`, or localhost services from tests, and never leak `UserDefaults` plist files into `~/Library/Preferences/`.

## Local Development Setup

Requirements: macOS 14.0+ and Swift 6.0+ (Xcode 16+ or Command Line Tools).

```bash
# Build (must produce 0 compiler warnings)
swift build

# Run offline unit tests
swift test
```

### Local Code Signing & App Bundling

To preserve macOS TCC grants (Accessibility / Full Disk Access) across local rebuilds:

```bash
./scripts/setup_local_signing_cert.sh   # one-time local self-signed cert
./scripts/bundle_app.sh --install       # builds, signs, and installs to ~/Applications
```

## Pull Request Guidelines

1. Keep PRs focused on one logical change.
2. Add or update unit tests in `Tests/GeminiWebCoreKitTests/` for logic changes.
3. Verify `swift build` (`0` warnings) and `swift test` (all green) before opening your PR.
4. Include before/after screenshots (Light & Dark) for visual changes.
5. Check `git status` to ensure no build artifacts (`dist/`, `.build/`), personal paths, or secrets are included.
