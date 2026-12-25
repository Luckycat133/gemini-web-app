# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**在 Claude Code、Codex、OpenCode 与 Grok Build 中直接使用你的 Gemini Web 订阅 —— 纯本地 `127.0.0.1` 运行，零官方 API 计费。**

**Gemini Web Studio**（`gemini-web-app`）是一款基于原生 macOS 14+ SwiftUI 打造的桌面控制中心与菜单栏应用，界面严格对齐 Google 原生 macOS `Gemini.app`（GM3v13 浅色 / 深色设计语言）。在一个轻量窗口中统一管理本地 Anthropic + OpenAI 兼容网关（`gemini-web-gateway`）、MCP 服务（`gemini-web-mcp`）与原生 macOS 自动批准器（`gemini-auto-approver`）—— 支持实时并发/队列调度、会话粘性缓存、一键刷新 Chrome Cookie、macOS 两步权限引导与 SHA-256 校验热更新。

> [!NOTE]
> **非官方与纯本地声明：** 本生态仅在 `127.0.0.1` 本机通过你已登录的浏览器会话与消费者版 Gemini Web 界面交互，零遥测上传。本项目为非官方社区工程，与 Google 无关，可能受 Google 服务条款（ToS）或上游变更影响；生产或合规场景请使用官方 Gemini / Vertex AI API。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/studio-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/studio-light.png">
  <img alt="Gemini Web Studio v0.4.4 浅色与深色界面" src="docs/assets/studio-light.png">
</picture>

| 浅色模式（Gemini.app 极简留白） | 深色模式（GM3v13 黑曜石 + 极光） | 原生菜单栏弹出面板 |
| :---: | :---: | :---: |
| ![浅色模式](docs/assets/studio-light.png) | ![深色模式](docs/assets/studio-dark.png) | <img alt="原生菜单栏弹出面板（深色）" src="docs/assets/studio-menubar-dark.png" width="240"> |

## 安装或升级（macOS Apple Silicon）

通过 **Homebrew Cask** 一键安装：

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

或前往 [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) 直接下载，或在终端中一行命令完成下载、SHA-256 校验并安装/升级至 `~/Applications`：

```bash
bash -c 'set -euo pipefail; T=$(mktemp -d); trap "rm -rf \"$T\"" EXIT; J=$(curl -fsSL https://api.github.com/repos/Luckycat133/gemini-web-app/releases/latest); Z=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+-macos-arm64\.zip" | head -n1); S=$(printf "%s" "$J" | grep -oE "https://github\.com/Luckycat133/gemini-web-app/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n1); N=$(basename "$Z"); curl -fSL "$Z" -o "$T/$N" && curl -fsSL "$S" -o "$T/SHA256SUMS.txt"; (cd "$T" && grep -F "$N" SHA256SUMS.txt | shasum -a 256 -c -); ditto -x -k "$T/$N" "$T/app"; mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Gemini Web Studio.app" && mv "$T/app/Gemini Web Studio.app" "$HOME/Applications/"; open "$HOME/Applications/Gemini Web Studio.app"'
```

安装完成后，此后即可在 **设置与更新** 页面使用内置的 **一键 SHA-256 校验热更新**。

## 10 秒接入 Claude Code / Codex / OpenCode

在 Studio 中启动本地 `gemini-web-gateway`（默认监听 `http://127.0.0.1:18090`）后：

```bash
# 将 Claude Code 指向本地 Anthropic 兼容的 Gemini Web 网关
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

你也可以将任意 OpenAI 兼容客户端（Codex、OpenCode、Grok Build、Zed、Devin Desktop、Open WebUI）连接至 `http://127.0.0.1:18090/v1`，或在 **服务模块** 页面一键注册 `gemini-web-mcp`，直接在 IDE 中调用 Deep Research、Nano Banana 3 图像生成/编辑与网页搜索。

## 核心特性

| 模块 | 功能说明 |
| --- | --- |
| **概览与菜单栏** | 实时网关健康状态、一键连通性自检（RTT + 就绪模型数）、离线/鉴权过期快速恢复、本地化配额窗口、会话粘性缓存命中率、Token 估算，以及 **Gemini 4** 在线模型（`Auto`、`Helium` / `氦`、`Neon`、`Carbon`）按模型延迟统计。 |
| **实时队列与并发调度** | 实时监控活跃/排队请求，通过 `PATCH /v1/gateway/config` 零重启调节 `max_concurrency`（`1..16`）、`max_queue` 与 `queue_timeout_seconds`（`helium` 与 `auto` 共享开放槽位；`neon` 与 `carbon` 运行在独立按模型通道）。 |
| **请求记录与运行日志（独立分栏）** | 独立的 **请求记录** 遥测流（粘性命中、工具调用数、`helium` 筛选并向后兼容旧 `hydrogen` 记录、一键错误筛选、展开详情与快速跳转日志）与独立的 **运行日志** 实时追踪（`网关` / `批准器`，自动高亮网关错误、canned/tool-amnesia 拒绝重试与批准器告警），全程零提示词或 Cookie 日志。 |
| **模块化生命周期（`api` / `mcp` / `approve`）** | 一键安装、升级（`uv tool`）、启停服务、注册 MCP 客户端（`Claude Code`、`Claude Desktop`、`Antigravity`、`Grok Build`、`Devin Desktop`），并可将后台自动批准器切换为 Studio 原生托管模式（`--run-approver`）。 |
| **macOS 两步权限引导** | 在系统设置底部停靠磨砂 `NSVisualEffectView` 拖拽条，通过 `AXUIElement` 实时感知「隐私与安全」→「完全磁盘访问权限」两步页面跳转，拖拽开始即自动隐藏避免遮挡列表，启用后台无感 Chrome Cookie 刷新（`--once`）。 |
| **原生 Gemini.app 设计与热更新** | GM3v13 浅色 / 深色色板（`#FFFFFF` / `#131314`、`#F5F5F7` / `#1E1F20`、深色极光背景、Liquid Glass 胶囊栏），支持 **自动 / 中文 / EN** 实时切换、开机自启动（`SMAppService`）与 SHA-256 校验 GitHub Releases 热更新。 |

## 生态架构

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |       共享认证、传输层与 Web 客户端        |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|   本地 HTTP API +   |         |   IDE 与编程代理专用     |        |   macOS / Web 确认    |
|  Control Plane v1   |         |       MCP 服务          |        |      自动批准助手      |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | 开放控制平面 HTTP API (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         |  社区 Windows 客户端 |          |  社区 Web / TUI   |
| Gemini Web Studio   |         |                   |          |      客户端        |
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`**（`Sources/GeminiWebCoreKit/`）：纯 Foundation 核心库（零 SwiftUI 依赖），包含 HTTP 控制平面客户端、LaunchAgent / 模块生命周期管理、`config.json` 编辑、Cookie 刷新执行器、macOS 权限诊断、日志追踪器与 `@MainActor` `AppStore`。
- **`GeminiWebStudio`**（`Sources/GeminiWebStudio/`）：原生 macOS 14+ SwiftUI 桌面应用（`MenuBarExtra` + `WindowGroup` + 无头 `--once` Cookie 刷新模式）。
- **开放控制平面规范**（`docs/CONTROL_PLANE_SPEC.md`）：面向 `gemini-web-gateway`（`>= 0.1.9`）的完整 HTTP/JSON 契约文档，方便社区构建 Windows、Web 与 TUI 前端。

## 从源码构建与测试

### 环境要求

- macOS 14.0（Sonoma）或更高版本
- Swift 6.0+ 工具链（Xcode 16+ 或 Command Line Tools）
- 本地运行的 `gemini-web-gateway`（`>= 0.1.9`，监听 `http://127.0.0.1:18090`；离线单元测试不依赖实时服务）

### 运行单元测试

`GeminiWebCoreKitTests` 中的全部测试均采用注入路径与 Mock HTTP 传输，支持完全离线运行：

```bash
swift test
```

### 构建并安装 `.app` 应用包

构建 Release 可执行文件、生成 macOS 应用图标、组装 `dist/Gemini Web Studio.app`、执行代码签名并安装至 `~/Applications/Gemini Web Studio.app`：

```bash
./scripts/bundle_app.sh --install
```

常用可选参数：

```bash
./scripts/bundle_app.sh --debug                     # 在 dist/ 下构建 Debug 版本
./scripts/bundle_app.sh --sign "Developer ID ..."   # 指定代码签名证书（或通过 CODESIGN_IDENTITY 设置）
```

### 无头 Cookie 刷新（`--once`）

Gemini Web Studio 支持无头单次 Cookie 刷新，可直接用于 LaunchAgent 或定时任务：

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## 隐私与安全

- **仅限本地通信：** 仅与你的本地网关（`127.0.0.1:18090`）及本机服务配置/日志文件交互。
- **零遥测上传：** 不包含任何分析埋点、崩溃上报或第三方追踪器。
- **零提示词与 Cookie 日志：** 控制平面 API 与 Gemini Web Studio 均不会在日志或界面状态中存储或展示提示词正文、回复内容或原始 Cookie 值。

## 路线图与参与贡献

- **路线图：** 查看 [`ROADMAP.md`](ROADMAP.md) 了解 `v0.4.x` 已交付能力与后续规划（Homebrew Cask、公证分发、Windows / Web / TUI 控制平面客户端、多账号配置支持等）。
- **参与贡献：** 欢迎提交 Issue 与 PR —— 提交前请先阅读 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
- **安全与隐私：** 切勿在 Issue 中粘贴浏览器 Cookie 或 `__Secure-*PSID` 凭据；隐私与安全漏洞报告请参见 [`SECURITY.md`](SECURITY.md)。
- **社区问答：** 前往 [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions) 交流配置问题、功能建议或生态客户端方案。

## 开源协议

基于 GNU Affero General Public License v3.0 only（[`AGPL-3.0-only`](LICENSE)）开源。
