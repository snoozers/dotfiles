#!/bin/sh
# cmux の notifications.hooks 用: 監視が生きている間だけ、Claude Code 由来の標準の通知を消す。
# 監視が止まっていれば標準の通知をそのまま通す（どちらも鳴らない状態を作らない）。
in=$(cat)
alive="${CLAUDE_STATE_DIR:-$HOME/.local/state/claude-cmux-state}/alive"
drop=
case "${CMUX_NOTIFICATION_AGENT_KIND-}:${CMUX_NOTIFICATION_AGENT_CATEGORY-}" in
  claude:turn-complete|claude:needs-permission|claude:idle-reminder) drop=1 ;;
  :*) # Feed の権限確認には agent が付かず、soundContext だけが付く（cmux 0.65.2 で確認）
    printf '%s' "$in" | grep -qF '"soundContext":{"agentID":"claude","alertType":"needsInput"}' && drop=1 ;;
esac
if [ -n "$drop" ] && [ -n "$(find "$alive" -mtime -30s 2>/dev/null)" ]; then
  printf '{"effects":{"record":false,"markUnread":false,"reorderWorkspace":false,"desktop":false,"sound":false,"command":false,"paneFlash":false}}'
else
  printf '%s' "$in"
fi
