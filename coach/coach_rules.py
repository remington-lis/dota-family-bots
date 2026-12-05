"""Rule-based team coach (first version, no AI). Every 10 s it reads the newest status
report for one team from logs/<date>.jsonl and adjusts that team's dials in dials.json.
It only changes decisions (dials), never gold, experience or stats.

Run: python coach_rules.py radiant
Every change is written to decisions.log with the reason.
"""
import json, os, sys, time
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
DIALS = os.path.join(HERE, "dials.json")
TEAM_NAME = sys.argv[1] if len(sys.argv) > 1 else "radiant"
TEAM_ID = {"radiant": 2, "dire": 3}[TEAM_NAME]

# Baseline plan; the phases below override parts of it.
BASE = {"skill": "unfair", "aggression": 0.3, "gank": 1.4, "press_advantage": 1.6, "push": 1.2,
        "defend_outnumbered": 0.4, "follow_humans": 1.3}


def latest_report():
    path = os.path.join(HERE, "logs", datetime.now().strftime("%Y-%m-%d") + ".jsonl")
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.readlines()[-40:]
    except OSError:
        return None
    for line in reversed(lines):
        try:
            d = json.loads(line)["data"]
        except Exception:
            continue
        if d.get("team") == TEAM_ID:
            return d
    return None


class DialsLock:
    """Both team coaches edit dials.json; take turns so one never overwrites the other's change."""
    def __enter__(self):
        self.path = DIALS + ".lock"
        for _ in range(100):
            try:
                self.fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
                return self
            except FileExistsError:
                try:
                    if time.time() - os.path.getmtime(self.path) > 10:  # stale lock from a crash
                        os.remove(self.path)
                except OSError:
                    pass  # the other coach just released it
                time.sleep(0.05)
        raise TimeoutError("dials.json lock busy")

    def __exit__(self, *a):
        os.close(self.fd)
        os.remove(self.path)


def lane_of(x, y):
    if abs(x - y) < 2500:
        return "mid"
    return "top" if y > x else "bot"


SMOKE = {"prev": None, "last": -1000}
BACKOUT = {"last": -1000}


def smoke_call(r, allies):
    """What a human sees, nothing more: 3+ enemies that were in view, close together,
    all drop out of view at the same moment (Smoke of Deceit, or a grouped gank).
    Returns a 'group up' call on the humans (or the team), or None."""
    t = r.get("t", 0)
    en = [e for e in r.get("enemies", []) if e.get("a") and e.get("ago", -1) >= 0]
    prev, SMOKE["prev"] = SMOKE["prev"], {i: e.get("ago", -1) for i, e in enumerate(r.get("enemies", []))}
    if prev is None or t < 120 or t - SMOKE["last"] < 90:
        return None
    gone = [e for i, e in enumerate(r.get("enemies", []))
            if e.get("a") and 2 <= e.get("ago", -1) <= 12 and 0 <= prev.get(i, -1) <= 2]
    if len(gone) < 3:
        return None
    cx = sum(e["x"] for e in gone) / len(gone)
    cy = sum(e["y"] for e in gone) / len(gone)
    close = [e for e in gone if ((e["x"] - cx) ** 2 + (e["y"] - cy) ** 2) ** 0.5 < 1800]
    if len(close) < 3:
        return None
    alive = [a for a in allies if a.get("a")]
    anchor = [a for a in alive if not a.get("b")] or alive
    if not anchor:
        return None
    SMOKE["last"] = t
    ax = sum(a["x"] for a in anchor) / len(anchor)
    ay = sum(a["y"] for a in anchor) / len(anchor)
    return {"id": f"s{t}", "kind": "group", "x": round(ax), "y": round(ay), "expires": t + 25, "src": "smoke",
            "say": f"{len(close)} enemies just vanished together - could be smoke, stick together"}



BRAIN = {"items": {}, "last_note": -1000, "spike_until": -1000, "fight_until": -1000, "bb_warned": {}, "enemy_items": {}}
BIG_ITEMS = {"black_king_bar": "BKB", "blink": "Blink", "overwhelming_blink": "Blink", "swift_blink": "Blink", "arcane_blink": "Blink",
             "desolator": "Desolator", "bfury": "Battle Fury", "manta": "Manta", "butterfly": "Butterfly", "assault": "Assault Cuirass",
             "ultimate_scepter": "Aghanim's", "sheepstick": "Hex", "refresher": "Refresher", "satanic": "Satanic", "skadi": "Skadi",
             "radiance": "Radiance", "abyssal_blade": "Abyssal Blade", "daedalus": "Daedalus", "monkey_king_bar": "MKB",
             "heart": "Heart", "shivas_guard": "Shiva's", "silver_edge": "Silver Edge", "bloodthorn": "Bloodthorn", "mjollnir": "Mjollnir"}


def coach_brain(r, plan, why, human_team, alive, enemies_alive, edge):
    """Uses everything the team can see: items, ultimates, buyback, scoreboard, Roshan."""
    t = r.get("t", 0)
    allies = r.get("allies", [])
    enemies = r.get("enemies", [])
    notes = []
    # 1) power spikes: a teammate just finished a big item
    for a in allies:
        have = set(a.get("it") or [])
        before = BRAIN["items"].get(a["n"], have)
        for it in have - before:
            if it in BIG_ITEMS and t >= 600:
                notes.append((3, f"{a['n'].replace('_', ' ')} just got {BIG_ITEMS[it]} - good time to fight"))
                BRAIN["spike_until"] = t + 60
        BRAIN["items"][a["n"]] = have
    if t < BRAIN["spike_until"] and not human_team:
        plan.update(push=max(plan.get("push", 1.0), 1.6), aggression=max(plan.get("aggression", 0), 0.35))
        why.append("item power spike: push now")
    # 2) ultimates ready vs enemies down: a fight window
    ults_up = sum(1 for a in alive if a.get("ult") == 0)
    if t >= 600 and ults_up >= 3 and enemies_alive <= len(alive):
        if t >= BRAIN["fight_until"]:
            notes.append((5, f"{ults_up} of our ultimates are ready - look for a fight"))
            BRAIN["fight_until"] = t + 120
        if not human_team:
            plan.update(aggression=max(plan.get("aggression", 0), 0.4), gank=max(plan.get("gank", 1.0), 1.4))
            why.append(f"{ults_up} ultimates ready: fight window")
    # 3) Roshan: up, and we have the numbers
    rk = r.get("rosh_killed") or 0
    rosh_up = (rk == 0) or (t - rk >= 660)
    enemies_dead = sum(1 for e in enemies if not e.get("a"))
    if t >= 900 and rosh_up and len(alive) >= 4 and (enemies_dead >= 2 or edge >= 2) and t - BRAIN.get("rosh_note", -1000) >= 180:
        BRAIN["rosh_note"] = t
        notes.append((2, f"Roshan is up and {enemies_dead} of theirs are dead - take Roshan"))
        why.append("Roshan window")
    # 4) buyback: late game cores without buyback should play safe
    if t >= 1800:
        for a in alive:
            if a.get("bb") is False and (a.get("nw") or 0) >= 10000:
                last = BRAIN["bb_warned"].get(a["n"], -1000)
                if t - last >= 180:
                    notes.append((4, f"{a['n'].replace('_', ' ')} has no buyback - play it safe"))
                    BRAIN["bb_warned"][a["n"]] = t
    # 5) enemy items worth knowing: Aegis, BKB, Blink (seen on them)
    for e in enemies:
        key = e.get("n") or "?"
        have = set(e.get("it") or [])
        before = BRAIN["enemy_items"].get(key, set())
        new = have - before
        if "aegis" in new:
            notes.append((1, f"their {key.replace('_', ' ')} has Aegis - don't fight until it's used or expires"))
        elif new & {"black_king_bar", "blink", "overwhelming_blink", "swift_blink", "arcane_blink"} and t >= 600:
            it = sorted(new & set(BIG_ITEMS))[0]
            notes.append((3, f"their {key.replace('_', ' ')} now has {BIG_ITEMS.get(it, it)}"))
        BRAIN["enemy_items"][key] = have
    # one piece of advice at a time, at most every 45 s, only where humans can read it
    # queue advice (kept 90 s) so nothing important is lost to the 45 s spacing
    pend = [n for n in BRAIN.setdefault("pending", []) if n[2] > t]
    for pr, text in notes:
        if all(text != n[1] for n in pend):
            pend.append((pr, text, t + 90))
    BRAIN["pending"] = pend
    if pend and human_team and t - BRAIN["last_note"] >= 45 and "call" not in plan:
        pend.sort(key=lambda n: n[0])  # most important first: Aegis, Roshan, items, buyback, ultimates
        pr, text, _ = pend.pop(0)
        BRAIN["last_note"] = t
        plan["call"] = {"id": f"n{t}", "kind": "note", "src": "coach", "expires": t + 5, "say": text}
        why.append("coach advice: " + text)


def decide(r):
    t = r.get("t", 0)
    allies = r.get("allies", [])
    alive = [a for a in allies if a.get("a")]
    enemies_alive = sum(1 for e in r.get("enemies", []) if e.get("a"))
    edge = len(alive) - enemies_alive
    plan = dict(BASE)
    why = []
    if any(not a.get("b") for a in allies):  # team has human players: bots support them
        plan.update(follow_humans=1.2, follow_reach=8000, farm_when_humans_fight=0.5, press_advantage=0.4,
                    call_strength=0.45, ping_call_secs=15)  # a ping is a suggestion, not an order
        why.append("support the humans: join their fights and pushes anywhere on the map")
    if t < 600:
        plan.update(gank=1.6, push=1.0, aggression=0.35)
        why.append("laning: gank and trade hard to snowball")
    elif t < 1500:
        plan.update(gank=1.3, push=1.3)
        why.append("midgame: group up, take towers")
    else:
        plan.update(gank=1.0, push=1.4, farm=0.8)
        why.append("lategame: stay grouped, objectives over farm")
    human_team = any(not a.get("b") for a in allies)
    if human_team:
        plan["aggression"] = min(plan.get("aggression", 0), -0.5)  # supports on a human team back off sooner
        plan["push"] = min(plan.get("push", 1.0), 1.0)  # bots on a human team push WITH the humans, not alone
    if edge >= 2 and len(alive) >= 3:
        sx = sum(a["x"] for a in alive) / len(alive)
        sy = sum(a["y"] for a in alive) / len(alive)
        lane = lane_of(sx, sy)
        # Team call: everyone (bots AND humans, via team chat) groups on one lane and pushes it together.
        plan["call"] = {"id": f"c{t}", "kind": "push", "lane": lane, "expires": t + 60, "src": "coach",
                        "say": f"we are up {edge} heroes - group {lane} and push together"}
        if not human_team:
            plan.update(push=1.7, aggression=0.5, focus_lane=lane, focus_strength=0.35)
        why.append(f"up {edge} heroes: team call push {lane}")
    elif edge <= -2:
        plan.update(push=0.7, aggression=-0.2, gank=0.8)
        plan.pop("focus_lane", None)
        why.append(f"down {-edge} heroes: play safe until respawns")
    # Missing enemies: what any player watches. 3+ enemy heroes out of sight for a while and
    # we are not up a hero -> don't walk deep into their side to push.
    missing = sum(1 for e in r.get("enemies", []) if e.get("a") and e.get("ago", 0) >= 6)
    if t >= 600 and missing >= 3 and (edge < 0 or (edge == 0 and human_team)):
        plan["push"] = min(plan.get("push", 1.0), 0.5)
        plan["gank"] = min(plan.get("gank", 1.0), 0.8)
        plan.pop("focus_lane", None)
        why.append(f"{missing} enemies missing and not ahead: no deep pushes")
    # Back out of their base once they are back up: the throw in game 4 (40:32) was staying
    # on their high ground after their heroes respawned, against 5 defenders with the
    # defender's advantage.
    enemy_anc = (5500, 4900) if TEAM_ID == 2 else (-5900, -5400)
    if alive and t >= 900:
        cx = sum(a["x"] for a in alive) / len(alive)
        cy = sum(a["y"] for a in alive) / len(alive)
        in_their_base = ((cx - enemy_anc[0]) ** 2 + (cy - enemy_anc[1]) ** 2) ** 0.5 < 4500
        if in_their_base and enemies_alive >= 4 and edge <= 0:
            plan["push"] = min(plan.get("push", 1.0), 0.3)
            plan.pop("focus_lane", None)
            if t - BACKOUT["last"] >= 45:
                BACKOUT["last"] = t
                home = [a for a in alive if not a.get("b")] or alive
                plan["call"] = {"id": f"b{t}", "kind": "group", "src": "smoke", "expires": t + 20,
                                "x": round(sum(a["x"] for a in home) / len(home) * 0.6),
                                "y": round(sum(a["y"] for a in home) / len(home) * 0.6),
                                "say": f"{enemies_alive} of them are back up - back out of their base"}
            why.append("in their base and they respawned: back out")
    # All-bot team ahead on levels: press it - push and take objectives instead of letting
    # the other team farm back (game 9: up ~1 level for 30 minutes and never closed it out).
    if not human_team and t >= 900:
        my_lv = sum(a.get("lv", 0) for a in allies) / max(1, len(allies))
        seen = [e.get("lv") for e in r.get("enemies", []) if e.get("lv")]
        their_lv = sum(seen) / len(seen) if seen else None
        if their_lv is not None and my_lv - their_lv >= 1.0 and edge >= 0:
            plan.update(push=max(plan.get("push", 1.0), 1.7), aggression=max(plan.get("aggression", 0), 0.4), farm=0.7)
            why.append(f"ahead {my_lv - their_lv:.1f} levels: press it, push and take objectives")
    coach_brain(r, plan, why, human_team, alive, enemies_alive, edge)
    sc = smoke_call(r, allies)
    if sc is not None:
        plan["call"] = sc
        why.append(sc["say"])
    return plan, why


def main():
    last_box = [None]
    print(f"Rule coach for {TEAM_NAME} running", flush=True)
    while True:
        try:
            step(last_box)
        except Exception as e:  # never let one bad cycle stop the coach
            print(f"--- coach cycle failed, retrying: {e!r}", flush=True)
        time.sleep(10)


def step(last_box):
    if True:
        r = latest_report()
        if r:
            plan, why = decide(r)
            if plan != last_box[0]:
                with DialsLock():
                    with open(DIALS, encoding="utf-8") as f:
                        d = json.load(f)
                    team = d.setdefault(TEAM_NAME, {"team": {}, "heroes": {}}).setdefault("team", {})
                    keep = {k: v for k, v in team.items() if k in ("stand_in", "follow_min_humans")}
                    t_now = r.get("t", 0)
                    old_call = team.get("call") if isinstance(team.get("call"), dict) else None
                    live_old = old_call if old_call and old_call.get("expires", 0) > t_now else None
                    if live_old and (live_old.get("src") == "manual" or
                                     (live_old.get("src") == "smoke" and plan.get("call", {}).get("src") != "smoke") or
                                     ("call" in plan and live_old.get("lane") is not None and
                                      live_old.get("lane") == plan["call"].get("lane"))):
                        plan["call"] = live_old  # keep a manual call, or the same coach call (no re-announce)
                    d[TEAM_NAME]["team"] = {**plan, **keep}
                    tmp = DIALS + "." + TEAM_NAME + ".tmp"
                    with open(tmp, "w", encoding="utf-8") as f:
                        json.dump(d, f, indent=2)
                    os.replace(tmp, DIALS)
                t = r.get("t", 0)
                msg = f"{datetime.now():%H:%M:%S} game {t // 60}:{t % 60:02d} | " + "; ".join(why) + f" | {plan}"
                with open(os.path.join(HERE, f"decisions_{TEAM_NAME}.log"), "a", encoding="utf-8") as f:
                    f.write(msg + "\n")
                print(msg, flush=True)
                last_box[0] = plan


if __name__ == "__main__":
    main()
