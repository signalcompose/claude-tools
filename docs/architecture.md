# Architecture

## リポジトリ構成

```
claude-tools/
├── .claude-plugin/
│   └── marketplace.json    # プラグインカタログ（必須）
├── plugins/
│   ├── cvi/               # Git subtree → signalcompose/cvi
│   ├── ypm/               # Git subtree → signalcompose/ypm
│   ├── chezmoi/           # Direct（マーケットプレイス内配置）
│   ├── code/              # Direct（マーケットプレイス内配置）
│   ├── utils/             # Direct
│   ├── ask-codex/         # Direct
│   ├── ask-gemini/        # Direct
│   ├── ask-kiro/          # Direct
│   └── x-article/         # Direct
├── docs/
│   ├── INDEX.md
│   ├── specifications.md
│   ├── architecture.md
│   ├── development-guide.md
│   ├── onboarding.md
│   └── research/
├── .claude/               # Claude Code設定
│   └── settings.json
├── CLAUDE.md
└── README.md
```

## プラグイン一覧

| プラグイン | 管理方式 | リポジトリ/配置 | 説明 |
|-----------|---------|----------------|------|
| cvi | Subtree | signalcompose/cvi | 音声通知 |
| ypm | Subtree | signalcompose/ypm | プロジェクト管理 |
| chezmoi | Direct | plugins/chezmoi | dotfiles管理 |
| code | Direct | plugins/code | コードレビュー |
| utils | Direct | plugins/utils | ユーティリティ |
| ask-codex | Direct | plugins/ask-codex | Codex統合 |
| ask-gemini | Direct | plugins/ask-gemini | Gemini API（Google Search グラウンディング）統合 |
| ask-kiro | Direct | plugins/ask-kiro | Kiro統合 |
| x-article | Direct | plugins/x-article | X Articles投稿自動化 |

## プラグイン管理方式

### Git Subtree

外部リポジトリのコードを直接取り込み。双方向の変更反映が可能。

```bash
# プル（外部→マーケットプレイス）
git subtree pull --prefix=plugins/<plugin> https://github.com/signalcompose/<plugin>.git main

# プッシュ（マーケットプレイス→外部）
git subtree push --prefix=plugins/<plugin> https://github.com/signalcompose/<plugin>.git main
```

**使用プラグイン**: cvi, ypm

### Direct（直接配置）

マーケットプレイス内に直接配置。シンプルだが独立管理はできない。

**使用プラグイン**: chezmoi, code, utils, ask-codex, ask-gemini, ask-kiro, x-article

## Cowork 向け配布（GitHub Releases）

Cowork（社内ツール）向けには `.plugin` zip ファイルを GitHub Releases に配布。
タグ命名規則 `{plugin-name}-v{semver}`（例: `x-article-v0.1.0`）で push すると CI が自動ビルド。

```bash
# Cowork 向けリリース例
git tag x-article-v0.1.0
git push origin x-article-v0.1.0
# → .github/workflows/build-cowork-plugins.yml が起動
# → plugins/x-article/ を zip 化して GitHub Releases に添付
```

**CI ワークフロー**: `.github/workflows/build-cowork-plugins.yml`

## Hook 実行マトリクス

各プラグインが登録している hook の一覧。トラブルシュート時に「どのスクリプトがいつ実行されるか」を把握するための参照。

| Hook イベント | cvi | code | ypm | utils |
|--------------|-----|------|-----|-------|
| **SessionStart** | `check-dependencies.sh` (async) | — | `check-ypm-config.sh` | `inject-session-context.sh` |
| | `cleanup-stale-locks.sh` (async) | | | |
| | `inject-cvi-context.sh` | | | |
| **Stop** | `check-speak-called.sh` | `dev-cycle-stop.sh` | — | — |
| **UserPromptSubmit** | `kill-voice.sh` | `enforce-code-review-rules.sh` | — | — |
| | `enforce-cvi-rules.sh` | `dev-cycle-guard.sh` | | |
| **Notification** | `notify-input.sh` (async) | — | — | — |
| **PostToolUse** | — | `dev-cycle-context-monitor.sh` | — | — |
| **PreToolUse** | — | `check-pr-review-gate.sh` | — | — |
| | — | `check-gitignore-security.sh` | | |
| **SessionEnd** | `kill-voice.sh` | — | — | — |

### 注意事項

- **Stop hook の競合**: cvi と code が同時に Stop を登録。両方とも `stop_hook_active` フラグをチェックし、2回目の Stop では無条件で許可する（無限ループ防止）
- **UserPromptSubmit のオーバーヘッド**: 4スクリプトが毎プロンプトで実行されるが、Claude Code が並列実行するため通常は問題にならない
- **async hook**: SessionStart の依存チェック/ロッククリーンアップ、Notification は非ブロッキング実行。コンテキスト注入を行う hook は同期のまま

## データフロー

```
User → /plugin marketplace add signalcompose/claude-tools
         ↓
Claude Code → Clone repository
         ↓
.claude-plugin/marketplace.json → Discover available plugins
         ↓
plugins/* → Load plugin configurations
         ↓
User → /plugin install <plugin>@claude-tools
         ↓
Claude Code → Copy plugin to cache, register commands
```

## キャッシュ構造

Claude Codeはインストールしたプラグインをキャッシュに保存:

```
~/.claude/plugin-cache/
└── <marketplace-name>/
    └── <plugin-name>/
        ├── .claude-plugin/
        │   └── plugin.json
        ├── commands/
        └── ...
```

> **注意**: マーケットプレイス更新後はキャッシュクリアが必要な場合がある（既知のバグ）

## 設定スコープ

プラグインは3つのスコープでインストール可能:

| スコープ | 保存先 | 共有 |
|---------|--------|------|
| user | `~/.claude/settings.json` | 個人 |
| project | `.claude/settings.json` | チーム |
| local | `.claude/settings.local.json` | ローカルのみ |
