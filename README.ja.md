# Gemini Web Studio

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md)

**お持ちの Gemini Web サブスクリプションを Codex・Claude Code・OpenCode・Zed・Grok Build からそのまま利用 —— `127.0.0.1` ローカル動作・公式 API 課金なし。**

**Gemini Web Studio**（`gemini-web-app`）は、Google のネイティブ macOS `Gemini.app`（GM3v13 ライト／ダーク）に準拠した macOS 14+ Universal（Apple Silicon + Intel）向け SwiftUI 管理ハブ＆メニューバーアプリです。ローカルの Anthropic + OpenAI / Responses 互換ゲートウェイ（`gemini-web-gateway`）、MCP サーバー（`gemini-web-mcp`）、ネイティブ macOS 自動承認を 1 つの軽量ウィンドウで一元管理し、ワンクリック IDE 設定、リアルタイム TTFT／同時実行調整、スティッキーキャッシュ、LAN 共有、ワンクリック Chrome Cookie 更新、2 段階権限ガイド、6 言語自動対応、SHA-256 検証付きホット更新を提供します。

> [!NOTE]
> **非公式・ローカル限定に関するお知らせ：** 本エコシステムは、ご自身のログイン済みブラウザセッションを通じて `127.0.0.1` 上でコンシューマー版 Gemini Web と連携します（テレメトリ送信なし）。Google とは無関係の非公式コミュニティプロジェクトであり、Google の利用規約（ToS）や上流の変更の影響を受ける可能性があります。本番環境や規約準拠が求められる用途には公式 Gemini / Vertex AI API をご利用ください。

<p align="center">
  <img alt="Gemini Web Studio 26 秒デモ" src="docs/assets/demo.webp" width="840">
</p>

| ライトモード（Gemini.app モノクローム） | ダークモード（GM3v13 オブシディアン + オーロラ） | ワンクリック接続（Codex・Claude・OpenCode・Zed） | ネイティブメニューバー |
| :---: | :---: | :---: | :---: |
| ![ライトモード](docs/assets/studio-light.png) | ![ダークモード](docs/assets/studio-dark.png) | ![ワンクリック接続](docs/assets/studio-connect-dark.png) | <img alt="ネイティブメニューバー（ダーク）" src="docs/assets/studio-menubar-dark.png" width="210"> |

## 1 コマンドでインストールまたは更新（macOS 14+ Universal：Apple Silicon & Intel）

**Homebrew Cask** でインストール：

```bash
brew install --cask luckycat133/tap/gemini-web-studio
```

または [**GitHub Releases（`.dmg` / `.zip` + `SHA256SUMS.txt`）**](https://github.com/Luckycat133/gemini-web-app/releases/latest) から直接ダウンロード、もしくは以下の 1 行コマンドで SHA-256 検証付きインストール／更新が可能です：

```bash
curl -fsSL https://raw.githubusercontent.com/Luckycat133/gemini-web-app/main/scripts/install.sh | bash
```

インストール後は、**設定とアップデート** から **ワンクリック SHA-256 検証付きホット更新** が利用できます。

## Claude Code / Codex / OpenCode を 10 秒で接続

Studio からローカル `gemini-web-gateway`（`http://127.0.0.1:18090`）を起動したら：

```bash
# Claude Code をローカルの Anthropic 互換 Gemini Web ゲートウェイに接続
ANTHROPIC_BASE_URL=http://127.0.0.1:18090 ANTHROPIC_API_KEY=local claude
```

任意の OpenAI 互換クライアント（Codex、OpenCode、Grok Build、Zed、Devin Desktop、Open WebUI）は `http://127.0.0.1:18090/v1` に接続でき、**モジュール** タブから `gemini-web-mcp` をワンクリック登録すれば Deep Research・Nano Banana 3 画像生成/編集・Web 検索を IDE 内から利用できます。

## 主な機能

| 領域 | 概要 |
| --- | --- |
| **概要＆メニューバー** | ゲートウェイ稼働監視、ワンクリック接続テスト、クォータ残量、スティッキーキャッシュヒット率、トークン推計、**Gemini 4**（`Auto` / `Helium` / `Neon` / `Carbon`）モデル別レイテンシ計測（`helium` と `auto` は共有枠、`neon` と `carbon` はモデル別レーン）。 |
| **リアルタイムキュー＆同時実行** | 再起動不要の `PATCH /v1/gateway/config` により `max_concurrency`（`1..16`）、`max_queue`、`queue_timeout_seconds` を即時調整。 |
| **リクエスト＆サービスログ分離表示** | メタデータ専用の **リクエスト** テレメトリと **サービスログ**（`ゲートウェイ` / `承認`）を分離表示（プロンプト・Cookie は記録なし）。 |
| **モジュール管理（`api` / `mcp` / `approve`）** | `uv tool` によるインストール／更新、起動・停止、MCP クライアント登録、Studio ネイティブホスト承認（`--run-approver`）。 |
| **2 段階 macOS 権限ガイド** | システム設定下部にドッキングバーを表示し、`AXUIElement` で画面遷移を自動検出。プロンプトなしの `--once` Cookie 更新を実現。 |
| **ネイティブデザイン＆6 言語対応** | GM3v13 ライト／ダーク配色、システム言語自動追従（`English`・`简体中文`・`繁體中文`・`日本語`・`한국어`・`Español`）、ログイン時自動起動、SHA-256 ホット更新。 |

## ソースからのビルドとテスト

要件：macOS 14.0+、Swift 6.0+

```bash
swift test
./scripts/bundle_app.sh --install
```

## プライバシーとセキュリティ

- **ローカル通信のみ：** ローカルゲートウェイ（`127.0.0.1:18090`）およびローカル設定／ログファイルとのみ通信します。
- **テレメトリゼロ：** アナリティクスやクラッシュ送信、サードパーティ追跡は一切ありません。
- **プロンプト・Cookie 非記録：** プロンプト本文、応答本文、生の Cookie 値をログや UI に保存・表示しません。

## ロードマップとコントリビュート

- **ロードマップ：** 実装済みの `v0.4.x` と今後の計画は [`ROADMAP.md`](ROADMAP.md) をご覧ください。
- **コントリビュート：** バグ報告や PR は [`CONTRIBUTING.md`](CONTRIBUTING.md) をご一読ください。
- **セキュリティ：** Issue に Cookie や `__Secure-*PSID` を絶対に貼らないでください。脆弱性の非公開報告は [`SECURITY.md`](SECURITY.md) をご確認ください。
- **コミュニティ Q&A：** 質問やエコシステムクライアントの提案は [**GitHub Discussions**](https://github.com/Luckycat133/gemini-web-app/discussions) へどうぞ。

## ライセンス

GNU Affero General Public License v3.0 only（[`AGPL-3.0-only`](LICENSE)）。
