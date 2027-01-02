# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**在 Codex、Claude Code、OpenCode、Zed 与 Grok Build 中直接使用你的 Gemini Web 订阅 —— 纯本地 `127.0.0.1` 运行，零官方 API 计费。**

**Gemini Web Studio**（`gemini-web-app`）是一款原生 macOS 14+ Universal（Apple Silicon + Intel 通用）SwiftUI 桌面控制中心与菜单栏应用，界面严格对齐 Google 原生 macOS `Gemini.app`（GM3v13 浅色 / 深色设计语言）。在一个轻量窗口中统一管理本地 Anthropic + OpenAI / Responses 兼容网关（`gemini-web-gateway`）、MCP 服务（`gemini-web-mcp`）与原生 macOS 自动批准器 —— 支持一键接入主流 IDE、实时首字延迟（TTFT）与并发调度、会话粘性缓存、局域网多设备共享、一键刷新 Chrome Cookie、macOS 两步权限引导与 SHA-256 校验热更新。

> [!NOTE]
> **非官方与纯本地声明：** 本生态仅在 `127.0.0.1` 本机通过你已登录的浏览器会话与消费者版 Gemini Web 界面交互，零遥测上传。本项目为非官方社区工程，与 Google 无关，可能受 Google 服务条款（ToS）或上游变更影响；生产或合规场景请使用官方 Gemini / Vertex AI API。

### 26 秒快节奏演示（一键接入 · 实时 TTFT 流式输出 · 并发调度与菜单栏）

<p align="center">
  <img alt="Gemini Web Studio 演示 — 一键接入 Codex/Claude Code/OpenCode/Zed、实时 TTFT 流式输出与菜单栏" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
  <sub>想看 1440×900 30fps 原画版？可直接从最新 Release 下载 <a href="https://github.com/Luckycat133/gemini-web-app/releases/latest/download/gemini-web-studio-demo.mp4"><code>gemini-web-studio-demo.mp4</code></a>。</sub>
</p>

| 浅色模式（Gemini.app 极简留白） | 深色模式（GM3v13 黑曜石 + 极光） | 一键接入中心（Codex · Claude · OpenCode · Zed） | 原生菜单栏 |
| :---: | :---: | :---: | :---: |
| ![浅色模式](docs/assets/studio-light.png) | ![深色模式](docs/assets/studio-dark.png) | ![一键接入](docs/assets/studio-connect-dark.png) | <img alt="原生菜单栏弹出面板（深色）" src="docs/assets/studio-menubar-dark.png" width="210"> |

## 为什么选择 Gemini Web Studio？

| 核心能力 | Gemini Web Studio（`v0.5.5`） | 裸跑反代脚本 | 官方按量 API |
| --- | :---: | :---: | :---: |
| **API 费用** | **$0（复用现有 Gemini Web 订阅）** | $0 | 按 Token 计费 |
| **IDE 一键配置（`.bak` 自动备份）** | **Codex · Claude Code · OpenCode · Zed** | 手改 JSON / TOML | 手动填 Key |
| **兼容协议** | **OpenAI `/v1/responses`、`/v1/chat/completions`、Anthropic `/v1/messages`、MCP** | 通常仅单协议 | 单一厂商 |
| **实时 TTFT、并发队列与缓存面板** | **原生 macOS SwiftUI + 菜单栏** | 仅终端日志 | 云端后台 |
| **自愈（拒答重试 / 工具调用结构恢复）** | **内置结构化兜底 + 自动重试** | 格式漂移即报错 | 原生 |
| **macOS 架构支持** | **Universal（Apple Silicon + Intel）** | 仅命令行 | 无 |

## 安装或升级（macOS 14+ Universal：Apple Silicon & Intel）

通过 **Homebrew Cask** 一键安装：

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

或前往 [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) 直接下载，或一行命令自动完成 SHA-256 校验与安装升级：

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

安装完成后，此后即可在 **设置与更新** 页面使用内置的 **一键 SHA-256 校验热更新**。

## 10 秒接入 Codex / Claude Code / OpenCode / Zed

在 Studio 中打开 **接入应用** 标签页点击 **一键配置**（首次修改自动备份 `.bak`，仅写入隔离 Provider，绝不覆盖你原有的 GPT 或官方 API 默认配置）。

也可以手动通过环境变量接入：

```bash
# Claude Code（Anthropic Messages 协议）
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# 任意 OpenAI / Responses 兼容客户端（Codex、OpenCode、Zed、Grok Build、Devin Desktop、Open WebUI）
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## 核心特性

| 模块 | 功能说明 |
| --- | --- |
| **概览与菜单栏** | 实时网关健康状态、一键 **接入应用** 快捷入口、连通性自检（RTT + 就绪模型数）、本地化配额窗口、会话粘性缓存命中率、Token 估算与 **Gemini 4**（`Auto`、`Helium`、`Neon`、`Carbon`）按模型 **TTFT 与均值延迟** 统计。 |
| **一键接入与局域网共享** | 自动检测并一键配置 **Codex**、**Claude Code**、**OpenCode** 与 **Zed**（自动 `.bak` 备份）；按订阅等级（`Free`/`Plus`/`Pro`/`Ultra`）自动过滤可用模型；支持一键开启 **局域网多设备共享**（`0.0.0.0` + 32 位随机密钥）。 |
| **实时队列与并发调度** | 实时监控活跃/排队请求，通过 `PATCH /v1/gateway/config` 零重启调节 `max_concurrency`（`1..16`）、`max_queue` 与 `queue_timeout_seconds`。 |
| **请求记录与运行日志（独立分栏）** | 独立的 **请求记录** 遥测流（实时 **TTFT**、粘性命中、工具调用数、一键错误筛选与展开详情）与独立的 **运行日志** 追踪（`网关` / `批准器`），内置 **一键复制脱敏诊断报告**（零密钥/Cookie 泄露）。 |
| **模块化生命周期（`api` / `mcp` / `approve`）** | 一键安装、升级（`uv tool`）、启停服务、注册 MCP 客户端（`Claude Code`、`Claude Desktop`、`Antigravity`、`Grok Build`、`Devin Desktop`），支持 Studio 原生托管自动批准器（`--run-approver`）。 |
| **macOS 两步权限引导** | 在系统设置底部停靠磨砂 `NSVisualEffectView` 拖拽条，通过 `AXUIElement` 实时感知「隐私与安全」→「完全磁盘访问权限」跳转，启用后台无感 Chrome Cookie 刷新（`--once`）。 |
| **原生 Gemini.app 设计与 6 国语言** | GM3v13 浅色 / 深色色板，支持 **跟随系统 / 简体中文 / 繁體中文 / English / 日本語 / 한국어 / Español** 实时切换、开机自启动（`SMAppService`）与 SHA-256 校验热更新。 |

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

- **`GeminiWebCoreKit`**（`Sources/GeminiWebCoreKit/`，39 个 Swift 文件 + 打包内置的 `Resources/Localization/catalog.json`）：纯 Foundation 核心库（零 SwiftUI 依赖），包含 HTTP 控制平面客户端、并行 `ModuleManager` LaunchAgent 生命周期管理、`config.json`/TOML/JSONC 编辑、Cookie 刷新执行器、macOS 权限诊断、高速 `LogTailer`、`SecureFileIO`（`O_NOFOLLOW`/`0o600`）、`@MainActor` `AppStore`，以及通过 `Bundle.module` 按需加载的 6 语言 JSON 本地化词表。
- **`GeminiWebStudio`**（`Sources/GeminiWebStudio/`，25 个 Swift 文件）：原生 macOS 14+ SwiftUI 桌面应用（`MenuBarExtra` + `WindowGroup` + 无头 `--once` / `--run-approver` 模式），基于统一 Studio 主题组件（`StudioSurface`、`StudioMetricTile`、`StudioInputBox`、`StudioFilterPopover`）构建。
- **v2 精简高速架构与性能**：源码与脚本精简 **-50.9%**（`11,721` 行，全部 Swift 文件 `<= 350` 行），总代码量精简 **-53.7%**（含测试 `13,908` 行），Debug 与 Release 构建均保持 **0 编译器警告**；Release 热路径实现 **143×–390×** 加速（Cookie 清洗、洁净日志脱敏、ISO-8601 解析与插值本地化查询），并行 `ModuleManager` 状态检测提速 **5.1×**。
- **开放控制平面规范**（`docs/CONTROL_PLANE_SPEC.md`）：面向 `gemini-web-gateway`（`>= 0.1.9`）的完整 HTTP/JSON 契约文档，方便社区构建 Windows、Web 与 TUI 前端。
- **[flow-music-mcp](https://github.com/Luckycat133/flow-music-mcp)**：独立 Google Flow Music MCP 服务器与 CLI（Lyria 4 完整歌曲、Producer Chat、分轨、音频上传、项目/歌单、AI 音乐视频，支持 Studio 零感 Chrome Cookie 自动同步）。
- **[google-flow-mcp](https://github.com/Luckycat133/google-flow-mcp)**：独立 Google Flow MCP 服务器与 CLI（`flow.google.com` 额度、221 模型目录、项目/场景/合集管理、媒体检索下载、状态轮询与 Applets）。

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
