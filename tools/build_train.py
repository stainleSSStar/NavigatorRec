#!/usr/bin/env python3
"""Tworzy NavigatorRec/TrainData.lua: progi profesji, Riding i wierzchowce od sprzedawców.

    python3 tools/build_train.py --sql <db_world AzerothCore> --dbc <pliki .dbc> --maps <cache kafli>

--sql   trainer(_spell), creature_default_trainer, creature(_template), npc_vendor,
        item_template, conditions, game_event(_creature)
--dbc   Spell, AreaTable, FactionTemplate, Faction, ItemExtendedCost (klient 3.3.5a)
--maps  katalog na kafle terenu; brakujące są dociągane (patrz fix_zones.py)
"""
import argparse
import collections
import os
import re
import sys

import fix_zones as fz
from build_gather import dbc, lua, table

OUT = os.path.join(os.path.dirname(fz.DATA), "TrainData.lua")

# klucz: (linia umiejętności, zaklęcia uczące rang 1-6)
SKILLS = {
    "alch": 171, "bs": 164, "ench": 333, "eng": 202, "insc": 773, "jc": 755, "lw": 165, "tail": 197,
    "herb": 182, "mine": 186, "skin": 393, "cook": 185, "fa": 129, "fish": 356,
}
RIDING = 762
RIDE = (33388, 33391, 34090, 34091)     # 75, 150, 225, 300
COLD = 54197
# AzerothCore ma w tych rangach inne poziomy postaci niż gra: zbieranie wymaga 10/25/40/55
# (nerf z 2008 r.), a rangi 350-450 rzemiosł poziomu 65.
LEVELS = {"mine": {5: 40, 6: 55}, "herb": {5: 40}, "bs": {6: 65}, "jc": {6: 65}}
# npc_mount_vendor: rasa kupuje od razu, inne rasy tej frakcji dopiero z Exalted u jej stolicy
RACIAL = {384: (1, 72), 1460: (1, 72), 2357: (1, 72), 4885: (1, 72), 1261: (4, 47), 3362: (2, 76),
          3685: (32, 81), 4730: (8, 69), 4731: (16, 68), 7952: (128, 530), 7955: (64, 54),
          16264: (512, 911), 17584: (1024, 930)}
# stoją dopiero po zadaniach (faza) albo po bitwie: znana jest tylko strefa
ZONES = {23489: 3520, 32294: 4197, 32296: 4197}
# frakcje spoza Data.lua; Hurlunk sprzedaje dopiero z Exalted u Netherwing
FACTIONS = {1015: "Netherwing", 1031: "Sha'tari Skyguard"}
NETHERWING = 23489
ALLIANCE, HORDE = 1101, 690
SEAL_VENDOR_RACE = 16                   # conditions: CONDITION_RACE


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sql", required=True)
    ap.add_argument("--dbc", required=True)
    ap.add_argument("--maps", required=True)
    args = ap.parse_args()

    # --- mapy stref z Data.lua (z piętrami: Dalaran nie ma prostokąta całej mapy)
    text = open(fz.DATA, encoding="utf8").read()
    rect = lambda s: tuple(float(v) for v in s.split(","))
    maps, by_area = {}, {}
    for wid, line in fz.rows(text, "A"):
        a, m = int(re.search(r"\ba=(\d+)", line)[1]), int(re.search(r"\bm=(\d+)", line)[1])
        if not a or m not in fz.WORLD:
            continue
        r = re.search(r"\br=\{([^}]*)\}", line)
        floors = re.search(r"\bf=\{(.*?\})\}", line)
        fl = {int(k): rect(v) for k, v in re.findall(r"\[(\d+)\]=\{([^}]*)\}", floors[1])} if floors else {}
        maps[wid] = (rect(r[1]) if r else None, fl)
        by_area[a] = wid
    parent = {r[0]: r[2] for r in dbc(args.dbc, "AreaTable", 36)}
    terrain = fz.Terrain(args.maps)

    def spot(wid, x, y):
        r, fl = maps[wid]
        for v, fr in [(0, r)] * bool(r) + sorted(fl.items()):
            px, py = fz.project(fr, x, y)
            if 0 <= px <= 100 and 0 <= py <= 100:
                return {"a": wid, "v": v, "x": float(px), "y": float(py)}

    def locate(m, x, y, z):
        zone = terrain.area(m, x, y)
        while parent.get(zone):
            zone = parent[zone]
        for city, (outside, inside) in fz.CITIES.items():
            if zone == outside and inside(z) and city in by_area:
                s = spot(by_area[city], x, y)
                if s:
                    return s
        return spot(by_area[zone], x, y) if zone in by_area else None

    # --- rangi: trener uczy czaru, który uczy umiejętności (efekty 44/118) do 75*ranga
    spells = {r[0]: r for r in dbc(args.dbc, "Spell", 234)}
    line_of = {v: k for k, v in SKILLS.items()}

    def rank_of(spell):
        r = spells.get(spell)
        targets = [spell] + [r[116 + k] for k in range(3) if r[71 + k] == 36] if r else []
        for t in targets:
            for k in range(3):
                if t in spells and spells[t][71 + k] == 118:
                    yield spells[t][110 + k], spells[t][80 + k] + 1, t

    ranks, teach = {}, collections.defaultdict(set)
    for t in table(args.sql, "trainer_spell"):
        s = t["SpellId"]
        if s in RIDE + (COLD,):
            key = ("ride", RIDE.index(s) + 1 if s != COLD else 5)
            val = {"s": s, "q": t["ReqSkillRank"], "l": t["ReqLevel"], "m": t["MoneyCost"]}
        else:
            hit = next(((a, b, c) for a, b, c in rank_of(s) if a in line_of), None)
            if not hit:
                continue
            key = (line_of[hit[0]], hit[1])
            val = {"s": hit[2], "q": t["ReqSkillRank"],
                   "l": LEVELS.get(line_of[hit[0]], {}).get(hit[1], t["ReqLevel"]), "m": t["MoneyCost"]}
        if ranks.setdefault(key, val) != val:
            sys.exit("trenerzy podają różne wymagania: %s %s %s" % (key, ranks[key], val))
        teach[key].add(t["TrainerId"])
    for key in SKILLS:
        if any((key, r) not in ranks for r in range(1, 7)):
            sys.exit("brak rangi: " + key)
        # rangi idą po kolei, więc następna nie jest dostępna wcześniej niż poprzednia
        for r in range(2, 7):
            ranks[(key, r)]["l"] = max(ranks[(key, r)]["l"], ranks[(key, r - 1)]["l"])

    npc_of = collections.defaultdict(set)
    for r in table(args.sql, "creature_default_trainer"):
        npc_of[r["TrainerId"]].add(r["CreatureId"])
    trainers = {k: {n for t in ids for n in npc_of[t]} for k, ids in teach.items()}

    # --- wierzchowce od sprzedawców
    items = {i["entry"]: i for i in table(args.sql, "item_template")}
    race_only = {}
    for c in table(args.sql, "conditions"):
        if c["SourceTypeOrReferenceId"] == 23 and c["ConditionTypeOrReference"] == SEAL_VENDOR_RACE:
            race_only[c["SourceGroup"], c["SourceEntry"]] = (c["ConditionValue1"], c["NegativeCondition"])
    costs = {r[0]: r for r in dbc(args.dbc, "ItemExtendedCost", 16)}
    sellers = collections.defaultdict(dict)

    def is_mount(i):
        return i["class"] == 15 and i["subclass"] == 5 and i["RequiredSkill"] == RIDING

    for v in table(args.sql, "npc_vendor"):
        i = items.get(v["item"])
        if i and is_mount(i):
            sellers[v["item"]][v["entry"]] = v["ExtendedCost"]

    # --- NPC: nazwa, strona i miejsce
    used = set().union(*trainers.values(), *sellers.values())
    faction = {r[0]: r for r in dbc(args.dbc, "FactionTemplate", 14)}

    def hostile(fid, player):
        f, p = faction.get(fid), faction[player]
        if not f or p[1] in f[10:14]:
            return False
        return p[1] in f[6:10] or bool(f[5] & p[3])

    # NPC tylko z wydarzeń: trenerzy pomijani, sprzedawcy z nazwą wydarzenia
    names = {e["eventEntry"]: e["description"] for e in table(args.sql, "game_event")}
    temporary = {g["guid"]: g["eventEntry"] for g in table(args.sql, "game_event_creature") if g["eventEntry"] > 0}
    spawns, always, event = collections.defaultdict(list), set(), {}
    for c in table(args.sql, "creature"):
        for e in {c["id1"], c["id2"], c["id3"]} & used:
            if c["guid"] in temporary:
                event[e] = temporary[c["guid"]]
            else:
                always.add(e)
            spawns[e].append((c["map"], c["position_x"], c["position_y"], c["position_z"]))
    terrain.fetch(fz.cell(*s[:3]) for l in spawns.values() for s in l if s[0] in fz.WORLD)
    npcs = {}
    for t in table(args.sql, "creature_template"):
        e = t["entry"]
        if e not in used or not (spawns[e] or e in ZONES):
            continue
        ev = event.get(e) if e not in always else None
        if ev and not any(e in s for s in sellers.values()):
            continue
        side = 3 if e == NETHERWING else (0 if hostile(t["faction"], 1) else 1) + (0 if hostile(t["faction"], 2) else 2)
        spots = {}
        for s in spawns[e]:
            p = s[0] in fz.WORLD and locate(*s)
            if p:
                spots.setdefault(p["a"], p)
        if e in ZONES:
            spots = {0: {"a": by_area[ZONES[e]]}}
        if spots and side:
            npcs[e] = {"n": t["name"], "w": ev and names[ev], "f": None if side == 3 else side, "sp": [spots[k] for k in sorted(spots)]}
    skipped = sorted(used - npcs.keys())

    lines = ["-- NavigatorRec — progi profesji, Riding i wierzchowce (plik generowany, nie edytuj ręcznie)",
             "-- Źródła: AzerothCore db_world + DBC 3.3.5a (GPLv2). Generator: tools/build_train.py",
             "-- R: rangi (s: zaklęcie, q: wymagany skill, l: poziom postaci, m: cena w miedziakach, t: trenerzy)",
             "-- V: wierzchowce (i: przedmiot, s: zaklęcie, q: Riding, l: poziom, m: cena, c: inne koszty,",
             "--    f: 1 Przymierze / 2 Horda, k: maska klas, r/o: rasa, która kupi / nie kupi, g: frakcja, h: reputacja,",
             "--    e: rasa kupująca bez reputacji, v: sprzedawcy)",
             "-- N: NPC (f: strona, w: tylko podczas wydarzenia, sp: miejsca)", "NavigatorRec_Train = {", "R={"]
    empty = []
    for name in list(SKILLS) + ["ride"]:
        out = []
        for r in range(1, 6 if name == "ride" else 7):
            row = dict(ranks[name, r], t=sorted(trainers[name, r] & npcs.keys()))
            if not any(npcs[n].get("f") != 2 for n in row["t"]) or not any(npcs[n].get("f") != 1 for n in row["t"]):
                empty.append((name, r))
            out.append(row)
        lines.append("%s=%s," % (name, lua(out)))
    lines += ["},", "V={"]
    facs, need = set(), set()
    count = 0
    for i in sorted(sellers, key=lambda i: (items[i]["RequiredSkillRank"], items[i]["RequiredLevel"], items[i]["name"], i)):
        it, who = items[i], sorted(n for n in sellers[i] if n in npcs)
        if not who:
            continue
        mask = it["AllowableRace"]
        side = 1 if mask == ALLIANCE else 2 if mask == HORDE else None
        if not side and it["FlagsExtra"] & 3 in (1, 2):
            side = 2 if it["FlagsExtra"] & 3 == 1 else 1
        if not side:
            sides = {npcs[n].get("f") for n in who}
            side = sides.pop() if len(sides) == 1 else None
        row = {"i": i, "s": it["spellid_2"] or None, "q": it["RequiredSkillRank"], "l": it["RequiredLevel"],
               "m": it["BuyPrice"] or None, "f": side,
               "k": it["AllowableClass"] if it["AllowableClass"] in (2, 32) else None}
        only = next((race_only[n, i] for n in who if (n, i) in race_only), None)
        if only:
            row["o" if only[1] else "r"] = only[0]
        if it["RequiredReputationFaction"]:
            row["g"], row["h"] = it["RequiredReputationFaction"], it["RequiredReputationRank"]
        elif who[0] == NETHERWING:
            row["g"], row["h"] = 1015, 7
        elif who[0] in RACIAL:
            row["e"], row["g"], row["h"] = RACIAL[who[0]] + (7,)
        ext = {sellers[i][n] for n in who}
        if len(ext) != 1:
            sys.exit("różne koszty u sprzedawców: %d" % i)
        ext = ext.pop()
        if ext:
            c = costs[ext]
            pay = [[c[4 + k], c[9 + k]] for k in range(5) if c[4 + k]]
            need.update(p[0] for p in pay)
            row["c"] = {"i": pay, "h": c[1] or None, "p": c[2] or None}
        facs.add(row.get("g"))
        need.add(i)
        lines.append(lua(dict(row, v=who)) + ",")
        count += 1
    lines += ["},", "I={"]
    lines += ["[%d]={n=%s,q=%d}," % (i, lua(items[i]["name"]), items[i]["Quality"]) for i in sorted(need)]
    lines += ["},", "N={"]
    lines += ["[%d]=%s," % (n, lua(v)) for n, v in sorted(npcs.items())]
    known = {int(k) for k in re.findall(r"^\[(\d+)\]", text[slice(*fz.section(text, "F"))], re.M)}
    lines += ["},", "F=%s," % lua({f: FACTIONS[f] for f in sorted(facs - known - {None})}), "}"]
    with open(OUT, "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("rang %d, wierzchowców %d, NPC %d, bez miejsca %d: %s" % (len(ranks), count, len(npcs), len(skipped), skipped))
    print("rangi bez trenera jednej ze stron:", empty, "frakcje spoza Data.lua:", lines[-2])


if __name__ == "__main__":
    main()
