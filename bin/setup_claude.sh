#!/bin/bash

set -e

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Claude Code 設定セットアップスクリプト
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

DOTFILES_DIR="${ZDOTDIR:-$HOME}/dotfiles"
CLAUDE_DIR="$HOME/.claude"
CLAUDE_SRC="$DOTFILES_DIR/claude"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "🤖 Claude Code 設定セットアップ"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 1. ~/.claude/ ディレクトリの作成
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

if [[ -d "$CLAUDE_DIR" ]]; then
    echo "✅ ~/.claude/ ディレクトリは既に存在します"
else
    echo "📁 ~/.claude/ ディレクトリを作成中..."
    mkdir -p "$CLAUDE_DIR"
    echo "✅ ~/.claude/ ディレクトリを作成しました"
fi

echo ""

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 2. シンボリックリンクの作成
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

echo "🔗 シンボリックリンクを作成中..."

# settings.json
if [[ -L "$CLAUDE_DIR/settings.json" ]]; then
    echo "✅ settings.json は既にシンボリックリンクです"
else
    if [[ -f "$CLAUDE_DIR/settings.json" ]]; then
        BACKUP="$CLAUDE_DIR/settings.json.backup.$(date +%Y%m%d%H%M%S)"
        echo "📋 既存の settings.json をバックアップ: $BACKUP"
        mv "$CLAUDE_DIR/settings.json" "$BACKUP"
    fi
    ln -snfv "$CLAUDE_SRC/settings.json" "$CLAUDE_DIR/settings.json"
fi

# statusline-command.sh
if [[ -L "$CLAUDE_DIR/statusline-command.sh" ]]; then
    echo "✅ statusline-command.sh は既にシンボリックリンクです"
else
    if [[ -f "$CLAUDE_DIR/statusline-command.sh" ]]; then
        BACKUP="$CLAUDE_DIR/statusline-command.sh.backup.$(date +%Y%m%d%H%M%S)"
        echo "📋 既存の statusline-command.sh をバックアップ: $BACKUP"
        mv "$CLAUDE_DIR/statusline-command.sh" "$BACKUP"
    fi
    ln -snfv "$CLAUDE_SRC/statusline-command.sh" "$CLAUDE_DIR/statusline-command.sh"
fi

# CLAUDE.md（すべてのプロジェクトに効く指示）
# 会社の PC などで自分の CLAUDE.md を書いていることがあるので、中身が違えば変えない
if [[ -L "$CLAUDE_DIR/CLAUDE.md" && "$(readlink "$CLAUDE_DIR/CLAUDE.md")" == "$CLAUDE_SRC/CLAUDE.md" ]]; then
    echo "✅ CLAUDE.md は既にシンボリックリンクです"
elif [[ ! -e "$CLAUDE_DIR/CLAUDE.md" && ! -L "$CLAUDE_DIR/CLAUDE.md" ]] || cmp -s "$CLAUDE_SRC/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"; then
    ln -snfv "$CLAUDE_SRC/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"
else
    echo "⏭️  既存の CLAUDE.md を残しました（dotfiles のものと中身が違います）"
fi

echo ""

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 3. 実行権限の付与
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

chmod +x "$CLAUDE_SRC/statusline-command.sh"
echo "✅ statusline-command.sh に実行権限を付与しました"

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 3.5 ガードレール（pre-commit フック）の有効化
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 共通の settings.json に、プラグイン等の会社PCへ反映させたくない設定が
# 混入したままコミットされるのを防ぐ

chmod +x "$DOTFILES_DIR/.githooks/pre-commit" "$DOTFILES_DIR/bin/check_claude_settings.sh"
git -C "$DOTFILES_DIR" config core.hooksPath .githooks
echo "✅ pre-commit フック（Claude Code 設定のガードレール）を有効にしました"

echo ""

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 4. 完了メッセージ
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✨ Claude Code 設定のセットアップ完了！"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
