# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**Codex, Claude Code, OpenCode, Zed, Grok Build에서 Gemini Web 구독을 그대로 사용하세요 — `127.0.0.1` 로컬 실행, 공식 API 과금 없음.**

**Gemini Web Studio**(`gemini-web-app`)는 Google의 네이티브 macOS `Gemini.app` 디자인 언어를 따르는 macOS 14+ Universal(Apple Silicon + Intel) SwiftUI 제어 허브 및 메뉴 막대 앱입니다. 가벼운 창 하나에서 로컬 Anthropic + OpenAI / Responses 호환 게이트웨이(`gemini-web-gateway`), MCP 서버(`gemini-web-mcp`), 네이티브 macOS 자동 승인기를 통합 관리하며, 원클릭 IDE 설정, 실시간 TTFT 및 큐/동시성 텔레메트리, 고정 세션 캐시, LAN 멀티 디바이스 공유, 원클릭 Chrome 쿠키 새로고침, 2단계 macOS 권한 가이드, 6개 언어 전환 바, SHA-256 검증 핫 업데이트를 제공합니다.

> [!NOTE]
> **비공식·로컬 전용 안내:** 본 생태계는 `127.0.0.1` 로컬 환경에서 사용자 본인이 로그인한 브라우저 세션을 통해 일반 소비자용 Gemini Web과 상호작용하며 원격 측정을 전송하지 않습니다. Google과 무관한 비공식 커뮤니티 프로젝트이며 Google 이용약관(ToS) 또는 업스트림 변경의 영향을 받을 수 있습니다. 프로덕션이나 약관 준수가 필요한 환경에서는 공식 Gemini / Vertex AI API를 사용하세요.

### 26초 둘러보기 (원클릭 설정 · 실시간 TTFT 스트리밍 · 큐 및 메뉴 막대)

<p align="center">
  <img alt="Gemini Web Studio 데모 — 원클릭 Codex/Claude Code/OpenCode/Zed 설정, 실시간 TTFT 스트리밍, 큐 및 메뉴 막대" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
</p>

| 라이트 모드 (Gemini.app 모노크롬) | 다크 모드 (GM3v13 옵시디언 + 오로라) | 원클릭 연결 허브 (Codex · Claude · OpenCode · Zed) | 네이티브 메뉴 막대 |
| :---: | :---: | :---: | :---: |
</p>

| 라이트 모드 (Gemini.app 모노크롬) | 다크 모드 (GM3v13 옵시디언 + 오로라) | 원클릭 연결 허브 (Codex · Claude · OpenCode · Zed) | 네이티브 메뉴 막대 |
| :---: | :---: | :---: | :---: |
| ![라이트 모드](docs/assets/studio-light.png) | ![다크 모드](docs/assets/studio-dark.png) | ![원클릭 연결](docs/assets/studio-connect-dark.png) | <img alt="네이티브 메뉴 막대 팝오버(다크)" src="docs/assets/studio-menubar-dark.png" width="210"> |

## Gemini Web Studio를 선택하는 이유

| 기능 | Gemini Web Studio(`v0.5.3`) | raw 프록시 스크립트 | 종량제 공식 API |
| --- | :---: | :---: | :---: |
| **API 과금** | **$0 (기존 Gemini Web 플랜 사용)** | $0 | 토큰당 과금 |
| **원클릭 IDE 설정 (`.bak` 보호)** | **Codex · Claude Code · OpenCode · Zed** | 수동 JSON/TOML 편집 | 수동 API 키 |
| **지원 프로토콜** | **OpenAI `/v1/responses`, `/v1/chat/completions`, Anthropic `/v1/messages`, MCP** | 보통 단일 엔드포인트 | 공급자별 상이 |
| **실시간 TTFT, 큐 및 프롬프트 캐시 UI** | **네이티브 macOS SwiftUI + 메뉴 막대** | 터미널 로그만 제공 | 클라우드 콘솔 |
| **자동 복구 (거부 / 도구 구조 복구)** | **내장 구조화 복구 + 재시도** | 형식 이탈 시 실패 | 네이티브 |
| **macOS 아키텍처** | **Universal (Apple Silicon + Intel)** | CLI 전용 | 해당 없음 |

## 설치 또는 업그레이드 (macOS 14+ Universal: Apple Silicon & Intel)

**Homebrew Cask**로 설치:

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

또는 [**GitHub Releases(`.dmg` / `.zip` + `SHA256SUMS.txt`)**](https://github.com/Luckycat133/gemini-web-app/releases/latest)에서 직접 다운로드하거나 한 줄 명령으로 SHA-256 검증 설치/업그레이드하세요:

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

설치 후에는 **설정 및 업데이트**에서 내장 **원클릭 SHA-256 검증 핫 업데이트**를 이용할 수 있습니다.

## 10초 만에 Codex / Claude Code / OpenCode / Zed 연결

Studio에서 **앱 연결**을 열고 **원클릭 구성**을 클릭하세요(기존 GPT 또는 공식 API 기본값을 덮어쓰지 않고 `.bak` 백업과 함께 격리된 프로바이더를 생성합니다).

환경 변수로 수동 연결할 수도 있습니다:

```bash
# Claude Code (Anthropic Messages API)
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# OpenAI / Responses 호환 앱 (Codex, OpenCode, Zed, Grok Build, Devin Desktop, Open WebUI)
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## 주요 기능

| 영역 | 설명 |
| --- | --- |
| **개요 및 메뉴 막대** | 실시간 게이트웨이 상태, **앱 연결** 바로가기, 연결 자가 테스트(RTT + 준비된 모델 수), 현지화 할당량, 고정 세션 캐시 적중률, 토큰 추정 및 **Gemini 4**(`Auto`, `Helium`, `Neon`, `Carbon`) 모델별 **TTFT 및 지연 시간** 텔레메트리. |
| **원클릭 연결 및 LAN 공유** | **Codex**, **Claude Code**, **OpenCode**, **Zed** 자동 감지 및 설정(`.bak` 백업); 플랜별 모델 필터(`Free` / `Plus` / `Pro` / `Ultra`); **LAN 멀티 디바이스 공유**(`0.0.0.0` + 32자리 16진수 API 키, 선택적 키 인증). |
| **실시간 큐 및 동시성** | 재시작 없이 `PATCH /v1/gateway/config`로 `max_concurrency`(`1..16`), `max_queue`, `queue_timeout_seconds` 조정. |
| **요청 및 서비스 로그 분리** | 전용 **요청** 텔레메트리(실시간 **TTFT**, 적중 수, 도구 호출 수, 오류 필터 및 상세 보기)와 **서비스 로그**(`게이트웨이` / `승인기`)를 분리 표시하고 **진단 정보 복사**(시크릿 제외) 지원. |
| **모듈 수명 주기(`api` / `mcp` / `approve`)** | `uv tool` 설치/업그레이드, 시작/중지, 클라이언트 선택형 MCP 등록(`Claude Code`, `Claude Desktop`, `Antigravity`, `Grok Build`, `Devin Desktop`), Studio 네이티브 호스트 승인(`--run-approver`). |
| **2단계 macOS 권한 가이드** | 시스템 설정 위에 도킹되는 `NSVisualEffectView` 드래그 바를 표시하고 `AXUIElement`로 개인정보 보호 및 보안 → 전체 디스크 접근 권한 전환을 실시간 감지하여 무인 `--once` 쿠키 새로고침 지원. |
| **네이티브 디자인 및 6개 언어** | 차분한 네이티브 macOS 리디자인 및 GM3v13 라이트/다크 팔레트, 6개 언어 전환 바(`System` / `EN` / `简体中文` / `繁體中文` / `日本語` / `한국어` / `Español`), 통합 Mac + Web 자동 승인 규칙, 로그인 시 자동 시작(`SMAppService`), SHA-256 핫 업데이트. |

## 생태계 아키텍처

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |   공유 인증, 전송 계층 및 웹 클라이언트     |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|  로컬 HTTP API +    |         |   IDE 및 코딩 에이전트용  |        |  macOS/Web 승인       |
|  Control Plane v1   |         |   MCP 서버              |        |  자동화 헬퍼          |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | 오픈 컨트롤 플레인 HTTP API (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         | 커뮤니티 Windows  |          | 커뮤니티 Web /    |
| Gemini Web Studio   |         |  데스크톱 앱      |          |   TUI 클라이언트  |
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`**(`Sources/GeminiWebCoreKit/`): 순수 Foundation 라이브러리(SwiftUI 임포트 없음). HTTP 컨트롤 플레인 클라이언트, LaunchAgent/모듈 수명 주기 관리, `config.json` 편집기, 쿠키 새로고침 러너, 권한 진단, 로그 테일러 및 `@MainActor` `AppStore` 포함.
- **`GeminiWebStudio`**(`Sources/GeminiWebStudio/`): 네이티브 macOS 14+ SwiftUI 앱(`MenuBarExtra` + `WindowGroup` + 헤드리스 `--once` 모드).
- **오픈 컨트롤 플레인 사양**(`docs/CONTROL_PLANE_SPEC.md`): `gemini-web-gateway`(`>= 0.1.9`)용 HTTP/JSON 계약.

## 빠른 시작

### 요구 사항

- macOS 14.0(Sonoma) 이상
- Swift 6.0+ 툴체인(Xcode 16+ 또는 Command Line Tools)
- 실행 중인 `gemini-web-gateway`(`>= 0.1.9`, `http://127.0.0.1:18090`, 오프라인 테스트에서는 선택 사항)

### 단위 테스트 실행

```bash
swift test
```

### `.app` 번들 빌드 및 설치

```bash
./scripts/bundle_app.sh --install
```

선택적 플래그:

```bash
./scripts/bundle_app.sh --debug                     # dist/에 Debug 빌드
./scripts/bundle_app.sh --sign "Developer ID ..."   # 사용자 지정 서명 ID (또는 CODESIGN_IDENTITY)
```

### 헤드리스 쿠키 새로고침(`--once`)

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## 커뮤니티 클라이언트 구축 (Windows / Web / TUI)

[`docs/CONTROL_PLANE_SPEC.md`](docs/CONTROL_PLANE_SPEC.md)를 참고하세요.

## 개인정보 보호 및 보안

- **로컬 전용:** 로컬 게이트웨이(`127.0.0.1:18090`) 및 로컬 서비스 파일과만 통신합니다.
- **원격 측정 없음:** 분석, 충돌 보고서 또는 서드파티 추적기가 없습니다.
- **프롬프트 및 쿠키 미기록:** 컨트롤 플레인 API와 Gemini Web Studio 모두 로그나 UI 상태에 프롬프트 본문, 응답 텍스트 또는 원본 쿠키 값을 저장하거나 표시하지 않습니다.

## 로드맵 및 기여

- **로드맵:** [`ROADMAP.md`](ROADMAP.md)를 참고하세요.
- **기여하기:** [`CONTRIBUTING.md`](CONTRIBUTING.md)를 읽어주세요.
- **보안:** 이슈에 쿠키나 `__Secure-*PSID` 토큰을 붙여넣지 마세요. [`SECURITY.md`](SECURITY.md)를 참고하세요.
- **커뮤니티 Q&A:** [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions).

## 자주 묻는 질문 (FAQ)

- **Claude Code, Codex, OpenCode, Zed를 연결하려면?** Homebrew(`brew install --cask luckycat133/tap/gemini-web-studio`)로 설치한 뒤 **앱 연결**에서 **원클릭 구성**을 클릭하세요.
- **Intel Mac도 지원하나요?** 네, `v0.4.5`부터 Universal(`arm64` + `x86_64`) 바이너리를 제공합니다.
- **지원 구독 등급은?** `/health`에서 `Free`, `Plus`, `Pro`, `Ultra`를 자동 감지합니다.
- **LAN 공유가 가능한가요?** **앱 연결**의 **LAN 멀티 디바이스 공유**에서 `0.0.0.0` 바인딩과 32자리 16진수 API 키를 활성화할 수 있습니다.
- **Google 공식 앱인가요?** 아니요, 원격 측정이 없는 비공식 로컬 전용 커뮤니티 프로젝트입니다.

## 라이선스

GNU Affero General Public License v3.0 only([`AGPL-3.0-only`](LICENSE)).
