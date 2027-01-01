# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**在 Codex、Claude Code、OpenCode、Zed 與 Grok Build 中直接使用您的 Gemini Web 訂閱 —— 純本機 `127.0.0.1` 執行，零官方 API 計費。**

**Gemini Web Studio**（`gemini-web-app`）是一款原生 macOS 14+ Universal（Apple Silicon + Intel 通用）SwiftUI 桌面控制中心與選單列應用程式，介面風格嚴格對齊 Google 原生 macOS `Gemini.app`（GM3v13 淺色 / 深色設計語言）。在單一輕量視窗中統一管理本機 Anthropic + OpenAI / Responses 相容閘道（`gemini-web-gateway`）、MCP 服務（`gemini-web-mcp`）與原生 macOS 自動核准器 —— 支援一鍵接入主流 IDE、即時首字延遲（TTFT）與並行排程、工作階段黏性快取、區域網路多裝置共用、一鍵重新整理 Chrome Cookie、macOS 兩步驟權限引導，以及 SHA-256 驗證熱更新。

> [!NOTE]
> **非官方與純本機聲明：** 本生態僅在 `127.0.0.1` 本機透過您已登入的瀏覽器工作階段與消費者版 Gemini Web 介面互動，零遙測上傳。本專案為非官方社群工程，與 Google 無關，可能受 Google 服務條款（ToS）或上游變更影響；正式環境或合規工作負載請使用官方 Gemini / Vertex AI API。

### 26 秒快節奏演示（一鍵接入 · 即時 TTFT 串流輸出 · 並行排程與選單列）

<p align="center">
  <img alt="Gemini Web Studio 演示 — 一鍵接入 Codex/Claude Code/OpenCode/Zed、即時 TTFT 串流輸出與選單列" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
  <sub>想看 1440×900 30fps 原畫版？可直接從最新 Release 下載 <a href="https://github.com/Luckycat133/gemini-web-app/releases/latest/download/gemini-web-studio-demo.mp4"><code>gemini-web-studio-demo.mp4</code></a>。</sub>
</p>

| 淺色模式（Gemini.app 極簡留白） | 深色模式（GM3v13 黑曜石 + 極光） | 一鍵接入中心（Codex · Claude · OpenCode · Zed） | 原生選單列 |
| :---: | :---: | :---: | :---: |
| ![淺色模式](docshttps://github.com/Luckycat133/gemini-web-app/releases/latest/download/gemini-web-studio-demo.mp4"><code>gemini-web-studio-demo.mp4</code></a>。</sub>
</p>

| 淺色模式（Gemini.app 極簡留白） | 深色模式（GM3v13 黑曜石 + 極光） | 一鍵接入中心（Codex · Claude · OpenCode · Zed） | 原生選單列 |
| :---: | :---: | :---: | :---: |
| ![淺色模式](docs/assets/studio-light.png) | ![深色模式](docs/assets/studio-dark.png) | ![一鍵接入](docs/assets/studio-connect-dark.png) | <img alt="原生選單列彈出面板（深色）" src="docs/assets/studio-menubar-dark.png" width="210"> |

## 為什麼選擇 Gemini Web Studio？

| 核心能力 | Gemini Web Studio（`v0.5.5`） | 裸跑反代指令碼 | 官方按量 API |
| --- | :---: | :---: | :---: |
| **API 費用** | **$0（複用現有 Gemini Web 訂閱）** | $0 | 按 Token 計費 |
| **IDE 一鍵設定（`.bak` 自動備份）** | **Codex · Claude Code · OpenCode · Zed** | 手改 JSON / TOML | 手動填 Key |
| **相容協定** | **OpenAI `/v1/responses`、`/v1/chat/completions`、Anthropic `/v1/messages`、MCP** | 通常僅單協定 | 單一廠商 |
| **即時 TTFT、並行佇列與快取面板** | **原生 macOS SwiftUI + 選單列** | 僅終端機日誌 | 雲端後台 |
| **自癒（拒答重試 / 工具呼叫結構恢復）** | **內建結構化兜底 + 自動重試** | 格式漂移即報錯 | 原生 |
| **macOS 架構支援** | **Universal（Apple Silicon + Intel）** | 僅命令列 | 無 |

## 安裝或升級（macOS 14+ Universal：Apple Silicon & Intel）

透過 **Homebrew Cask** 一鍵安裝：

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

或前往 [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) 直接下載，或一行命令自動完成 SHA-256 驗證與安裝升級：

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

安裝完成後，即可在 **設定與更新** 頁面使用內建的 **一鍵 SHA-256 驗證熱更新**。

## 10 秒接入 Codex / Claude Code / OpenCode / Zed

在 Studio 中開啟 **接入應用** 分頁點擊 **一鍵設定**（首次修改自動備份 `.bak`，僅寫入隔離 Provider，絕不覆蓋您原有的 GPT 或官方 API 預設設定）。

也可以手動透過環境變數接入：

```bash
# Claude Code（Anthropic Messages 協定）
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# 任意 OpenAI / Responses 相容用戶端（Codex、OpenCode、Zed、Grok Build、Devin Desktop、Open WebUI）
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## 核心特色

| 模組 | 功能說明 | |
| --- | --- | --- |
| **概覽與選單列** | 即時閘道健康狀態、一鍵 **接入應用** 快捷入口、連通性自檢（RTT + 就緒模型數）、本地化配額視窗、工作階段黏性快取命中率、Token 估算與 **Gemini 4**（`Auto`、`Helium`、`Neon`、`Carbon`）按模型 **TTFT 與均值延遲** 統計。 |
| **一鍵接入與區網共用** | 自動偵測並一鍵設定 **Codex**、**Claude Code**、**OpenCode** 與 **Zed**（自動 `.bak` 備份）；按訂閱等級（`Free`/`Plus`/`Pro`/`Ultra`）自動過濾可用模型；支援一鍵開啟 **區網多裝置共用**（`0.0.0.0` + 32 位元隨機金鑰，支援選用金鑰模式）。 |
| **即時佇列與並行排程** | 即時監控活躍/排隊請求，透過 `PATCH /v1/gateway/config` 零重啟調整 `max_concurrency`（`1..16`）、`max_queue` 與 `queue_timeout_seconds`。 |
| **請求記錄與執行日誌（獨立分欄）** | 獨立的 **請求記錄** 遙測流（即時 **TTFT**、黏性命中、工具呼叫數、一鍵錯誤篩選與展開明細）與獨立的 **執行日誌** 追蹤（`閘道` / `核准器`），內建 **一鍵複製脫敏診斷報告**（零金鑰/Cookie 洩漏）。 |
| **模組化生命週期（`api` / `mcp` / `approve`）** | 一鍵安裝、升級（`uv tool`）、啟停服務、依各用戶端選擇性註冊 MCP（`Claude Code`、`Claude Desktop`、`Antigravity`、`Codex`、`Cursor`、`Zed`、`Cline`），支援 Studio 原生託管自動核准器（`--run-approver`）與整合 Mac + Web 核准規則。 |
| **macOS 兩步驟權限引導** | 在系統設定底部停靠磨砂 `NSVisualEffectView` 拖曳條，透過 `AXUIElement` 即時感知「隱私權與安全性」→「完全磁碟取用權」跳轉，啟用背景無感 Chrome Cookie 重新整理（`--once`）。 |
| **原生 Gemini.app 設計與 6 國語言** | GM3v13 淺色 / 深色色板，支援 **跟隨系統 / 简体中文 / 繁體中文 / English / 日本語 / 한국어 / Español** 切換列即時切換、開機自啟動（`SMAppService`）與 SHA-256 驗證熱更新。 |

## 生態架構

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |       共用認證、傳輸層與 Web 用戶端        |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|   本機 HTTP API +   |         |   IDE 與程式代理專用     |        |   macOS / Web 確認    |
|  Control Plane v1   |         |       MCP 服務          |        |      自動核准助手      |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | 開放控制平面 HTTP API (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         |  社群 Windows 用戶端 |          |  社群 Web / TUI   |
| Gemini Web Studio   |         |                   |          |      用戶端        |
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`**（`Sources/GeminiWebCoreKit/`）：純 Foundation 核心庫（零 SwiftUI 依賴），包含 HTTP 控制平面用戶端、LaunchAgent / 模組生命週期管理、`config.json` 編輯、Cookie 重新整理執行器、macOS 權限診斷、日誌追蹤器與 `@MainActor` `AppStore`。
- **`GeminiWebStudio`**（`Sources/GeminiWebStudio/`）：原生 macOS 14+ SwiftUI 桌面應用程式（`MenuBarExtra` + `WindowGroup` + 無頭 `--once` Cookie 重新整理模式）。
- **開放控制平面規範**（`docs/CONTROL_PLANE_SPEC.md`）：面向 `gemini-web-gateway`（`>= 0.1.9`）的完整 HTTP/JSON 契約文件，方便社群建置 Windows、Web 與 TUI 前端。

## 從原始碼建置與測試

### 環境需求

- macOS 14.0（Sonoma）或更高版本
- Swift 6.0+ 工具鏈（Xcode 16+ 或 Command Line Tools）
- 本機執行的 `gemini-web-gateway`（`>= 0.1.9`，監聽 `http://127.0.0.1:18090`；離線單元測試不依賴即時服務）

### 執行單元測試

`GeminiWebCoreKitTests` 中的全部測試均採用注入路徑與 Mock HTTP 傳輸，支援完全離線執行：

```bash
swift test
```

### 建置並安裝 `.app` 應用程式包

建置 Release 可執行檔、產生 macOS 應用程式圖示、組裝 `dist/Gemini Web Studio.app`、執行程式碼簽章並安裝至 `~/Applications/Gemini Web Studio.app`：

```bash
./scripts/bundle_app.sh --install
```

常用選用參數：

```bash
./scripts/bundle_app.sh --debug                     # 在 dist/ 下建置 Debug 版本
./scripts/bundle_app.sh --sign "Developer ID ..."   # 指定程式碼簽章憑證（或透過 CODESIGN_IDENTITY 設定）
```

### 無頭 Cookie 重新整理（`--once`）

Gemini Web Studio 支援無頭單次 Cookie 重新整理，可直接用於 LaunchAgent 或排程任務：

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## 建置社群用戶端（Windows / Web / TUI）

想建置跨平台前端或終端機儀表板？請參閱 [`docs/CONTROL_PLANE_SPEC.md`](docs/CONTROL_PLANE_SPEC.md) 了解完整的開放控制平面 HTTP API v1 契約、輪詢頻率建議、驗證標頭與 `GEMINI_API_CORS_ORIGINS` 設定。

## 隱私與安全

- **僅限本機通訊：** 僅與您的本機閘道（`127.0.0.1:18090`）及本機服務設定/日誌檔互動。
- **零遙測上傳：** 不含任何分析埋點、當機回報或第三方追蹤器。
- **零提示詞與 Cookie 日誌：** 控制平面 API 與 Gemini Web Studio 均不會在日誌或介面狀態中儲存或展示提示詞正文、回覆內容或原始 Cookie 值。

## 路線圖與參與貢獻

- **路線圖：** 查看 [`ROADMAP.md`](ROADMAP.md) 了解 `v0.5.5` 已交付能力與後續規劃（公證分發、Windows / Web / TUI 控制平面用戶端、多帳號設定支援等）。
- **參與貢獻：** 歡迎提交 Issue 與 PR —— 提交前請先閱讀 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
- **安全與隱私：** 切勿在 Issue 中貼上瀏覽器 Cookie 或 `__Secure-*PSID` 憑證；隱私與安全漏洞回報請見 [`SECURITY.md`](SECURITY.md)。
- **社群問答：** 前往 [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions) 交流設定問題、功能建議或生態用戶端方案。

## 常見問題（FAQ）

- **如何在 Claude Code、Codex、OpenCode 或 Zed 中使用 Gemini Web 訂閱？** 透過 Homebrew 安裝 Gemini Web Studio（`brew install --cask luckycat133/tap/gemini-web-studio`），開啟 **接入應用** 分頁並點擊 **一鍵設定** —— Studio 會寫入隔離 Provider（自動 `.bak` 備份），絕不覆蓋您原有的 GPT 或官方 API 預設設定。
- **Gemini Web Studio 是否同時支援 Intel Mac 與 Apple Silicon？** 是的。自 `v0.4.5` 起，Releases 與 Homebrew Cask 均提供 macOS Universal（`arm64` + `x86_64`）二進位檔，支援 macOS 14+。
- **支援哪些 Gemini 訂閱等級？** 系統會透過 `/health`（`account_tier`）自動偵測已驗證的 `Free`、`Plus`、`Pro` 與 `Ultra` 帳號，並自動過濾不可用的 Gemini 4 模型。
- **能否將一台 Mac 的閘道分享給區網內其他 Mac、Windows 電腦或手機？** 可以 —— 在 **接入應用** 分頁啟用 **區網多裝置共用** 即可綁定 `0.0.0.0`、自動產生 32 位元十六進位 Bearer API 金鑰（亦可依需求設定選用金鑰模式），且瀏覽器 Cookie 重新整理僅在主機 Mac 執行。
- **本專案與 Google 有關嗎？** 無關。此為非官方、純本機的社群專案，零遙測上傳；正式環境或合規工作負載請使用官方 Gemini / Vertex AI API。

## 授權條款

基於 GNU Affero General Public License v3.0 only（[`AGPL-3.0-only`](LICENSE)）開源。
