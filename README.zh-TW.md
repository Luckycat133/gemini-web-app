# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**在 Claude Code、Codex、OpenCode 與 Grok Build 中直接使用您的 Gemini Web 訂閱 —— 純本機 `127.0.0.1` 執行，零官方 API 計費。**

**Gemini Web Studio**（`gemini-web-app`）是一款基於原生 macOS 14+ SwiftUI 打造的桌面控制中心與選單列應用程式，介面風格比照 Google 原生 macOS `Gemini.app`（GM3v13 淺色 / 深色設計語言）。在單一輕量視窗中統一管理本機 Anthropic + OpenAI 相容閘道（`gemini-web-gateway`）、MCP 服務（`gemini-web-mcp`）與原生 macOS 自動核准器（`gemini-auto-approver`）—— 支援即時並行/佇列排程、工作階段黏性快取、一鍵重新整理 Chrome Cookie、macOS 兩步驟權限引導、6 國語言自動跟隨系統，以及 SHA-256 驗證熱更新。

> [!NOTE]
> **非官方與純本機聲明：** 本生態僅在 `127.0.0.1` 本機透過您已登入的瀏覽器工作階段與消費者版 Gemini Web 介面互動，零遙測上傳。本專案為非官方社群工程，與 Google 無關，可能受 Google 服務條款（ToS）或上游變更影響；正式環境或合規工作負載請使用官方 Gemini / Vertex AI API。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/studio-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/studio-light.png">
  <img alt="Gemini Web Studio v0.4.4 淺色與深色介面" src="docs/assets/studio-light.png">
</picture>

| 淺色模式（Gemini.app 極簡留白） | 深色模式（GM3v13 黑曜石 + 極光） | 原生選單列彈出面板 |
| :---: | :---: | :---: |
| ![淺色模式](docs/assets/studio-light.png) | ![深色模式](docs/assets/studio-dark.png) | <img alt="原生選單列彈出面板（深色）" src="docs/assets/studio-menubar-dark.png" width="240"> |

## 一行指令安裝或升級（macOS Apple Silicon）

前往 [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) 直接下載，或在終端機中一行指令完成下載、SHA-256 驗證並安裝/升級至 `~/Applications`：

```bash
bash -c 'set -euo pipefail; T=$(mktemp -d); trap "rm -rf \"$T\"" EXIT; J=$(curl -fsSL https://api.github.com/repos/Luckycat133/gemini-web-app/releases/latest); Z=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+-macos-arm64\.zip" | head -n1); S=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n1); N=$(basename "$Z"); curl -fSL "$Z" -o "$T/$N" && curl -fsSL "$S" -o "$T/SHA256SUMS.txt"; (cd "$T" && grep -F "$N" SHA256SUMS.txt | shasum -a 256 -c -); ditto -x -k "$T/$N" "$T/app"; mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Gemini Web Studio.app" && mv "$T/app/Gemini Web Studio.app" "$HOME/Applications/"; open "$HOME/Applications/Gemini Web Studio.app"'
```

安裝完成後，即可在 **設定與更新** 頁面使用內建的 **一鍵 SHA-256 驗證熱更新**。

## 10 秒接入 Claude Code / Codex / OpenCode

在 Studio 中啟動本機 `gemini-web-gateway`（預設監聽 `http://127.0.0.1:18090`）後：

```bash
# 將 Claude Code 指向本機 Anthropic 相容的 Gemini Web 閘道
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

您也可以將任意 OpenAI 相容用戶端（Codex、OpenCode、Grok Build、Zed、Devin Desktop、Open WebUI）連線至 `http://127.0.0.1:18090/v1`，或在 **服務模組** 頁面一鍵註冊 `gemini-web-mcp`，直接在 IDE 中呼叫 Deep Research、Nano Banana 3 影像生成/編輯與網頁搜尋。

## 核心特色

| 模組 | 功能說明 |
| --- | --- |
| **概覽與選單列** | 即時閘道健康狀態、一鍵連通性自檢（RTT + 就緒模型數）、離線/憑證失效快速恢復、配額視窗、工作階段黏性快取命中率、Token 估算，以及 **Gemini 4** 模型（`Auto`、`Helium`、`Neon`、`Carbon`）按模型延遲統計。 |
| **即時佇列與並行排程** | 即時監控活躍/排隊請求，透過 `PATCH /v1/gateway/config` 零重啟調整 `max_concurrency`（`1..16`）、`max_queue` 與 `queue_timeout_seconds`。 |
| **請求記錄與執行日誌（獨立分欄）** | 獨立的 **請求記錄** 遙測流與 **執行日誌** 追蹤（`閘道` / `核准器`），全程零提示詞或 Cookie 日誌。 |
| **模組化生命週期（`api` / `mcp` / `approve`）** | 一鍵安裝、升級（`uv tool`）、啟停服務、註冊 MCP 用戶端，並以 Studio 原生託管模式執行自動核准器（`--run-approver`）。 |
| **macOS 兩步驟權限引導** | 在系統設定底部停靠磨砂引導條，透過 `AXUIElement` 即時感知頁面切換，啟用背景無感 Chrome Cookie 重新整理（`--once`）。 |
| **原生 Gemini.app 設計與 6 國語言** | GM3v13 淺色/深色色板、自動跟隨系統語言（`English`、`简体中文`、`繁體中文`、`日本語`、`한국어`、`Español`）、登入自動啟動與 SHA-256 驗證熱更新。 |

## 從原始碼建置與測試

需要 macOS 14.0+ 與 Swift 6.0+：

```bash
swift test
./scripts/bundle_app.sh --install
```

## 隱私與安全

- **僅限本機通訊：** 僅與本機閘道（`127.0.0.1:18090`）及本機服務設定/日誌檔互動。
- **零遙測上傳：** 不含任何分析埋點、當機回報或第三方追蹤器。
- **零提示詞與 Cookie 日誌：** 絕不在日誌或介面中記錄提示詞正文、回覆內容或原始 Cookie 值。

## 路線圖與參與貢獻

- **路線圖：** 查看 [`ROADMAP.md`](ROADMAP.md) 了解 `v0.4.x` 已交付能力與後續規劃。
- **參與貢獻：** 歡迎提交 Issue 與 PR —— 提交前請先閱讀 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
- **安全與隱私：** 切勿在 Issue 中貼上瀏覽器 Cookie 或 `__Secure-*PSID` 憑證；安全漏洞回報請見 [`SECURITY.md`](SECURITY.md)。
- **社群問答：** 前往 [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions) 交流設定問題與生態用戶端提案。

## 授權條款

採用 GNU Affero General Public License v3.0 only（[`AGPL-3.0-only`](LICENSE)）。
