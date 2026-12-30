#!/usr/bin/env python3
"""Claude Code の状態を cmux のサイドバーに出し、入力待ちになったら 1 回だけ通知する。

  hook   Claude Code のフックから呼ぶ。裏の作業の有無と surface を記録し、watch が居なければ起こす
  watch  監視プロセス（1 つだけ動く。セッションが無くなるか cmux に届かなくなると自分で終わる）
  once   いまの判定を表示するだけ（書き込み・通知なし）

状態の出どころ: status は `claude agents --json`、裏の作業は Stop フックの background_tasks、
裏のサブエージェントの許可要求は PermissionRequest フック（cmux の Feed フックが最大 115 秒保留し、
その間は端末にダイアログが出ず status も busy のままなので、フックで拾う）。
"""
import fcntl, glob, json, os, re, subprocess, sys, time

DIR = os.environ.get("CLAUDE_STATE_DIR", os.path.expanduser("~/.local/state/claude-cmux-state"))
ONLY = [w for w in os.environ.get("CLAUDE_STATE_ONLY_WORKSPACES", "").split(",") if w]  # 検証用の書き込み先制限
CLAUDE = os.environ.get("CLAUDE_STATE_CLAUDE_BIN", os.path.expanduser("~/.local/bin/claude"))
CMUX = os.environ.get("CMUX_CLAUDE_HOOK_CMUX_BIN") or "/Applications/cmux.app/Contents/Resources/bin/cmux"
KEY = "claude_state"
HOLD = 120              # cmux の Feed フックが許可要求を保留しうる秒数（実測 115）
TICK, FULL = 0.3, 5.0   # 変化の確認間隔 / 変化がなくても取り直す間隔（秒）
RED, YELLOW, BLUE, WHITE = "red", "yellow", "blue", "white"
ORDER = [RED, YELLOW, BLUE, WHITE]  # 1 ワークスペースに複数あるときの優先順
LOOK = {RED: ("🔴", "bell.fill", "#FF3B30"), YELLOW: ("🟡", "text.bubble.fill", "#FFCC00"),
        BLUE: ("🔵", "bolt.fill", "#4C8DFF"), WHITE: ("⚪", "hourglass", "#8E8E93")}


QUIET = dict.fromkeys(("desktop", "sound", "command", "paneFlash", "reorderWorkspace"), False)
SETTLE = 5              # 通知を送ってから cmux の一覧に載るまで、未読の付け直しを待つ秒数
AWAY = 60               # 入力がこの秒数なければ離席とみなし、開いている画面にも未読を付ける
OURS = re.compile("🔴 (許可待ち|質問への回答待ち|入力待ち)|🟡 (次の指示待ち|質問あり)")  # 監視が送った通知の題名


def run(*a):
    try:
        r = subprocess.run(a, capture_output=True, text=True, timeout=10, env=dict(os.environ, CMUX_QUIET="1"))
    except subprocess.TimeoutExpired:
        raise RuntimeError("%s: timeout" % a[1])
    if r.returncode:
        raise RuntimeError("%s: %s" % (a[1], r.stderr.strip()[:200]))
    return r.stdout


def log(**k):
    with open(os.path.join(DIR, "log.jsonl"), "a") as f:
        f.write(json.dumps(dict(t=round(time.time(), 2), **k), ensure_ascii=False) + "\n")


# ---- フック ----
def is_question(text):
    lines = [l.strip(" *_`>。)）」") for l in (text or "").strip().splitlines() if l.strip()]
    return bool(lines) and lines[-1].endswith(("?", "？"))


def hook():
    d = json.load(sys.stdin)
    if not os.environ.get("CMUX_SURFACE_ID"):   # cmux の外では何もしない
        return
    os.makedirs(DIR, exist_ok=True)
    path = os.path.join(DIR, d["session_id"] + ".json")
    ev, who = d["hook_event_name"], d.get("agent_id") or "main"
    if ev.startswith("PostToolUse") and not os.path.exists(path):
        return
    lock = open(os.path.join(DIR, "hook.lock"), "w")
    fcntl.flock(lock, fcntl.LOCK_EX)         # 並んで発火するフックの読み書きを直列にする
    if ev == "SessionEnd":
        if os.path.exists(path):
            os.remove(path)
        return
    try:
        rec = json.load(open(path))
    except (OSError, ValueError):
        rec = {}
    asks = rec.setdefault("asks", {})
    if ev.startswith("PostToolUse") and who not in asks:
        return
    if ev == "PermissionRequest":
        asks[who] = {"t": time.time(), "tool": d.get("tool_name")}
    else:
        asks.pop(who, None)
    rec["surface"] = os.environ.get("CMUX_SURFACE_ID")
    if ev in ("SessionStart", "UserPromptSubmit"):
        rec["bg"] = None                     # 作業中（ターンの途中）
    elif ev in ("Stop", "StopFailure"):
        rec["bg"] = [{"id": b.get("id"), "type": b.get("type"), "d": (b.get("description") or "")[:40]}
                     for b in d.get("background_tasks") or []]
        rec["question"] = is_question(d.get("last_assistant_message"))
    elif ev == "SubagentStop" and rec.get("bg"):  # 裏のサブエージェントが 1 つ終わった
        rec["bg"] = [b for b in rec["bg"] if b["id"] != d.get("agent_id")]
    tmp = "%s.%d" % (path, os.getpid())
    json.dump(rec, open(tmp, "w"), ensure_ascii=False)
    os.replace(tmp, path)
    if os.environ.get("CMUX_SURFACE_ID"):
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "watch"], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---- 判定 ----
def judge(s, rec, waited=0):
    # 対話セッションのメインの要求は status がすぐ waiting になるので使わない（使うと承認後の実行中も 🔴 が残る）
    asks = [(w, a) for w, a in (rec.get("asks") or {}).items()
            if not (w == "main" and s.get("kind") == "interactive")
            and time.time() - a["t"] < HOLD and not (w == "main" and waited > a["t"])]
    if asks and s.get("status") != "waiting":
        # cmux の Feed が保留している間は端末に何も出ないので、誰の要求かと、後で出ることを添える
        who, a = asks[0]
        m = re.fullmatch(r"a(.+)-[0-9a-f]{16}", who)   # 名前付きのサブエージェントは a<名前>-<16 桁>
        name = "" if who == "main" else ": " + (m[1] if m else "サブエージェント")
        return RED, "%s%s（最大2分後に端末に出ます）" % (
            "質問への回答待ち" if a["tool"] == "AskUserQuestion" else "許可待ち", name)
    if s.get("status") == "waiting":
        return RED, {"permission prompt": "許可待ち", "input needed": "質問への回答待ち"}.get(
            s.get("waitingFor"), s.get("waitingFor") or "入力待ち")
    if s.get("status") == "idle":
        return YELLOW, "次の指示待ち"
    bg = rec.get("bg")
    if not bg:
        return BLUE, "作業中"
    agents = [b["d"] for b in bg if b["type"] == "subagent"]
    text = "裏で実行中 %d 件" % len(bg) + (": " + ", ".join(agents) if agents else "")
    return (YELLOW, "質問あり（%s）" % text) if rec.get("question") else (WHITE, text)


def away():
    try:
        m = re.search(r'"HIDIdleTime" = (\d+)', run("/usr/sbin/ioreg", "-c", "IOHIDSystem", "-d", "4", "-r", "-k", "HIDIdleTime"))
        return bool(m) and int(m[1]) / 1e9 > AWAY
    except RuntimeError:
        return False


def surfaces():
    out, here = {}, not away()
    def walk(o, ws, front):
        if isinstance(o, list):
            for x in o:
                walk(x, ws, front)
        elif isinstance(o, dict):
            if "workspaces" in o:
                front = bool(o.get("key"))        # キー入力を受けるウィンドウ（cmux が前面でなければ false）
            if "panes" in o and "id" in o:
                ws, front = o["id"], front and bool(o.get("selected"))
            if o.get("type") == "terminal":
                out[o["id"]] = {"ws": ws, "title": o.get("title") or "", "seen": here and front and bool(o.get("focused"))}
            for v in o.values():
                walk(v, ws, front)
    walk(json.loads(run(CMUX, "tree", "--all", "--json", "--id-format", "both")), None, False)
    return out


def place(sessions, recs, surf):
    """セッション → 表示している surface。
    裏のセッションの環境変数はデーモンを最初に起こした surface を指すので使わず、
    surface のタイトル（＝表示中のセッション名）で探す。"""
    title = lambda name: [i for i, v in surf.items() if name and v["title"].endswith(name)]
    own, shown = {}, {}
    for s in sessions:
        if s["kind"] != "background":
            sid = recs.get(s["sessionId"], {}).get("surface")
            hit = [sid] if sid in surf else title(s.get("name"))
            if len(hit) == 1:
                own[hit[0]] = s
    for s in sessions:
        if s["kind"] == "background":
            hit = [i for i in title(s.get("name")) if own.get(i, {}).get("name") != s.get("name")]
            if len(hit) == 1:
                shown[hit[0]] = s
    return {s["sessionId"]: i for i, s in {**own, **shown}.items()}  # 裏のセッションを表示中なら、元の対話セッションは隠れている


def snapshot(waited={}):
    sessions = [s for s in json.loads(run(CLAUDE, "agents", "--json")) if s.get("status")]
    recs = {}
    for s in sessions:
        try:
            recs[s["sessionId"]] = json.load(open(os.path.join(DIR, s["sessionId"] + ".json")))
        except (OSError, ValueError):
            recs[s["sessionId"]] = {}
    surf = surfaces()
    where = place(sessions, recs, surf)
    rows = []
    for s in sessions:
        if s["status"] == "waiting":
            waited[s["sessionId"]] = time.time()
        st, text = judge(s, recs[s["sessionId"]], waited.get(s["sessionId"], 0))
        i = where.get(s["sessionId"])
        rows.append({"sid": s["sessionId"], "kind": s["kind"], "name": s.get("name") or "", "state": st,
                     "text": text, "surface": i, "ws": surf[i]["ws"] if i else None,
                     "seen": surf[i]["seen"] if i else False})
    return rows


# ---- 未読バッジ ----
def notify(r, title, **effects):
    run(CMUX, "rpc", "notification.create", json.dumps({
        "workspace_id": r["ws"], "surface_id": r["surface"], "title": title, "body": r["name"], "effects": effects}))


def sync_badge(rows, mine, sent, owner, now):
    """数字 = 未対応の 🔴 + まだ見ていない 🟡。
    🔴 は見ても対応するまで残す（音なしで付け直す）。🟡 は見たら消えたままにする。先へ進むか終わったら消す。"""
    live, states = {r["surface"]: r for r in mine if r["surface"]}, {r["sid"]: r["state"] for r in rows}
    unread = {n["surface_id"]: n for n in json.loads(run(CMUX, "list-notifications", "--json")) if not n["is_read"]}
    for sf, n in unread.items():
        if not OURS.match(n["title"]) or (ONLY and n["workspace_id"] not in ONLY):
            continue
        # 表示先を一時的に見失っただけなら残す。消すのは、先へ進んだか、送ったセッションが終わったときだけ
        state = live[sf]["state"] if sf in live else states.get(owner[sf], WHITE) if sf in owner else None
        if state in (BLUE, WHITE):
            try:
                run(CMUX, "mark-notification-read", "--id", n["id"])
                log(ev="badge", ws=n["workspace_id"][:4], v="消す")
            except RuntimeError as e:
                log(ev="error", e=str(e))
    for sf, r in live.items():
        if r["state"] == RED and sf not in unread and not r["seen"] and now - sent.get(r["sid"], 0) > SETTLE:
            try:
                notify(r, "%s %s" % (LOOK[RED][0], r["text"]), **QUIET)
                sent[r["sid"]], owner[sf] = now, r["sid"]
                log(ev="badge", ws=r["ws"][:4], v="付け直す")
            except RuntimeError as e:
                log(ev="error", e=str(e))


# ---- 監視 ----
def stamp():
    t = []
    for f in glob.glob(os.path.expanduser("~/.claude/sessions/*.json")) + glob.glob(DIR + "/*-*.json"):
        try:
            t.append((f, os.stat(f).st_mtime_ns))
        except OSError:
            pass
    return sorted(t)


def watch():
    os.makedirs(DIR, exist_ok=True)
    lock = open(os.path.join(DIR, "lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return
    log(ev="start", pid=os.getpid())
    pills, told, pending, waited, sent, owner, fails, seen, last, empty = {}, {}, {}, {}, {}, {}, 0, None, 0, 0
    while True:
        now, st = time.time(), stamp()
        if st == seen and now - last < (TICK if pending else FULL):
            time.sleep(TICK)
            continue
        try:
            rows = snapshot(waited)
            fails = 0
        except Exception as e:
            fails += 1
            log(ev="error", e=str(e))
            if fails >= 5:
                return log(ev="exit", why="cmux か claude に届かない")
            time.sleep(1)
            continue
        seen, last = st, now
        open(os.path.join(DIR, "alive"), "w").close()   # 通知フィルターが監視の生存を見る
        mine = [r for r in rows if not ONLY or r["ws"] in ONLY]
        empty = 0 if mine else empty + 1
        # 表示
        want = {}
        for r in sorted(mine, key=lambda r: ORDER.index(r["state"])):
            if r["ws"]:
                want.setdefault(r["ws"], (r["state"], r["text"]))
        for ws in set(pills) | set(want):
            if pills.get(ws) == want.get(ws):
                continue
            try:
                if ws in want:
                    e, icon, color = LOOK[want[ws][0]]
                    run(CMUX, "set-status", KEY, "%s %s" % (e, want[ws][1]), "--icon", icon, "--color", color,
                        "--priority", "100", "--workspace", ws)
                    pills[ws] = want[ws]
                else:
                    run(CMUX, "clear-status", KEY, "--workspace", ws)
                    pills.pop(ws)
                log(ev="pill", ws=ws[:4], v=want.get(ws))
            except RuntimeError as e:   # 閉じられたワークスペースなど
                log(ev="error", e=str(e))
                pills.pop(ws, None)
        # 通知（🔴 はすぐ、🟡 は 1 秒続いたら。同じ状態の間は 1 回だけ）
        for r in mine:
            sid, key = r["sid"], (r["state"], re.split("[:（]", r["text"])[0] if r["state"] == RED else "")  # 端末に出た時点で鳴らし直さない
            if r["state"] not in (RED, YELLOW):
                told[sid] = None
                pending.pop(sid, None)
            elif sid not in told and r["state"] == YELLOW:
                told[sid] = key         # 起動直後の待機は知らせない
            elif told.get(sid) != key:
                if r["state"] == YELLOW and now - pending.setdefault(sid, now) < 1:
                    continue
                title = "%s %s" % (LOOK[r["state"]][0], r["text"])
                try:
                    if r["ws"]:
                        notify(r, title, **({"markUnread": False} if r["seen"] else {}))  # 見ている画面には数字を付けない
                        sent[sid], owner[r["surface"]] = now, sid
                    else:                    # どこにも表示されていない裏のセッション
                        run("/usr/bin/osascript", "-e", "on run a", "-e",
                            "display notification (item 2 of a) with title (item 1 of a)", "-e", "end run", title, r["name"])
                except RuntimeError as e:   # 失敗したら記録し、次の周回で送り直す
                    log(ev="error", e=str(e))
                    continue
                pending.pop(sid, None)
                told[sid] = key
                log(ev="notify", sid=sid[:8], ws=(r["ws"] or "-")[:4], title=title)
        try:
            sync_badge(rows, mine, sent, owner, now)
        except (RuntimeError, ValueError) as e:
            log(ev="error", e=str(e))
        if empty > 12:
            return log(ev="exit", why="セッションなし")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "once"
    if cmd == "once":
        for r in snapshot():
            print("%s %-11s ws=%s %s | %s" % (LOOK[r["state"]][0], r["kind"], (r["ws"] or "-")[:4], r["text"], r["name"]))
    else:
        {"hook": hook, "watch": watch}[cmd]()
