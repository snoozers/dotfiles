#!/bin/bash

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Claude Code 共通設定のガードレール
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#
# claude/settings.json は会社PCでもそのまま読み込まれる。
# プラグイン・マーケットプレイス・フック・MCP・環境変数など、
# コンプライアンスや情報セキュリティに関わる機能が混入しないよう、
# 「許可リストにある設定だけ」を通す（新機能も既定で拒否される）。
#
# 許可リストにない設定は claude/settings.private.json（私用PC専用）に移すこと。
#
# 使い方:
#   bin/check_claude_settings.sh            # 作業ツリーのファイルを検査
#   bin/check_claude_settings.sh --staged   # ステージ済みの内容を検査（pre-commit用）
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SETTINGS_PATH="claude/settings.json"

# 共通設定に置いてよいトップレベルのキー
# 追加するときは「会社PCで有効になっても問題ないか」を確認すること
ALLOWED_KEYS='[
  "language",
  "alwaysThinkingEnabled",
  "theme",
  "tui",
  "modelSettings",
  "permissions",
  "statusLine"
]'

# permissions 配下で許可するキー（defaultMode や additionalDirectories は不可）
ALLOWED_PERMISSION_KEYS='["allow", "deny", "ask"]'

# statusLine で実行してよいコマンド（dotfiles 管理下の自作スクリプトのみ）
ALLOWED_STATUSLINE_COMMAND='~/.claude/statusline-command.sh'

# git 管理してよいスキル（自作のもののみ）
ALLOWED_SKILLS=("git-commit")

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

MODE="${1:-}"
cd "$DOTFILES_DIR"

if ! command -v jq >/dev/null 2>&1; then
    echo "❌ jq が見つからないため Claude Code 設定を検査できません" >&2
    exit 1
fi

if [[ "$MODE" == "--staged" ]]; then
    SETTINGS_JSON="$(git show ":$SETTINGS_PATH" 2>/dev/null || echo '{}')"
    TRACKED_FILES="$(git diff --cached --name-only --diff-filter=ACMR)"
else
    SETTINGS_JSON="$(cat "$SETTINGS_PATH")"
    TRACKED_FILES="$(git ls-files)"
fi

ERRORS=()

if ! echo "$SETTINGS_JSON" | jq empty 2>/dev/null; then
    echo "❌ $SETTINGS_PATH が正しい JSON ではありません" >&2
    exit 1
fi

# 1. 許可リストにないトップレベルキー
while IFS= read -r key; do
    [[ -n "$key" ]] && ERRORS+=("許可されていない設定: $key")
done < <(echo "$SETTINGS_JSON" | jq -r --argjson allowed "$ALLOWED_KEYS" \
    'keys - $allowed | .[]')

# 2. permissions 配下の危険なキー（defaultMode: bypassPermissions など）
while IFS= read -r key; do
    [[ -n "$key" ]] && ERRORS+=("許可されていない設定: permissions.$key")
done < <(echo "$SETTINGS_JSON" | jq -r --argjson allowed "$ALLOWED_PERMISSION_KEYS" \
    '(.permissions // {}) | keys - $allowed | .[]')

# 3. statusLine は自作スクリプト以外を実行させない
STATUSLINE_COMMAND="$(echo "$SETTINGS_JSON" | jq -r '.statusLine.command // empty')"
if [[ -n "$STATUSLINE_COMMAND" && "$STATUSLINE_COMMAND" != "$ALLOWED_STATUSLINE_COMMAND" ]]; then
    ERRORS+=("statusLine.command が許可されていないコマンドです: $STATUSLINE_COMMAND")
fi

# 4. 自作以外のスキルを git 管理に入れない（git add -f での混入対策）
while IFS= read -r file; do
    [[ "$file" == claude/skills/* ]] || continue
    skill="${file#claude/skills/}"
    skill="${skill%%/*}"
    allowed=false
    for s in "${ALLOWED_SKILLS[@]}"; do
        [[ "$skill" == "$s" ]] && allowed=true
    done
    $allowed || ERRORS+=("許可されていないスキル: $file")
done <<< "$TRACKED_FILES"

if (( ${#ERRORS[@]} > 0 )); then
    echo "🚫 Claude Code の共通設定に、会社PCへ反映させたくない設定が含まれています" >&2
    for e in "${ERRORS[@]}"; do
        echo "   - $e" >&2
    done
    echo "" >&2
    echo "   対処: 該当の設定を claude/settings.private.json（私用PC専用）に移してください。" >&2
    echo "   会社PCで使っても問題ないと確認できた設定だけ、bin/check_claude_settings.sh の許可リストに追加してください。" >&2
    exit 1
fi

echo "✅ Claude Code 共通設定のチェックを通過しました"
