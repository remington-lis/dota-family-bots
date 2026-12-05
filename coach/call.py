"""Give one team a call that its bots follow and announce in team chat.
   python call.py radiant push mid [seconds] ["text the bots say"]
   python call.py dire defend bot 45
   python call.py radiant clear        (cancel)
kind: push | defend | group.  The game clock comes from the newest bot status report."""
import json, os, sys, time
from coach_rules import DialsLock, DIALS
team, kind = sys.argv[1], sys.argv[2]
from datetime import datetime
here = os.path.dirname(os.path.abspath(__file__))
t = 0
try:
    for line in reversed(open(os.path.join(here, "logs", datetime.now().strftime("%Y-%m-%d") + ".jsonl"), encoding="utf-8").readlines()[-40:]):
        d = json.loads(line)["data"]
        if d.get("team") == {"radiant": 2, "dire": 3}[team]:
            t = d.get("t", 0); break
except OSError:
    pass
with DialsLock():
    d = json.load(open(DIALS, encoding="utf-8"))
    tm = d.setdefault(team, {"team": {}, "heroes": {}}).setdefault("team", {})
    if kind == "clear":
        tm.pop("call", None); msg = "call cleared"
    else:
        lane = sys.argv[3]; secs = int(sys.argv[4]) if len(sys.argv) > 4 else 60
        say = sys.argv[5] if len(sys.argv) > 5 else f"{kind} {lane} together"
        tm["call"] = {"id": f"m{int(time.time())}", "kind": kind, "lane": lane, "expires": t + secs, "src": "manual", "say": say}
        msg = f"{team}: {kind} {lane} until game {(t + secs) // 60}:{(t + secs) % 60:02d}"
    tmp = DIALS + ".call.tmp"; json.dump(d, open(tmp, "w", encoding="utf-8"), indent=2); os.replace(tmp, DIALS)
print(msg)
