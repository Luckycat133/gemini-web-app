# Security Policy

## Security & Privacy Model

Gemini Web Studio is designed to run **100% locally** on your Mac:

- **Loopback-only control plane:** Communicates only with your configured local gateway (default `http://127.0.0.1:18090`) and local service files, plus GitHub Releases when you check for app updates.
- **Zero telemetry:** No analytics SDKs, crash-reporting beacons, or third-party tracking endpoints.
- **Zero prompt or cookie logging:** Studio never displays, logs, or transmits prompt text, model responses, or raw browser cookies (`__Secure-1PSID`, `__Secure-3PSID`, `SAPISID`, `SNlM0e`).
- **SHA-256 verified updates:** Prebuilt app updates verify `SHA256SUMS.txt` before replacing `Gemini Web Studio.app`.
- **Optional macOS permissions:** Full Disk Access (for zero-prompt Chrome cookie refresh) and Accessibility (for native auto-approval and System Settings permission guide tracking) are strictly optional and used only locally on your machine.

## Never Post Secrets in Public Issues

When filing bug reports or Discussions, **never** paste:
- Chrome/browser cookie files or raw cookie values (`__Secure-1PSID`, `__Secure-3PSID`, `SAPISID`)
- `SNlM0e` session tokens or `GEMINI_GATEWAY_API_KEY` values
- Private prompts or local file paths containing sensitive identifiers

## Reporting a Vulnerability

Please **do not** disclose security vulnerabilities in public GitHub Issues or Discussions.

Instead, report vulnerabilities privately via [**GitHub Security Advisories**](https://github.com/Luckycat133/gemini-web-app/security/advisories/new) with:
- Affected version (`CFBundleShortVersionString` / commit SHA)
- Steps to reproduce or minimal proof of concept
- Potential impact and any suggested mitigation

We will acknowledge reports promptly and coordinate a fix before public disclosure.
