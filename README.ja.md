# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**お持ちの Gemini Web サブスクリプションを Codex・Claude Code・OpenCode・Zed・Grok Build からそのまま利用 —— `127.0.0.1` ローカル動作・公式 API 課金なし。**

**Gemini Web Studio**（`gemini-web-app`）は、Google のネイティブ macOS `Gemini.app` デザイン言語に準拠した macOS 14+ Universal（Apple Silicon + Intel）向け SwiftUI 管理ハブ＆メニューバーアプリです。ローカルの Anthropic + OpenAI / Responses 互換ゲートウェイ（`gemini-web-gateway`）、MCP サーバー（`gemini-web-mcp`）、ネイティブ macOS 自動承認を 1 つの軽量ウィンドウで一元管理し、ワンクリック IDE 設定、リアルタイム TTFT／キュー／同時実行テレメトリ、スティッキーキャッシュ、LAN 共有、ワンクリック Chrome Cookie 更新、2 段階権限ガイド、6 言語切替バー、SHA-256 検証付きホット更新を提供します。

> [!NOTE]
> **非公式・ローカル限定に関するお知らせ：** 本エコシステムは、ご自身のログイン済みブラウザセッションを通じて `127.0.0.1` 上でコンシューマー版 Gemini Web と連携します（テレメトリ送信なし）。Google とは無関係の非公式コミュニティプロジェクトであり、Google の利用規約（ToS）や上流の変更の影響を受ける可能性があります。本番環境や規約準拠が求められる用途には公式 Gemini / Vertex AI API をご利用ください。

### 26 秒ウォークスルー（ワンクリック設定 · ライブ TTFT ストリーミング · キュー＆メニューバー）

<p align="center">
  <img alt="Gemini Web Studio デモ — ワンクリック Codex/Claude Code/OpenCode/Zed 設定、ライブ TTFT ストリーミング、キュー＆メニューバー" src="docs/assets/demo.webp" width="840">
</p>

<p align="center">
</p>

| ライトモード（Gemini.app モノクローム） | ダークモード（GM3v13 オブシディアン + オーロラ） | ワンクリック接続ハブ（Codex · Claude · OpenCode · Zed） | ネイティブメニューバー |
| :---: | :---: | :---: | :---: |
</p>

| ライトモード（Gemini.app モノクローム） | ダークモード（GM3v13 オブシディアン + オーロラ） | ワンクリック接続ハブ（Codex · Claude · OpenCode · Zed） | ネイティブメニューバー |
| :---: | :---: | :---: | :---: |
| ![ライトモード](docs/assets/studio-light.png) | ![ダークモード](docs/assets/studio-dark.png) | ![ワンクリック接続](docs/assets/studio-connect-dark.png) | <img alt="ネイティブメニューバー（ダーク）" src="docs/assets/studio-menubar-dark.png" width="210"> |

## Gemini Web Studio が選ばれる理由

| 機能 | Gemini Web Studio（`v0.5.4`） | 生プロキシスクリプト | 従量課金公式 API |
| --- | :---: | :---: | :---: |
| **API 課金** | **$0（既存の Gemini Web プランを利用）** | $0 | トークン従量課金 |
| **ワンクリック IDE 設定（`.bak` 保護）** | **Codex · Claude Code · OpenCode · Zed** | 手動 JSON/TOML 編集 | 手動 API キー |
| **対応プロトコル** | **OpenAI `/v1/responses`、`/v1/chat/completions`、Anthropic `/v1/messages`、MCP** | 通常は単一エンドポイント | プロバイダ固有 |
| **リアルタイム TTFT・キュー・キャッシュ UI** | **ネイティブ macOS SwiftUI + メニューバー** | 端末ログのみ | クラウドコンソール |
| **自動修復（拒否／ツール構造復旧）** | **構造化復旧 + リトライ内蔵** | フォーマット崩れで失敗 | ネイティブ |
| **macOS アーキテクチャ** | **Universal（Apple Silicon + Intel）** | CLI のみ | 対象外 |

## インストールまたはアップグレード（macOS 14+ Universal：Apple Silicon & Intel）

**Homebrew Cask** でインストール：

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

または [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) から直接ダウンロードするか、1 コマンドで SHA-256 検証付きインストール／アップグレードを実行：

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

インストール後は、**設定とアップデート** から **ワンクリック SHA-256 検証ホット更新** を利用できます。

## Codex / Claude Code / OpenCode / Zed を 10 秒で接続

Studio の **アプリ接続** を開き、**ワンクリック設定** をクリックします（`.bak` に自動バックアップし、既存の GPT や公式 API 設定を上書きしない独立プロバイダを作成します）。

環境変数で手動接続することもできます：

```bash
# Claude Code（Anthropic Messages API）
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude

# OpenAI / Responses 互換アプリ（Codex、OpenCode、Zed、Grok Build、Devin Desktop、Open WebUI）
# Base URL: http://127.0.0.1:18090/v1  |  API Key: local
```

## 主な機能

| 領域 | 概要 |
| --- | --- |
| **概要＆メニューバー** | ゲートウェイ稼働監視、**アプリ接続** ショートカット、接続セルフテスト（RTT + 準備完了モデル数）、ローカライズ済みクォータ、スティッキーキャッシュヒット率、トークン推計、**Gemini 4**（`Auto`、`Helium`、`Neon`、`Carbon`）モデル別 **TTFT とレイテンシ** テレメトリ。 |
| **ワンクリック接続＆LAN 共有** | **Codex**・**Claude Code**・**OpenCode**・**Zed** を自動検出して設定（`.bak` バックアップ）；プラン別モデルフィルタ（`Free` / `Plus` / `Pro` / `Ultra`）；**LAN マルチデバイス共有**（`0.0.0.0` + 32 桁 16 進 API キー、任意キー検証）。 |
| **リアルタイムキュー＆同時実行** | 再起動不要の `PATCH /v1/gateway/config` により `max_concurrency`（`1..16`）、`max_queue`、`queue_timeout_seconds` を調整。 |
| **リクエスト＆サービスログ分離表示** | 専用の **リクエスト** テレメトリ（ライブ **TTFT**、ヒット数、ツール呼び出し数、エラーフィルタ・詳細展開）と **サービスログ**（`ゲートウェイ` / `承認`）を分離表示し、**診断情報コピー**（秘匿情報除外）に対応。 |
| **モジュール管理（`api` / `mcp` / `approve`）** | `uv tool` によるインストール／更新、起動・停止、クライアント選択式 MCP 登録（`Claude Code`、`Claude Desktop`、`Antigravity`、`Grok Build`、`Devin Desktop`）、Studio ネイティブホスト承認（`--run-approver`）。 |
| **2 段階 macOS 権限ガイド** | システム設定上にフロートする `NSVisualEffectView` ドラッグバーを表示し、`AXUIElement` でプライバシーとセキュリティ → フルディスクアクセスを自動検出。プロンプトなしの `--once` Cookie 更新に対応。 |
| **ネイティブデザイン＆6 言語対応** | 落ち着いたネイティブ macOS 再設計と GM3v13 ライト／ダーク配色、6 言語切替バー（`System` / `EN` / `简体中文` / `繁體中文` / `日本語` / `한국어` / `Español`）、統合 Mac + Web 自動承認ルール、ログイン時自動起動（`SMAppService`）、SHA-256 ホット更新。 |

## エコシステムアーキテクチャ

```text
                        +------------------------------------------+
                        |            gemini-web-core               |
                        |   共有認証・トランスポート・Web クライアント |
                        +--------------------+---------------------+
                                             |
           +---------------------------------+---------------------------------+
           |                                 |                                 |
           v                                 v                                 v
+---------------------+         +-------------------------+        +-----------------------+
|  gemini-web-gateway |         |     gemini-web-mcp      |        | gemini-auto-approver  |
|  ローカル HTTP API +  |         |   IDE / エージェント用   |        |  macOS/Web 承認       |
|  Control Plane v1   |         |   MCP サーバー          |        |  自動化ヘルパー       |
|  (127.0.0.1:18090)  |         +-------------------------+        +-----------------------+
+----------+----------+
           |
           | オープンコントロールプレーン HTTP API (docs/CONTROL_PLANE_SPEC.md)
           +------------------------------+------------------------------+
           |                              |                              |
           v                              v                              v
+---------------------+         +-------------------+          +-------------------+
|   gemini-web-app    |         | コミュニティ Windows |          | コミュニティ Web /  |
| Gemini Web Studio   |         |  デスクトップアプリ  |          |   TUI クライアント  |
| (macOS SwiftUI App) |         +-------------------+          +-------------------+
+---------------------+
```

- **`GeminiWebCoreKit`**（`Sources/GeminiWebCoreKit/`）：純粋な Foundation ライブラリ（SwiftUI インポートなし）。HTTP コントロールプレーンクライアント、LaunchAgent／モジュール管理、`config.json` 編集、Cookie 更新、権限診断、ログ追跡、`@MainActor` `AppStore` を収録。
- **`GeminiWebStudio`**（`Sources/GeminiWebStudio/`）：ネイティブ macOS 14+ SwiftUI アプリ（`MenuBarExtra` + `WindowGroup` + ヘッドレス `--once` モード）。
- **オープンコントロールプレーン仕様**（`docs/CONTROL_PLANE_SPEC.md`）：`gemini-web-gateway`（`>= 0.1.9`）の HTTP/JSON 契約。

## クイックスタート

### 要件

- macOS 14.0（Sonoma）以降
- Swift 6.0+ ツールチェーン（Xcode 16+ または Command Line Tools）
- 稼働中の `gemini-web-gateway`（`>= 0.1.9`、`http://127.0.0.1:18090`、オフラインテストでは不要）

### ユニットテストの実行

```bash
swift test
```

### `.app` バンドルのビルドとインストール

```bash
./scripts/bundle_app.sh --install
```

オプションフラグ：

```bash
./scripts/bundle_app.sh --debug                     # dist/ に Debug ビルド
./scripts/bundle_app.sh --sign "Developer ID ..."   # カスタム署名 ID（または CODESIGN_IDENTITY）
```

### ヘッドレス Cookie 更新（`--once`）

```bash
"$HOME/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio" --once
```

## コミュニティクライアントの作成（Windows / Web / TUI）

[`docs/CONTROL_PLANE_SPEC.md`](docs/CONTROL_PLANE_SPEC.md) を参照してください。

## プライバシーとセキュリティ

- **ローカル限定：** ローカルゲートウェイ（`127.0.0.1:18090`）およびローカル設定／ログファイルとのみ通信します。
- **テレメトリゼロ：** アナリティクスやクラッシュ送信、サードパーティ追跡はありません。
- **プロンプト・Cookie 非記録：** プロンプト本文、応答本文、生の Cookie 値をログや UI に保存・表示しません。

## ロードマップとコントリビュート

- **ロードマップ：** [`ROADMAP.md`](ROADMAP.md) を参照してください。
- **コントリビュート：** [`CONTRIBUTING.md`](CONTRIBUTING.md) をお読みください。
- **セキュリティ：** Issue に Cookie や `__Secure-*PSID` を貼らないでください。[`SECURITY.md`](SECURITY.md) を参照してください。
- **コミュニティ Q&A：** [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions)。

## よくある質問（FAQ）

- **Claude Code・Codex・OpenCode・Zed を接続するには？** Homebrew（`brew install --cask luckycat133/tap/gemini-web-studio`）でインストールし、**アプリ接続** から **ワンクリック設定** をクリックしてください。
- **Intel Mac にも対応していますか？** はい、`v0.4.5` 以降 Universal（`arm64` + `x86_64`）バイナリを提供しています。
- **対応プランは？** `Free`・`Plus`・`Pro`・`Ultra` を `/health`（`account_tier`）から自動検出します。
- **LAN 共有はできますか？** **アプリ接続** の **LAN マルチデバイス共有** から `0.0.0.0` バインドと 32 桁 16 進 API キーを有効化できます。
- **Google 公式ですか？** いいえ、非公式のローカル限定コミュニティプロジェクトです。

## ライセンス

GNU Affero General Public License v3.0 only（[`AGPL-3.0-only`](LICENSE)）。
