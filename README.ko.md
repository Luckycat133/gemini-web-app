# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**보유 중인 Gemini Web 구독을 Claude Code, Codex, OpenCode, Grok Build에서 바로 사용하세요 — `127.0.0.1` 로컬 실행, 공식 API 과금 없음.**

**Gemini Web Studio**(`gemini-web-app`)는 Google의 네이티브 macOS `Gemini.app`(GM3v13 라이트/다크) 디자인 언어를 따르는 macOS 14+ 네이티브 SwiftUI 제어 허브 및 메뉴 막대 앱입니다. 가벼운 창 하나에서 로컬 Anthropic + OpenAI 호환 게이트웨이(`gemini-web-gateway`), MCP 서버(`gemini-web-mcp`), 네이티브 macOS 자동 승인기(`gemini-auto-approver`)를 통합 관리하며, 실시간 동시성/큐 제어, 고정 세션 캐시, 원클릭 Chrome 쿠키 새로고침, 2단계 macOS 권한 가이드, 6개 언어 시스템 자동 감지, SHA-256 검증 핫 업데이트를 제공합니다.

> [!NOTE]
> **비공식·로컬 전용 안내:** 본 생태계는 `127.0.0.1` 로컬 환경에서 사용자 본인이 로그인한 브라우저 세션을 통해 일반 소비자용 Gemini Web과 상호작용하며 원격 측정을 전송하지 않습니다. Google과 무관한 비공식 커뮤니티 프로젝트이며 Google 이용약관(ToS) 또는 업스트림 변경의 영향을 받을 수 있습니다. 프로덕션이나 약관 준수가 필요한 환경에서는 공식 Gemini / Vertex AI API를 사용하세요.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/studio-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/studio-light.png">
  <img alt="Gemini Web Studio v0.4.4 라이트 및 다크 UI" src="docs/assets/studio-light.png">
</picture>

| 라이트 모드 (Gemini.app 모노크롬) | 다크 모드 (GM3v13 옵시디언 + 오로라) | 네이티브 메뉴 막대 팝오버 |
| :---: | :---: | :---: |
| ![라이트 모드](docs/assets/studio-light.png) | ![다크 모드](docs/assets/studio-dark.png) | <img alt="네이티브 메뉴 막대 팝오버(다크)" src="docs/assets/studio-menubar-dark.png" width="240"> |

## 한 줄 명령으로 설치 또는 업그레이드 (macOS Apple Silicon)

[**GitHub Releases(`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest)에서 직접 다운로드하거나 터미널 한 줄 명령으로 SHA-256 검증 후 `~/Applications`에 설치/업그레이드하세요:

```bash
bash -c 'set -euo pipefail; T=$(mktemp -d); trap "rm -rf \"$T\"" EXIT; J=$(curl -fsSL https://api.github.com/repos/Luckycat133/gemini-web-app/releases/latest); Z=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+-macos-arm64\.zip" | head -n1); S=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n1); N=$(basename "$Z"); curl -fSL "$Z" -o "$T/$N" && curl -fsSL "$S" -o "$T/SHA256SUMS.txt"; (cd "$T" && grep -F "$N" SHA256SUMS.txt | shasum -a 256 -c -); ditto -x -k "$T/$N" "$T/app"; mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Gemini Web Studio.app" && mv "$T/app/Gemini Web Studio.app" "$HOME/Applications/"; open "$HOME/Applications/Gemini Web Studio.app"'
```

설치 후에는 **설정 및 업데이트**에서 내장 **원클릭 SHA-256 검증 핫 업데이트**를 이용할 수 있습니다.

## 10초 만에 Claude Code / Codex / OpenCode 연결

Studio에서 로컬 `gemini-web-gateway`(`http://127.0.0.1:18090`)를 실행한 뒤:

```bash
# Claude Code를 로컬 Anthropic 호환 Gemini Web 게이트웨이로 연결
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

OpenAI 호환 클라이언트(Codex, OpenCode, Grok Build, Zed, Devin Desktop, Open WebUI)는 `http://127.0.0.1:18090/v1`에 연결하고, **모듈** 탭에서 `gemini-web-mcp`를 원클릭 등록해 IDE에서 Deep Research, Nano Banana 3 이미지 생성/편집, 웹 검색을 사용할 수 있습니다.

## 주요 기능

| 영역 | 설명 |
| --- | --- |
| **개요 및 메뉴 막대** | 실시간 게이트웨이 상태, 원클릭 연결 테스트, 할당량 구간, 고정 세션 캐시 적중률, 토큰 추정 및 **Gemini 4**(`Auto`, `Helium`, `Neon`, `Carbon`) 모델별 지연 시간 모니터링. |
| **실시간 큐 및 동시성** | 재시작 없이 `PATCH /v1/gateway/config`로 `max_concurrency`(`1..16`), `max_queue`, `queue_timeout_seconds`를 실시간 조정. |
| **요청 및 서비스 로그 분리** | 메타데이터 전용 **요청** 스트림과 **서비스 로그**(`게이트웨이` / `승인기`)를 분리 표시(프롬프트·쿠키 기록 없음). |
| **모듈 수명 주기(`api` / `mcp` / `approve`)** | `uv tool` 설치/업그레이드, 시작/중지, MCP 클라이언트 등록 및 Studio 네이티브 호스트 자동 승인(`--run-approver`). |
| **2단계 macOS 권한 가이드** | 시스템 설정 하단에 도킹 가이드를 표시하고 `AXUIElement`로 화면 전환을 실시간 감지하여 무인 `--once` 쿠키 새로고침 지원. |
| **네이티브 디자인 및 6개 언어** | GM3v13 라이트/다크 팔레트, 시스템 언어 자동 감지(`English`, `简体中文`, `繁體中文`, `日本語`, `한국어`, `Español`), 로그인 시 자동 시작, SHA-256 핫 업데이트. |

## 소스에서 빌드 및 테스트

요구 사항: macOS 14.0+, Swift 6.0+

```bash
swift test
./scripts/bundle_app.sh --install
```

## 개인정보 보호 및 보안

- **로컬 전용:** 로컬 게이트웨이(`127.0.0.1:18090`) 및 로컬 설정/로그 파일과만 통신합니다.
- **원격 측정 없음:** 분석 SDK, 크래시 리포터 또는 서드파티 추적기가 없습니다.
- **프롬프트 및 쿠키 미기록:** 프롬프트 본문, 응답 텍스트 또는 원본 쿠키 값을 로그나 UI에 저장·표시하지 않습니다.

## 로드맵 및 기여

- **로드맵:** 출시된 `v0.4.x` 기능과 향후 계획은 [`ROADMAP.md`](ROADMAP.md)를 참고하세요.
- **기여하기:** PR 및 버그 제보는 [`CONTRIBUTING.md`](CONTRIBUTING.md)를 먼저 읽어주세요.
- **보안:** 이슈에 브라우저 쿠키나 `__Secure-*PSID`를 절대 올리지 마세요. 취약점 비공개 제보는 [`SECURITY.md`](SECURITY.md)를 확인하세요.
- **커뮤니티 Q&A:** 질문과 생태계 클라이언트 제안은 [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions)에서 나눠보세요.

## 라이선스

GNU Affero General Public License v3.0 only([`AGPL-3.0-only`](LICENSE)).
