# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Powerlevel10k Instant Prompt (即時プロンプト)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#
# .zshrc の読み込みを高速化するため、zsh起動時にキャッシュされたプロンプトを
# 先に表示します。このブロックより上に記述すべきは、コンソール入力を
# 必要とする初期化コードのみです。(例: パスワード入力、[y/n]確認)
#
if [ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Oh My Zsh (OMZ) の設定
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# OMZ のインストールパス
export ZSH="$HOME/.oh-my-zsh"

# OMZ のテーマ設定 (Powerlevel10k を使用)
ZSH_THEME="powerlevel10k/powerlevel10k"

# OMZ のプラグイン設定
plugins=(
  git                     # git コマンドのエイリアスや補完
  zsh-autosuggestions     # コマンド履歴に基づく入力候補の表示
  zsh-syntax-highlighting # コマンドラインの構文ハイライト
)

# OMZ の初期化
# ※ この行より下で $ZSH を使う設定や OMZ プラグインに依存する設定を記述
source $ZSH/oh-my-zsh.sh

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Powerlevel10k の設定読み込み
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#
# p10k の設定ファイル (~/.p10k.zsh) を読み込みます。
# 設定をカスタマイズしたい場合は `p10k configure` を実行するか、
# ~/.p10k.zsh を直接編集してください。
#
[ ! -f ~/.p10k.zsh ] || source ~/.p10k.zsh

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 環境変数 (Environment Variables)
# 基本的には.zshprofileに記述する。
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# cmux: Claude Code 起動時に cmux 同梱の cmux-cua スキルを
# ~/.claude/skills/cmux-cua へリンクさせる (cmux 更新に自動追従)
export CMUX_COMPUTER_USE_INSTALL_GLOBAL_SKILL=1

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# エイリアス (Aliases) & 関数 (Functions)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# Docker
alias dc='docker-compose'

# Git (基本)
alias push='git push'
alias pull='git pull'
alias st='git stash'
alias ch='git checkout'
alias chp='git cherry-pick'

# Git (fzf連携): ブランチを fzf で選択して checkout
# プレビューでブランチのコミット履歴を表示、入力欄は上部に表示
alias sw='git checkout $(git branch --sort=-committerdate --format="%(refname:short)|%(committerdate:relative)|%(subject)" |
  column -t -s "|" |
  fzf --exact \
      --no-sort \
      --prompt="BRANCH> " \
      --layout=reverse \
      --preview="git log --color --oneline --graph {1} -20" \
      --preview-window=right:60% \
  | awk "{print \$1}")'

# Git (関数): コード変更履歴 (特定の文字列) を検索
# Usage: gs <search_string> [file_path]
alias gs='(){git log -p -S $1 $2}'

# Git (関数): マージ済みのローカルブランチを一括削除
alias gdb='delete-all-branch'
delete-all-branch() {
  # リモートの最新状態を取得
  echo "📡 リモートの最新状態を取得中..."
  git fetch --prune --quiet

  # 削除対象のブランチを収集
  local branches_to_delete=$(
    {
      git branch --merged main 2>/dev/null
      git branch --merged master 2>/dev/null
      git branch --merged develop 2>/dev/null
    } | egrep -v '\*|develop|master|main' | sort -u
  )

  # 削除対象がない場合
  if [ -z "$branches_to_delete" ]; then
    echo "✅ 削除可能なマージ済みブランチはありません"
    return 0
  fi

  # 削除対象を表示
  echo "\n🗑️  削除対象のブランチ:"
  echo "$branches_to_delete" | sed 's/^/  • /'

  # 確認
  echo -n "\n❓ これらのブランチを削除しますか？ (y/N): "
  if read -q; then
    echo # 改行
    echo "\n🔄 ブランチを削除中..."

    # ブランチを1つずつ削除（進行状況を表示）
    local count=0
    local total=$(echo "$branches_to_delete" | wc -l | tr -d ' ')

    echo "$branches_to_delete" | while read branch; do
      if [ -n "$branch" ]; then
        count=$((count + 1))
        git branch -d "$branch" 2>/dev/null
        echo "  [$count/$total] ✓ $branch"
      fi
    done

    echo "\n✨ 完了！ $total 個のブランチを削除しました"
  else
    echo # 改行
    echo "❌ キャンセルしました"
  fi
}

# macOS固有: trash-cliを使った安全なrm
case "$OSTYPE" in
  darwin*)
    has() {
      which "$1" >/dev/null 2>&1
      return $?
    }
    if has trash; then
      alias rm='(){trash $*}'
    fi
    ;;
esac

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# Zsh オプション (setopt)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# cd 時に自動で pushd を行い、ディレクトリスタックに積む
setopt auto_pushd

# ディレクトリスタックに重複するディレクトリを積まない
setopt pushd_ignore_dups

# コマンドの打ち間違いを訂正 (correct)
setopt correct
SPROMPT="correct: %F{red}%R%f -> %F{green}%r%f ? [Yes/No/Abort/Edit] => "

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# ディレクトリ履歴 (cdr - Recent Directories)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#
# cdr コマンドを有効化し、ログアウト後もディレクトリ履歴を保持します。
# 'cdr [Tab]' で履歴リストを表示できます。
#
autoload -Uz add-zsh-hook
autoload -Uz chpwd_recent_dirs cdr
add-zsh-hook chpwd chpwd_recent_dirs

# cdr コマンドで履歴にないディレクトリにも移動可能にする
zstyle ":chpwd:*" recent-dirs-default true

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# fzf 連携 (インタラクティブ・フィルタリング)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# ------------------------------------------------------------
# [Ctrl + R]: コマンド履歴 (history) を fzf で検索
# インライン表示でコンテキストを保持
# ------------------------------------------------------------
fzf-select-history() {
  local selected
  selected=$(history -n -r 1 |
    fzf --exact \
        --scheme=history \
        --tiebreak=index \
        --query="$LBUFFER" \
        --height=40% \
        --layout=reverse \
        --border \
        --prompt="HISTORY> ")
  if [[ -n "$selected" ]]; then
    # history -n は複数行コマンドの改行をリテラルな \n に変換するため、
    # 実際の改行文字に復元する
    BUFFER="${selected//\\n/$'\n'}"
  fi
  CURSOR=$#BUFFER
  zle reset-prompt
}
zle -N fzf-select-history
bindkey '^r' fzf-select-history

# ------------------------------------------------------------
# [Ctrl + U]: ディレクトリ履歴 (cdr) を fzf で検索して cd
# プレビューでディレクトリ内容を事前確認
# ------------------------------------------------------------
fzf-cdr() {
  local destination="$(cdr -l |
    sed -e 's/^[[:digit:]]*[[:blank:]]*//' |
    sed "s|^~|$HOME|" |
    fzf --exact \
        --no-sort \
        --query="$LBUFFER" \
        --height=40% \
        --layout=reverse \
        --border \
        --prompt="DIR> " \
        --preview='ls -laG {} 2>/dev/null || echo "ディレクトリが存在しません"' \
        --preview-window=right:50%)"
  if [ -n "$destination" ]; then
    BUFFER="cd $destination"
    zle accept-line
  else
    zle reset-prompt
  fi
}
zle -N fzf-cdr
bindkey '^u' fzf-cdr

# ------------------------------------------------------------
# プロセス検索・Kill
# ------------------------------------------------------------
# プロセスを検索して kill (Space で複数選択可能)
alias fkill='ps aux |
  fzf --header="Space: Mark | Enter: Kill selected" \
      --height=40% \
      --layout=reverse \
      --multi \
      --bind="space:toggle+down" \
      --preview="echo {}" \
      --preview-window=down:3:wrap |
  awk "{print \$2}" |
  xargs kill -9'

# ------------------------------------------------------------
# 環境変数の検索
# ------------------------------------------------------------
# 環境変数を検索・表示
alias fenv='env | sort | fzf --height=40% \
               --layout=reverse \
               --preview="echo {}" \
               --preview-window=down:3:wrap'

# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# マシン固有設定の読み込み (.zshrc_local)
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#
# この .zshrc ファイルは dotfiles で管理することを想定しています。
# APIキーや会社PC特有のプロキシ設定など、マシン固有の機密情報は
# .zshrc_local (dotfiles 管理外) に記述し、ここで読み込みます。
#
[ -f $ZDOTDIR/.zshrc_local ] && . $ZDOTDIR/.zshrc_local
