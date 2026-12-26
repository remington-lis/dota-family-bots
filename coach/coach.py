"""Local coach program - no networking. Run it before or during a game:

    python coach.py

IN to the game:  whenever dials.json changes, it is translated into the bots' own
                 folder as coach_dials.lua; bots re-read that file every ~3 s.
OUT of the game: bots print "[COACH] {...}" status lines; Dota writes them to
                 console.log when launched with -condebug. This program follows
                 that file, logs every status line to logs/<date>.jsonl with the
                 dial version in force, and prints a short summary.
Later, the AI coach plugs in here: read the status lines, decide, edit the dials.
"""
import hashlib, json, os, time
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
DOTA = r"C:\Program Files (x86)\Steam\steamapps\common\dota 2 beta\game\dota"
DIALS_JSON = os.path.join(HERE, "dials.json")
DIALS_LUA = os.path.join(DOTA, "scripts", "vscripts", "bots", "coach_dials.lua")
CONSOLE_LOG = os.path.join(DOTA, "console.log")
LOG_DIR = os.path.join(HERE, "logs")
os.makedirs(LOG_DIR, exist_ok=True)
TEAM = {2: "radiant", 3: "dire"}


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return json.dumps(v)  # JSON string escaping is valid Lua for our plain values
    if isinstance(v, list):
        return "{" + ", ".join(lua_value(x) for x in v) + "}"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if str(k).startswith("_"):
                continue
            parts.append(f"[{json.dumps(str(k))}] = {lua_value(x)}")
        return "{" + ", ".join(parts) + "}"
    return "nil"


def publish_dials(state):
    inj_path = os.path.join(HERE, "inject.lua")  # optional live Lua each bot runs on every read
    try:
        m = os.path.getmtime(DIALS_JSON)
        if os.path.exists(inj_path):
            m = max(m, os.path.getmtime(inj_path))
        for tn in ("radiant", "dire"):  # per-team coach files (12-17): each team's coach writes only its own file
            tp = os.path.join(HERE, f"dials_{tn}.json")
            if os.path.exists(tp):
                m = max(m, os.path.getmtime(tp))
    except OSError:
        return
    if m == state.get("mtime"):
        return
    state["mtime"] = m
    try:
        with open(DIALS_JSON, encoding="utf-8") as f:
            raw = f.read()
        data = json.loads(raw)
        for tn in ("radiant", "dire"):
            tp = os.path.join(HERE, f"dials_{tn}.json")
            if not os.path.exists(tp):
                continue
            with open(tp, encoding="utf-8") as g:
                traw = g.read()
            tdata = json.loads(traw)
            raw += traw
            blk = data.setdefault(tn, {})
            blk.setdefault("team", {}).update(tdata.get("team") or {})
            heroes = blk.setdefault("heroes", {})
            for h, hv in (tdata.get("heroes") or {}).items():
                heroes.setdefault(h, {}).update(hv)
            if tdata.get("positions"):
                data.setdefault("positions", {}).setdefault(tn, {}).update(tdata["positions"])
    except Exception as e:
        print(f"--- dials.json not valid yet, keeping version {state.get('version')}: {e}", flush=True)
        return
    version = hashlib.sha1(raw.encode()).hexdigest()[:8]
    body = {k: v for k, v in data.items() if not k.startswith("_")}
    body["v"] = version
    tmp = DIALS_LUA + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        inject = ""
        if os.path.exists(inj_path):
            with open(inj_path, encoding="utf-8") as g:
                inject = "do\nlocal __positions = " + lua_value(data.get("positions") or {}) + "\n" + g.read() + "\nend\n"
        f.write("-- Written by coach.py; edit dials.json instead.\n" + inject + "return " + lua_value(body) + "\n")
    os.replace(tmp, DIALS_LUA)  # swap in one step so a bot never reads half a file
    state["version"] = version
    print(f"--- dials published, version {version}", flush=True)


def current_console_log():
    """Dota 'tears off' console.log into console.<matchid>.log when a match starts; follow the newest."""
    folder = os.path.dirname(CONSOLE_LOG)
    try:
        logs = [os.path.join(folder, n) for n in os.listdir(folder) if n.startswith("console") and n.endswith(".log")]
    except OSError:
        return CONSOLE_LOG
    return max(logs, key=os.path.getmtime) if logs else CONSOLE_LOG


def follow_console(state):
    path = current_console_log()
    if path != state.get("path"):
        state["path"], state["pos"] = path, 0
        print(f"--- following {os.path.basename(path)}", flush=True)
    try:
        size = os.path.getsize(path)
    except OSError:
        if not state.get("warned"):
            print("--- no console.log yet (Dota needs the -condebug launch option); dials still work", flush=True)
            state["warned"] = True
        return
    pos = state.get("pos")
    if pos is None or size < pos:  # first look, or Dota started a fresh log
        pos = size if pos is None else 0
    if size == pos:
        state["pos"] = pos
        return
    with open(path, "rb") as f:
        f.seek(pos)
        chunk = f.read()
    state["pos"] = pos + len(chunk)
    for line in chunk.decode("utf-8", "replace").splitlines():
        i = line.find("[COACH] ")
        if i < 0:
            continue
        try:
            d = json.loads(line[i + 8:])
        except Exception:
            continue
        entry = {"received": datetime.now().isoformat(timespec="seconds"), "dials_version": state.get("version"), "data": d}
        with open(os.path.join(LOG_DIR, datetime.now().strftime("%Y-%m-%d") + ".jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\n")
        t = d.get("t", 0) or 0
        if "chat" in d:
            print(f"chat    game {t // 60}:{t % 60:02d} | player {d.get('pid')}: {d.get('chat')}", flush=True)
            continue
        if "allies" not in d:  # snaps and events are logged above; only the full status report prints here
            continue
        allies = d.get("allies", [])
        alive = sum(1 for a in allies if a.get("a"))
        print(f"{TEAM.get(d.get('team'), d.get('team')):7} game {t // 60}:{t % 60:02d} | allies alive {alive}/{len(allies)} "
              f"| bots read dials: {d.get('read')} (version {d.get('v')})", flush=True)


if __name__ == "__main__":
    state = {}
    print(f"Coach running. Dials: {DIALS_JSON}\n  -> {DIALS_LUA}\nReading: {CONSOLE_LOG}  (Ctrl+C to stop)", flush=True)
    while True:
        for fn in (publish_dials, follow_console):
            try:
                fn(state)
            except Exception as e:  # a file mid-edit: try again next second
                state.pop("mtime", None) if fn is publish_dials else None
                print(f"--- {fn.__name__} failed, retrying: {e!r}", flush=True)
        time.sleep(1)
