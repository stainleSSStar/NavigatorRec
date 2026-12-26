#!/usr/bin/env python3
"""Tworzy NavigatorRec/GatherData.lua: złoża, zioła, skórowanie, zamki i kieszonkowców.

    python3 tools/build_gather.py --sql <db_world AzerothCore> --dbc <pliki .dbc> --maps <cache kafli>

--sql   gameobject(_template), creature(_template), item_template oraz *_loot_template
--dbc   Lock, Spell, FactionTemplate (klient 3.3.5a)
--maps  katalog na kafle terenu; brakujące są dociągane (patrz fix_zones.py)

Strefy punktów wynikają z danych terenu, a prostokąty map z Data.lua.
"""
import argparse
import collections
import os
import re
import struct
import sys

import fix_zones as fz

OUT = os.path.join(os.path.dirname(fz.DATA), "GatherData.lua")
HERB, MINING, LOCK, SKIN = 1, 2, 3, 4
LOCKTYPE = {1: LOCK, 2: HERB, 3: MINING}
# żyły i zioła, które zastępują zwykłe tylko czasem: liczba punktów zawyża ich ilość
RARE = {"Silver Vein", "Gold Vein", "Truesilver Deposit", "Khorium Vein", "Titanium Vein", "Black Lotus",
        "Frost Lotus", "Ooze Covered Gold Vein", "Ooze Covered Truesilver Deposit", "Dark Iron Deposit"}
INSTANCES = {
    33: "Shadowfang Keep", 34: "The Stockade", 36: "The Deadmines", 43: "Wailing Caverns", 47: "Razorfen Kraul",
    48: "Blackfathom Deeps", 70: "Uldaman", 90: "Gnomeregan", 109: "Sunken Temple", 129: "Razorfen Downs",
    189: "Scarlet Monastery", 209: "Zul'Farrak", 229: "Blackrock Spire", 230: "Blackrock Depths",
    249: "Onyxia's Lair", 269: "The Black Morass", 289: "Scholomance", 309: "Zul'Gurub", 329: "Stratholme",
    349: "Maraudon", 389: "Ragefire Chasm", 409: "Molten Core", 429: "Dire Maul", 469: "Blackwing Lair",
    509: "Ruins of Ahn'Qiraj", 531: "Temple of Ahn'Qiraj", 532: "Karazhan", 533: "Naxxramas",
    534: "Hyjal Summit", 540: "The Shattered Halls", 542: "The Blood Furnace", 543: "Hellfire Ramparts",
    544: "Magtheridon's Lair", 545: "The Steamvault", 546: "The Underbog", 547: "The Slave Pens",
    548: "Serpentshrine Cavern", 550: "The Eye", 552: "The Arcatraz", 553: "The Botanica", 554: "The Mechanar",
    555: "Shadow Labyrinth", 556: "Sethekk Halls", 557: "Mana-Tombs", 558: "Auchenai Crypts",
    560: "Old Hillsbrad Foothills", 564: "Black Temple", 565: "Gruul's Lair", 568: "Zul'Aman",
    574: "Utgarde Keep", 575: "Utgarde Pinnacle", 576: "The Nexus", 578: "The Oculus", 580: "Sunwell Plateau",
    585: "Magisters' Terrace", 595: "The Culling of Stratholme", 599: "Halls of Stone", 600: "Drak'Tharon Keep",
    601: "Azjol-Nerub", 602: "Halls of Lightning", 603: "Ulduar", 604: "Gundrak", 608: "The Violet Hold",
    615: "The Obsidian Sanctum", 616: "The Eye of Eternity", 619: "Ahn'kahet: The Old Kingdom",
    624: "Vault of Archavon", 631: "Icecrown Citadel", 632: "The Forge of Souls", 649: "Trial of the Crusader",
    650: "Trial of the Champion", 658: "Pit of Saron", 668: "Halls of Reflection", 724: "The Ruby Sanctum",
}

TOKEN = re.compile(r"\s*(?:'((?:[^'\\]|\\.|'')*)'|([^,'()]+))\s*([,)])")


def table(folder, name):
    cols, seen = [], 0
    with open(os.path.join(folder, name + ".sql"), encoding="utf8") as f:
        for line in f:
            if line.startswith("  `"):
                cols.append(line.split("`")[1])
            elif line.startswith("("):
                vals, pos = [], 1
                while True:
                    m = TOKEN.match(line, pos)
                    if m[1] is not None:
                        vals.append(re.sub(r"\\(.)", r"\1", m[1]).replace("''", "'"))
                    else:
                        vals.append(None if m[2] == "NULL" else float(m[2]) if re.search(r"[.e]", m[2]) else int(m[2]))
                    pos = m.end()
                    if m[3] == ")":
                        break
                if len(vals) != len(cols):
                    sys.exit("%s: nieznany układ kolumn" % name)
                seen += 1
                yield dict(zip(cols, vals))
    if not seen:
        sys.exit("%s: brak danych" % name)


def dbc(folder, name, fields):
    raw = open(os.path.join(folder, name + ".dbc"), "rb").read()
    magic, count, width, size, _ = struct.unpack("<4s4I", raw[:20])
    if magic != b"WDBC" or width != fields:
        sys.exit("%s.dbc: nieznany format" % name)
    for i in range(count):
        yield struct.unpack_from("<%di" % width, raw, 20 + i * size)


class Loot:
    """Szansa (0..100) na przynajmniej jedną sztukę przedmiotu z tabeli łupów."""

    def __init__(self, sql, items):
        self.items, self.tables = items, {}
        for name in ("gameobject", "creature", "skinning", "pickpocketing", "item", "reference"):
            rows = self.tables[name] = collections.defaultdict(list)
            for r in table(sql, name + "_loot_template"):
                rows[r["Entry"]].append(r)

    def get(self, name, entry, depth=0):
        miss, quest = collections.defaultdict(lambda: 1.0), True
        rows = self.tables[name].get(entry, ())
        groups = collections.defaultdict(list)
        for r in rows:
            groups[r["GroupId"]].append(r)
        for gid, group in groups.items():
            free = [r for r in group if not r["Chance"]]
            rest = max(0, 100 - sum(r["Chance"] for r in group)) / len(free) if gid and free else 0
            for r in group:
                if r["QuestRequired"]:
                    continue
                chance = min(1, (r["Chance"] or rest or (0 if gid else 100)) / 100)
                if r["Reference"]:
                    if depth < 3:
                        sub, sub_quest = self.get("reference", abs(r["Reference"]), depth + 1)
                        quest = quest and sub_quest
                        for item, c in sub.items():
                            miss[item] *= (1 - chance * c / 100) ** max(1, r["MaxCount"])
                else:
                    quest = False
                    miss[r["Item"]] *= 1 - chance
        return {i: 100 * (1 - m) for i, m in miss.items()}, bool(rows) and quest


# 3 znaki na punkt: x i y w 1/852 szerokości mapy; bez cudzysłowu i ukośnika
DIGITS = "".join(chr(c) for c in range(35, 127) if chr(c) != "\\")[:90]


def encode(points, gap):
    """Punkty (w % mapy) bliższe niż `gap` od już zapisanego są pomijane."""
    kept, grid = [], collections.defaultdict(list)
    for x, y in sorted(points):
        cx, cy = int(x / gap), int(y / gap)
        if any((x - a) ** 2 + (y - b) ** 2 < gap * gap for i in (-1, 0, 1) for j in (-1, 0, 1)
               for a, b in grid[cx + i, cy + j]):
            continue
        grid[cx, cy].append((x, y))
        kept.append((x, y))
    out = ""
    for x, y in kept:
        v = round(x * 8.52) * 853 + round(y * 8.52)
        out += DIGITS[v // 8100] + DIGITS[v // 90 % 90] + DIGITS[v % 90]
    return out


def lua(v):
    if isinstance(v, str):
        return '"%s"' % v.replace("\\", "\\\\").replace('"', '\\"')
    if isinstance(v, dict):
        return "{" + ",".join("%s=%s" % (k if isinstance(k, str) else "[%d]" % k, lua(x))
                              for k, x in v.items() if x not in (None, {}, [], "")) + "}"
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(map(lua, v)) + "}"
    return ("%.1f" % v).rstrip("0").rstrip(".") if isinstance(v, float) else str(v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sql", required=True)
    ap.add_argument("--dbc", required=True)
    ap.add_argument("--maps", required=True)
    args = ap.parse_args()

    # --- mapy stref z Data.lua
    text = open(fz.DATA, encoding="utf8").read()
    zones, by_area = {}, {}
    for wid, line in fz.rows(text, "A"):
        a, m = int(re.search(r"\ba=(\d+)", line)[1]), int(re.search(r"\bm=(\d+)", line)[1])
        r = re.search(r"\br=\{([^}]*)\}", line)
        if a and m in fz.WORLD and r:
            zones[wid] = tuple(float(v) for v in r[1].split(","))
            by_area[a] = wid
    parent = {r[0]: r[2] for r in dbc(args.dbc, "AreaTable", 36)}
    terrain = fz.Terrain(args.maps)

    def locate(m, x, y, z):
        zone = terrain.area(m, x, y)
        while parent.get(zone):
            zone = parent[zone]
        for city, (outside, inside) in fz.CITIES.items():
            if zone == outside and inside(z) and city in by_area and city != 1637:
                p = fz.project(zones[by_area[city]], x, y)
                if 0 <= p[0] <= 100 and 0 <= p[1] <= 100:
                    return by_area[city], p
        wid = by_area.get(zone)
        if not wid:
            return None, None
        p = fz.project(zones[wid], x, y)
        return (wid, p) if 0 <= p[0] <= 100 and 0 <= p[1] <= 100 else (None, None)

    # --- wymagania zamków
    locks = {}
    for r in dbc(args.dbc, "Lock", 33):
        for i in range(8):
            if r[1 + i] == 2 and r[9 + i] in LOCKTYPE and r[17 + i] <= 450:
                locks.setdefault(r[0], (LOCKTYPE[r[9 + i]], r[17 + i]))

    items = {t["entry"]: t for t in table(args.sql, "item_template")}
    loot = Loot(args.sql, items)
    used = set()

    def best(chances, low, count):
        """[przedmiot, szansa, ...] od najczęstszego"""
        top = sorted(((-round(c, 1), i) for i, c in chances.items() if c >= low and i in items))[:count]
        used.update(i for _, i in top)
        return [v for c, i in top for v in (i, float(min(100, -c)))]

    # --- obiekty: zioła, żyły, skrzynie i drzwi z zamkiem
    kinds = {}
    for t in table(args.sql, "gameobject_template"):
        lock = locks.get({3: t["Data0"], 0: t["Data1"]}.get(t["type"], 0))
        if not lock or (t["type"] == 0 and lock[0] != LOCK):
            continue
        chances, quest = loot.get("gameobject", t["Data1"]) if t["type"] == 3 else ({}, False)
        # zioła i żyły bez wymagań to zwykle rekwizyty zadań: liczą się tylko z surowcem
        if lock[0] != LOCK and not any(items[i]["class"] in (3, 7) and c >= 20 for i, c in chances.items() if i in items):
            continue
        kinds[t["entry"]] = (t["name"], lock[0], max(1, lock[1]), t["type"] == 0, quest, chances)

    objects = {}
    for g in table(args.sql, "gameobject"):
        k = kinds.get(g["id"])
        if k:
            o = objects.setdefault(k[:4], {"loot": collections.Counter(), "n": 0, "quest": k[4], "sp": []})
            o["n"] += 1
            o["loot"].update(k[5])
            o["sp"].append((g["map"], g["position_x"], g["position_y"], g["position_z"]))

    # --- lockboxy: przedmioty z zamkiem
    boxes = {i: max(1, locks[t["lockid"]][1]) for i, t in items.items()
             if locks.get(t["lockid"], (0,))[0] == LOCK}

    # --- moby: skórowanie i kieszenie
    faction = {r[0]: r for r in dbc(args.dbc, "FactionTemplate", 14)}

    def friendly(fid, player):
        """Czy frakcja moba jest przyjazna graczowi (1 = Przymierze, 2 = Horda)."""
        f = faction.get(fid)
        p = faction[player]
        if not f or p[1] in f[6:10]:
            return False
        return p[1] in f[10:14] or bool(f[4] & p[3]) or bool(f[3] & p[4])

    drops, mobs, entry = collections.defaultdict(list), {}, {}
    for t in table(args.sql, "creature_template"):
        lo, hi = t["minlevel"], t["maxlevel"]
        if t["lootid"]:
            for i, c in loot.get("creature", t["lootid"])[0].items():
                if i in boxes and c >= 0.05:
                    drops[i].append((lo, hi, t["entry"]))
        side = (1 if friendly(t["faction"], 1) else 0) + (2 if friendly(t["faction"], 2) else 0)
        if side == 3:
            continue
        flags = t["type_flags"]
        skill = 0
        if t["skinloot"] and not flags & 0x8000:
            skill = HERB if flags & 0x100 else MINING if flags & 0x200 else SKIN
        skin = loot.get("skinning", t["skinloot"])[0] if skill else {}
        pick = loot.get("pickpocketing", t["pickpocketloot"])[0] if t["pickpocketloot"] else {}
        pick = {i: c for i, c in pick.items() if i in boxes and c >= 0.5}
        if skill or pick:
            elite = 1 if t["rank"] in (1, 2, 3) else 0
            entry[t["entry"]] = (t["name"], skill, elite, side), lo, hi, skin, pick
    for c in table(args.sql, "creature"):
        for e in {c["id1"], c["id2"], c["id3"]} & entry.keys():
            key, lo, hi, skin, pick = entry[e]
            m = mobs.setdefault(key, {"lo": lo, "hi": hi, "skin": collections.Counter(), "pick": collections.Counter(), "n": 0, "sp": []})
            m["lo"], m["hi"] = min(m["lo"], lo), max(m["hi"], hi)
            m["n"] += 1
            m["skin"].update(skin)
            m["pick"].update(pick)
            m["sp"].append((c["map"], c["position_x"], c["position_y"], c["position_z"]))

    terrain.fetch(fz.cell(*s[:3]) for l in (objects, mobs) for o in l.values() for s in o["sp"] if s[0] in fz.WORLD)
    stats, spawned = collections.Counter(), set()

    def places(spawns, gap):
        pts, inst = collections.defaultdict(list), collections.Counter()
        for m, x, y, z in spawns:
            if m in INSTANCES:
                inst[m] += 1
            elif m in fz.WORLD:
                wid, p = locate(m, x, y, z)
                stats["punkty na mapach" if wid else "punkty bez strefy"] += 1
                if wid:
                    pts[wid].append(p)
        return ({w: encode(p, gap) for w, p in sorted(pts.items())}, {w: len(p) for w, p in sorted(pts.items())},
                dict(sorted(inst.items())))

    out_o, out_m = [], []
    for (name, kind, req, door), o in sorted(objects.items(), key=lambda x: (x[0][1], x[0][2], x[0][0])):
        p, _, x = places(o["sp"], 0.7)
        if p or x:
            avg = {i: c / o["n"] for i, c in o["loot"].items()}
            out_o.append({"n": name, "k": kind, "r": req, "d": 1 if door else None, "q": 1 if o["quest"] else None,
                          "w": 1 if name in RARE else None, "i": best(avg, 1, 8), "p": p, "x": x})
    for (name, skill, elite, side), m in sorted(mobs.items(), key=lambda x: (x[1]["lo"], x[0])):
        p, count, x = places(m["sp"], 1.6)
        if p or x:
            pick = {i: c / m["n"] for i, c in m["pick"].items()}
            spawned.update(i for i, c in pick.items() if c >= 0.5)
            out_m.append({"n": name, "l": m["lo"], "h": m["hi"], "s": skill or None, "e": elite or None,
                          "f": side or None, "i": best({i: c / m["n"] for i, c in m["skin"].items()}, 1, 6),
                          "j": best(pick, 0.5, 3), "c": count, "p": p, "x": x})

    fishing = set()
    for e, rows in loot.tables["reference"].items():
        if 11000 <= e < 11200:      # skrzynie wyławiane z wraków i ławic
            fishing.update(r["Item"] for r in rows if r["Item"] in boxes and not r["Reference"])
    out_b = []
    for i, req in sorted(boxes.items(), key=lambda x: (x[1], x[0])):
        levels = sorted((lo + hi) / 2 for lo, hi, _ in drops[i])
        if i not in spawned and i not in fishing and len(levels) < 5:
            continue                # rekwizyty zadań i przedmioty testowe
        n = len(levels)
        used.add(i)
        out_b.append({"i": i, "r": req, "l": int(levels[n // 20]) if n >= 5 else None,
                      "h": int(levels[n - 1 - n // 20]) if n >= 5 else None,
                      "f": 1 if i in fishing else None, "t": 1 if i in spawned else None,
                      "c": best(loot.get("item", i)[0], 4, 8)})

    # --- wytapianie: składniki
    smelt = {int(s) for s in re.findall(r"^\[(\d+)\]=\{p=10,", text, re.M)}
    out_s = {}
    for r in dbc(args.dbc, "Spell", 234):
        if r[0] in smelt:
            out_s[r[0]] = [v for k in range(8) if r[52 + k] > 0 for v in (r[52 + k], r[60 + k])]
            used.update(out_s[r[0]][::2])
    if set(out_s) != smelt or not all(out_s.values()):
        sys.exit("Spell.dbc: brak składników wytapiania")

    maps = sorted({m for e in out_o + out_m for m in e["x"]})
    lines = ["-- NavigatorRec — zbieranie, skórowanie i zamki (plik generowany, nie edytuj ręcznie)",
             "-- Źródła: AzerothCore db_world (GPLv2), DBC klienta 3.3.5a. Generator: tools/build_gather.py",
             "-- O: obiekty (k: 1 zioła, 2 żyły, 3 zamki; r: poziom; d: drzwi; q: zadanie; w: rzadkie)",
             "-- M: moby (l-h: poziomy; s: 1/2/4 zioła/żyły/skóry; e: elita; f: przyjazny; j: lockboxy z kieszeni)",
             "-- B: lockboxy (l-h: poziomy mobów, z których wypadają; f: z łowienia; t: z kieszeni; c: zawartość)",
             "-- i: przedmiot,szansa,...; p: punkty na mapie strefy (3 znaki na punkt); x: liczba w instancjach",
             "NavigatorRec_Gather = {", "DIGITS=%s," % lua(DIGITS),
             "X=%s," % lua({m: INSTANCES[m] for m in maps}), "S=%s," % lua(dict(sorted(out_s.items()))), "I={"]
    lines += ["[%d]={n=%s,q=%d}," % (i, lua(items[i]["name"]), items[i]["Quality"]) for i in sorted(used)]
    for name, rows in (("O", out_o), ("M", out_m), ("B", out_b)):
        lines += ["},", name + "={"] + [lua(r) + "," for r in rows]
    with open(OUT, "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(lines) + "\n},\n}\n")
    print("obiektów %d, mobów %d, lockboxów %d, przedmiotów %d" % (len(out_o), len(out_m), len(out_b), len(used)))
    print(dict(stats))


if __name__ == "__main__":
    main()
