#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
NavigatorRec — generator bazy danych (Data.lua) dla World of Warcraft 3.3.5a.

Baza powstaje z publicznych źródeł, bez korzystania z cudzych addonów:

  * TrinityCore TDB 335 (world DB, GPLv2) — przedmioty, sprzedawcy, trenerzy,
    loot, questy, spawny NPC i obiektów
  * DBC 3.3.5a z AzerothCore (GPLv2)        — AreaTable, Spell, SkillLineAbility,
    ItemExtendedCost, Faction, FactionTemplate, Map, SkillLine
  * WorldMapArea.dbc / DungeonMap.dbc       — pełne prostokąty map i pięter instancji
    (pliki binarne klienta 3.3.5a; w repozytorium EonsDBC nie zadeklarowano licencji,
    traktowane jako dane faktyczne klienta)

Użycie:
  python3 build_db.py --tdb <TDB_full_world_335.sql> --dbc <katalog z *_dbc.sql> \
                      --dbc-bin <katalog z WorldMapArea.dbc i DungeonMap.dbc> \
                      --out <NavigatorRec/Data.lua> [--arl <katalog ARL>] [--cache .cache]

--arl jest opcjonalny i służy WYŁĄCZNIE do walidacji (porównanie stref,
współrzędnych, zbiorów receptur i progów z bazą Ackis Recipe List).
Dane z ARL nie trafiają do wyniku.

Układ współrzędnych mapy (zgodny z klientem 3.3.5a):
  poziomo  X% = (lewa - position_y) / (lewa - prawa) * 100
  pionowo  Y% = (gora - position_x)  / (gora - dol)    * 100
gdzie „lewa” to największa wartość position_y (zachód), a „góra” to największa
wartość position_x (północ).
"""
import argparse
import math
import os
import pickle
import re
import struct
import sys
import time
from collections import Counter, defaultdict

# ---------------------------------------------------------------------------
# Stałe
# ---------------------------------------------------------------------------

# skill line ID -> klucz profesji (kolejność = kolejność w interfejsie)
PROFESSIONS = {
    171: "Alchemy",
    164: "Blacksmithing",
    185: "Cooking",
    333: "Enchanting",
    202: "Engineering",
    129: "FirstAid",
    773: "Inscription",
    755: "Jewelcrafting",
    165: "Leatherworking",
    186: "Mining",
    197: "Tailoring",
    250: "Runeforging",
}
PROF_INDEX = {sid: i + 1 for i, sid in enumerate(PROFESSIONS)}

# zaklęcia-profesje (używane w interfejsie jako ikony kategorii)
PROF_SPELLS = {
    171: 51304, 164: 51300, 185: 51296, 333: 51313, 202: 51306, 129: 45542,
    773: 45363, 755: 51311, 165: 51302, 186: 32606, 197: 51309, 250: 53428,
}

# kolumny pobierane z TDB (nazwy z CREATE TABLE)
TDB_TABLES = {
    "item_template": [
        "entry", "class", "subclass", "name", "Quality", "BuyCount", "BuyPrice",
        "ItemLevel", "RequiredLevel", "RequiredSkill", "RequiredSkillRank",
        "RequiredReputationFaction", "RequiredReputationRank",
        "spellid_1", "spelltrigger_1", "spellid_2", "spelltrigger_2",
        "spellid_3", "spelltrigger_3", "spellid_4", "spelltrigger_4",
        "spellid_5", "spelltrigger_5",
    ],
    "creature": ["guid", "id", "map", "position_x", "position_y", "position_z"],
    "creature_template": ["entry", "name", "subname", "faction", "lootid", "type", "rank"],
    "gameobject": ["guid", "id", "map", "position_x", "position_y", "position_z"],
    "gameobject_template": ["entry", "type", "name", "Data1"],
    "npc_vendor": ["entry", "item", "ExtendedCost"],
    "game_event_npc_vendor": ["eventEntry", "guid", "item", "ExtendedCost"],
    "game_event": ["eventEntry", "description"],
    "trainer_spell": ["TrainerId", "SpellId", "MoneyCost", "ReqSkillLine", "ReqSkillRank", "ReqLevel"],
    "creature_default_trainer": ["CreatureId", "TrainerId"],
    "skill_discovery_template": ["spellId", "reqSpell", "reqSkillValue", "chance"],
    "creature_loot_template": ["Entry", "Item", "Reference", "Chance", "GroupId"],
    "gameobject_loot_template": ["Entry", "Item", "Reference", "Chance", "GroupId"],
    "reference_loot_template": ["Entry", "Item", "Reference", "Chance", "GroupId"],
    "item_loot_template": ["Entry", "Item", "Reference", "Chance", "GroupId"],
    "fishing_loot_template": ["Entry", "Item", "Reference", "Chance", "GroupId"],
    "quest_template": [
        "ID", "QuestLevel", "RewardSpell", "RewardItem1", "RewardItem2",
        "RewardItem3", "RewardItem4", "RewardChoiceItemID1", "RewardChoiceItemID2",
        "RewardChoiceItemID3", "RewardChoiceItemID4", "RewardChoiceItemID5",
        "RewardChoiceItemID6", "LogTitle",
    ],
    "creature_queststarter": ["id", "quest"],
}
TDB_STR_COLS = {
    "item_template": {"name"},
    "creature_template": {"name", "subname"},
    "gameobject_template": {"name"},
    "game_event": {"description"},
    "quest_template": {"LogTitle"},
}

# efekty zaklęć oznaczające „wytwórz przedmiot” / „nałóż ulepszenie”
SPELL_EFFECT_CREATE_ITEM = 24
SPELL_EFFECT_ENCHANT_ITEM = 53
SPELL_EFFECT_CREATE_ITEM_2 = 157
# Receptury z okna rzemiosła bez stałego wytworu (badania, rozbijanie kryształów,
# gniazda na nadgarstki/rękawice) — filtr "musi mieć efekt" by je pominął.
EXTRA_RECIPES = {55628, 55641, 60893, 61177, 61288, 69412}
# Zaklęcia, które filtr przepuszcza, a które recepturami nie są
# (10846 = ranga profesji First Aid ucząca się z książki;
#  57231 = „Death Knight Glyph 25", nieużywany wpis Blizzarda, który tworzy Glyph
#  of Aimed Shot, choć prawdziwa receptura to 56994; nikt go nie uczy).
NOT_RECIPES = {10846, 57231}

CRAFT_EFFECTS = (SPELL_EFFECT_CREATE_ITEM, SPELL_EFFECT_ENCHANT_ITEM, SPELL_EFFECT_CREATE_ITEM_2)

# typy instancji (Map.dbc, pole InstanceType)
INSTANCE_DUNGEON, INSTANCE_RAID = 1, 2

# maksymalna liczba źródeł dropu zapisywana dla jednej receptury
# (światowe dropy potrafią mieć kilkaset mobów; reszta jest liczona w polu „dn”)
MAX_DROPS = 12

# maksymalna liczba stref (nie-kontynentów), w których zapisujemy pin dla jednego
# punktu. Prostokąty stref w WorldMapArea nakładają się, więc jeden spawn potrafi
# leżeć w kilku z nich; porównanie z ARL pokazało, że cztery najlepsze kandydatury
# pokrywają 100% znanych przypadków (trzy — 99,8%).
MAX_ZONE_CANDS = 4

# Reguła „szczegółowości”: prostokąt co najmniej SPECIFIC_AREA_RATIO razy mniejszy
# od największego kandydata, z punktem leżącym co najmniej SPECIFIC_DEPTH procent
# od jego krawędzi, traktujemy jako bardziej szczegółową lokalizację (miasto
# w strefie, dzielnica w mieście) i wybieramy go przed resztą. Pozostałe
# kandydatury sortujemy wg głębokości punktu w prostokącie.
# Porównanie z ARL (633 NPC): 95,6% trafień na pierwszym miejscu wobec 87,7% dla
# samej głębokości i 81,7% dla „najmniejszego prostokąta”; wynik jest stabilny dla
# SPECIFIC_AREA_RATIO 0,08–0,15 i SPECIFIC_DEPTH 3–5.
SPECIFIC_AREA_RATIO = 0.10
SPECIFIC_DEPTH = 5.0

# Stolice: wśród obszarów mających prostokąt mapy dokładnie osiem ma bit 0x200000
# w AreaTable.Flags i są to stolice (Stormwind, Ironforge, Darnassus, Orgrimmar,
# Thunder Bluff, Undercity, Silvermoon, Exodar). Punkt leżący co najmniej
# CAPITAL_DEPTH procent od krawędzi prostokąta stolicy też uznajemy za
# „szczegółowy”, nawet gdy prostokąt stolicy nie jest 10 razy mniejszy od strefy
# (Stormwind ma 25% powierzchni Elwynn). Porównanie z ARL: 95,6% -> 96,7%.
CAPITAL_FLAG = 0x200000
CAPITAL_DEPTH = 10.0

# ---------------------------------------------------------------------------
# Parsowanie SQL
# ---------------------------------------------------------------------------


def _make_res(q):
    esc = re.escape(q)
    tuple_re = re.compile(r"\(((?:[^()%s\\]|%s(?:[^%s\\]|\\.)*%s|\\.)*)\)" % (esc, esc, esc, esc))
    value_re = re.compile(r"(?:%s((?:[^%s\\]|\\.)*)%s|([^,]+))(?:,|$)" % (esc, esc, esc))
    return tuple_re, value_re


# TDB używa cudzysłowów pojedynczych, pliki DBC z AzerothCore — podwójnych
RES = {q: _make_res(q) for q in ("'", '"')}
# tokeny do śledzenia, czy wiersz kończy się wewnątrz łańcucha (znak ucieczki albo cudzysłów)
TOKEN_RE = {q: re.compile(r"\\.|" + re.escape(q)) for q in ("'", '"')}
ESC_RE = re.compile(r"\\(.)")
ESC_MAP = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", "b": "\b", "Z": "\x1a",
           "\\": "\\", "'": "'", '"': '"'}


def scan_state(line, quote, state):
    """Zwraca stan 'czy jesteśmy w łańcuchu' po dopisaniu linii (obsługuje znaki ucieczki)."""
    if state or "\\" in line or line.count(quote) % 2 == 1:
        for m in TOKEN_RE[quote].finditer(line):
            if m.group(0) == quote:
                state = not state
    return state


def unescape(s):
    if "\\" not in s:
        return s
    return ESC_RE.sub(lambda m: ESC_MAP.get(m.group(1), m.group(1)), s)


def iter_tuples(body, quote="'"):
    """Zwraca listy wartości (stringi bez cudzysłowów, liczby jako tekst) dla każdego rekordu."""
    tuple_re, value_re = RES[quote]
    for m in tuple_re.finditer(body):
        vals = []
        for vm in value_re.finditer(m.group(1)):
            a, b = vm.group(1), vm.group(2)
            vals.append(unescape(a) if a is not None else b.strip())
        yield vals


def read_schema(path):
    schemas, cur = {}, None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("CREATE TABLE `"):
                cur = re.match(r"CREATE TABLE `(\w+)`", line).group(1)
                schemas[cur] = []
            elif cur is not None:
                if line.startswith(")"):
                    cur = None
                else:
                    m = re.match(r"\s*`(\w+)`", line)
                    if m:
                        schemas[cur].append(m.group(1))
    return schemas


def iter_sql_inserts(path, tables=None, quote="'"):
    """Yield (tabela, nazwy_kolumn_lub_None, wartości) dla każdego rekordu INSERT.

    Instrukcja może ciągnąć się przez kilka linii (łańcuch znaków z nowymi liniami,
    kończący się średnikiem), więc granicę wyznaczamy śledząc cudzysłowy.
    """
    with open(path, encoding="utf-8", errors="replace") as f:
        pending = None
        in_str = False
        for line in f:
            if pending is not None:
                pending += line
                in_str = scan_state(line, quote, in_str)
                if not (line.rstrip().endswith(";") and not in_str):
                    continue
                line, pending = pending, None
            if not line.startswith("INSERT INTO `"):
                continue
            m = re.match(r"INSERT INTO `(\w+)`", line)
            table = m.group(1)
            if tables is not None and table not in tables:
                continue
            in_str = scan_state(line, quote, False)
            if not (line.rstrip().endswith(";") and not in_str):
                pending = line
                continue
            i = line.find(" VALUES ")
            if i < 0:
                continue
            head = line[:i]
            cols = None
            if head.rstrip().endswith(")"):
                cstart = head.index("(")
                cend = head.rindex(")")
                cols = [c.strip().strip("`") for c in head[cstart + 1:cend].split(",")]
            body = line[i + 8:].rstrip()
            if body.endswith(";"):
                body = body[:-1]
            for vals in iter_tuples(body, quote):
                yield table, cols, vals


def cached(cache_dir, key, fn):
    os.makedirs(cache_dir, exist_ok=True)
    p = os.path.join(cache_dir, key + ".pkl")
    if os.path.exists(p):
        with open(p, "rb") as f:
            return pickle.load(f)
    t0 = time.time()
    data = fn()
    with open(p, "wb") as f:
        pickle.dump(data, f, protocol=pickle.HIGHEST_PROTOCOL)
    print("  [cache] %s: %.1fs" % (key, time.time() - t0))
    return data


def num(v):
    if v is None or v == "NULL" or v == "":
        return 0
    try:
        return int(v)
    except ValueError:
        try:
            return float(v)
        except ValueError:
            return 0


# ---------------------------------------------------------------------------
# Wczytywanie TDB
# ---------------------------------------------------------------------------


def load_tdb(path, cache_dir):
    def _load():
        schemas = read_schema(path)
        missing = [t for t in TDB_TABLES if t not in schemas]
        if missing:
            print("  UWAGA: brak tabel w TDB:", missing)
        idx = {t: {c: i for i, c in enumerate(schemas[t])} for t in TDB_TABLES if t in schemas}
        out = {t: [] for t in idx}
        for table, _cols, vals in iter_sql_inserts(path, set(idx)):
            ids = idx[table]
            row = []
            for c in TDB_TABLES[table]:
                if c not in ids or ids[c] >= len(vals):
                    row.append(None)
                    continue
                v = vals[ids[c]]
                if v is None or v == "NULL":
                    row.append(None)
                elif c in TDB_STR_COLS.get(table, ()):
                    row.append(v)
                else:
                    row.append(num(v))
            out[table].append(tuple(row))
        return out
    return cached(cache_dir, "tdb_v3_" + str(os.path.getsize(path)), _load)


# ---------------------------------------------------------------------------
# Wczytywanie DBC
# ---------------------------------------------------------------------------


class BinaryDBC(object):
    """Minimalny czytnik binarnych plików DBC (format WDBC)."""

    def __init__(self, path):
        with open(path, "rb") as f:
            data = f.read()
        magic, n, nf, rs, sbs = struct.unpack("<4sIIII", data[:20])
        if magic != b"WDBC":
            raise SystemExit("%s: nie jest plikiem WDBC (%r)" % (path, magic))
        self.path, self.n, self.nf, self.rs = path, n, nf, rs
        self._raw = data[20:20 + n * rs]
        self._strings = data[20 + n * rs:]

    def ints(self, i):
        return struct.unpack("<%dI" % self.nf, self._raw[i * self.rs:(i + 1) * self.rs])

    def floats(self, i):
        return struct.unpack("<%df" % self.nf, self._raw[i * self.rs:(i + 1) * self.rs])

    def string(self, offset):
        if not offset or offset >= len(self._strings):
            return ""
        end = self._strings.index(b"\0", offset)
        return self._strings[offset:end].decode("utf-8", "replace")


def load_dbc(dbc_dir, cache_dir, dbc_bin=None):
    def _load():
        d = {}
        # --- AreaTable: ID, MapID, rodzic, ..., flagi (indeks 4), nazwa enUS (indeks 11) ---
        areas = {}
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "areatable_dbc.sql"), quote='"'):
            areas[num(v[0])] = (v[11], num(v[2]), num(v[1]), num(v[4]))
        if dbc_bin and os.path.exists(os.path.join(dbc_bin, "AreaTable.dbc")):
            at = BinaryDBC(os.path.join(dbc_bin, "AreaTable.dbc"))
            for i in range(at.n):
                r = at.ints(i)
                areas.setdefault(r[0], (at.string(r[11]), r[2], r[1], r[4]))
        d["areas"] = areas

        # --- WorldMapArea: ID, MapID, AreaID, nazwa pliku, left, right, top, bottom,
        #     displayMapID, defaultDungeonFloor, parentWorldMapAreaID ---
        wma = {}
        if dbc_bin and os.path.exists(os.path.join(dbc_bin, "WorldMapArea.dbc")):
            w = BinaryDBC(os.path.join(dbc_bin, "WorldMapArea.dbc"))
            for i in range(w.n):
                ID, MapID, AreaID, nameoff, l, r, t, b, dmap, ddf, parent = struct.unpack(
                    "<IIIIffffiii", w._raw[i * w.rs:(i + 1) * w.rs])
                wma[ID] = (MapID, AreaID, w.string(nameoff), l, r, t, b, dmap, ddf, parent)
            d["wma_source"] = "binarny WorldMapArea.dbc (%d wierszy)" % len(wma)
        else:
            for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "worldmaparea_dbc.sql"), quote='"'):
                wma[num(v[0])] = (num(v[1]), num(v[2]), v[3], float(v[4]), float(v[5]),
                                  float(v[6]), float(v[7]), num(v[8]), num(v[9]), num(v[10]))
            d["wma_source"] = "worldmaparea_dbc.sql (%d wierszy)" % len(wma)
        d["wma"] = wma

        # --- DungeonMap: ID, MapID, FloorIndex, MinX, MaxX, MinY, MaxY, flagi ---
        dm = []
        if dbc_bin and os.path.exists(os.path.join(dbc_bin, "DungeonMap.dbc")):
            t = BinaryDBC(os.path.join(dbc_bin, "DungeonMap.dbc"))
            for i in range(t.n):
                iv, fv = t.ints(i), t.floats(i)
                dm.append((iv[0], iv[1], iv[2], fv[3], fv[4], fv[5], fv[6], iv[7]))
            d["dm_source"] = "binarny DungeonMap.dbc (%d wierszy)" % len(dm)
        else:
            d["dm_source"] = "brak DungeonMap.dbc — instancje bez prostokątów pięter"
        d["dungeonmap"] = dm

        # --- SkillLineAbility (13 kolumn) ---
        sla = []
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "skilllineability_dbc.sql"), quote='"'):
            sla.append(tuple(num(x) for x in v[:13]))
        d["sla"] = sla

        # --- Spell: ID, Effect_1..3, EffectItemType_1..3, EffectMiscValue_1..3, Name_Lang_enUS ---
        spells = {}
        ci = None
        for _t, cols, v in iter_sql_inserts(os.path.join(dbc_dir, "spell_dbc.sql"), quote='"'):
            if cols is None:
                continue
            if ci is None:
                ci = {c: i for i, c in enumerate(cols)}
                for need in ("ID", "Effect_1", "Effect_2", "Effect_3", "EffectItemType_1",
                             "EffectItemType_2", "EffectItemType_3", "EffectMiscValue_1",
                             "EffectMiscValue_2", "EffectMiscValue_3", "Name_Lang_enUS"):
                    if need not in ci:
                        raise SystemExit("spell_dbc: brak kolumny " + need)
            spells[num(v[ci["ID"]])] = (
                v[ci["Name_Lang_enUS"]],
                (num(v[ci["Effect_1"]]), num(v[ci["Effect_2"]]), num(v[ci["Effect_3"]])),
                (num(v[ci["EffectItemType_1"]]), num(v[ci["EffectItemType_2"]]), num(v[ci["EffectItemType_3"]])),
                (num(v[ci["EffectMiscValue_1"]]), num(v[ci["EffectMiscValue_2"]]), num(v[ci["EffectMiscValue_3"]])),
            )
        d["spells"] = spells

        # --- ItemExtendedCost: ID, honor, arena, item1..5, count1..5 ---
        costs = {}
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "itemextendedcost_dbc.sql"), quote='"'):
            items = [(num(v[3 + i]), num(v[8 + i])) for i in range(5) if num(v[3 + i])]
            costs[num(v[0])] = (items, num(v[1]), num(v[2]))
        d["costs"] = costs

        # --- Faction: ID, ReputationIndex, ParentFactionID, ..., nazwa ---
        factions = {}
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "faction_dbc.sql"), quote='"'):
            name_idx = next(i for i, x in enumerate(v) if not re.match(r"^-?[\d.]+$", x))
            factions[num(v[0])] = (v[name_idx], num(v[1]), num(v[2]))
        d["factions"] = factions

        # --- FactionTemplate: ID, faction ---
        ft = {}
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "factiontemplate_dbc.sql"), quote='"'):
            ft[num(v[0])] = num(v[1])
        d["factiontemplates"] = ft

        # --- Map: ID, katalog, InstanceType, ..., nazwa enUS (indeks 5) ---
        maps = {}
        for _t, _c, v in iter_sql_inserts(os.path.join(dbc_dir, "map_dbc.sql"), quote='"'):
            maps[num(v[0])] = (num(v[2]), v[5], v[1])
        d["maps"] = maps
        return d

    key = "dbc_v4_%d" % os.path.getsize(os.path.join(dbc_dir, "spell_dbc.sql"))
    if dbc_bin:
        for name in ("WorldMapArea.dbc", "DungeonMap.dbc"):
            p = os.path.join(dbc_bin, name)
            if os.path.exists(p):
                key += "_%d" % os.path.getsize(p)
    return cached(cache_dir, key, _load)


# ---------------------------------------------------------------------------
# Pomocnicze
# ---------------------------------------------------------------------------


def clamp(v, lo=0.0, hi=100.0):
    return lo if v < lo else hi if v > hi else v


def norm_name(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())


def lua_str(s):
    if s is None:
        return "nil"
    s = str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r")
    return '"' + s + '"'


def fmt(v, nd=1):
    """Formatuje liczbę do postaci Lua (bez zbędnych zer)."""
    if isinstance(v, int):
        return str(v)
    r = round(float(v), nd)
    if r == int(r):
        return str(int(r))
    return ("%.*f" % (nd, r)).rstrip("0").rstrip(".")


def to_map(rect, X, Y):
    """Przelicza pozycję w świecie (position_x, position_y) na procenty mapy.

    rect = (lewa, prawa, gora, dol), gdzie:
      lewa  = największa wartość position_y (zachodnia krawędź mapy)
      prawa = najmniejsza wartość position_y
      gora  = największa wartość position_x (północna krawędź mapy)
      dol   = najmniejsza wartość position_x
    """
    l, r, t, b = rect
    return (l - Y) / (l - r) * 100.0, (t - X) / (t - b) * 100.0


def rect_valid(rect):
    return rect and rect[0] != rect[1] and rect[2] != rect[3]


# ---------------------------------------------------------------------------
# Walidacja: odczyt ARL (tylko do porównania)
# ---------------------------------------------------------------------------

ARL_NPC_RE = re.compile(
    r'(?:AddVendor\(|AddMob\(|addLookupList\(DB,\s*)(\d+),\s*L\["([^"]*)"\],\s*'
    r'BZ\["([^"]*)"\],\s*([-\d.]+),\s*([-\d.]+)')
ARL_RECIPE_RE = re.compile(
    r"AddRecipe\((\d+),\s*(\d+),\s*(nil|\d+),\s*Q\.\w+,\s*V\.\w+,\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)")
ARL_WRAP_RE = re.compile(r"addon:AddRecipe\(spell_id, skill_level, item_id, quality,\s*(\d+)")


def load_arl(arl_dir, spell_line):
    """Zwraca (npcs, recipes). spell_line: spell -> skill line (z SkillLineAbility)."""
    npcs, recipes = {}, {}
    db = os.path.join(arl_dir, "Database")
    for fn in sorted(os.listdir(db)):
        if not fn.endswith(".lua"):
            continue
        with open(os.path.join(db, fn), encoding="utf-8", errors="replace") as f:
            txt = f.read()
        wm = ARL_WRAP_RE.search(txt)
        prof = spell_line.get(int(wm.group(1))) if wm else None
        for line in txt.splitlines():
            m = ARL_NPC_RE.search(line)
            if m:
                npcs[int(m.group(1))] = (m.group(3), float(m.group(4)), float(m.group(5)), m.group(2))
                continue
            m = ARL_RECIPE_RE.search(line)
            if m:
                sid = int(m.group(1))
                recipes[sid] = {
                    "prof": prof,
                    "skill": int(m.group(2)),
                    "item": None if m.group(3) == "nil" else int(m.group(3)),
                    "opt": int(m.group(4)), "med": int(m.group(5)),
                    "easy": int(m.group(6)), "triv": int(m.group(7)),
                }
    return npcs, recipes


# ---------------------------------------------------------------------------
# Budowa modelu
# ---------------------------------------------------------------------------


class Builder(object):
    def __init__(self, tdb, dbc, arl=None):
        self.tdb = tdb
        self.dbc = dbc
        self.arl_npcs, self.arl_recipes = arl if arl else ({}, {})
        self.areas = dbc["areas"]
        self.wma = dbc["wma"]
        self.spells = dbc["spells"]
        self.maps = dbc["maps"]
        self.stats = Counter()
        self.diag = []

        self._build_areas()
        self._build_floor_z()

        # spawny
        self.creature_spawns = defaultdict(list)   # id -> [(map, x, y, z)]
        self.guid_to_creature = {}
        for guid, cid, mapid, x, y, z in tdb["creature"]:
            self.creature_spawns[cid].append((mapid, x, y, z))
            self.guid_to_creature[guid] = cid
        self.go_spawns = defaultdict(list)
        for guid, gid, mapid, x, y, z in tdb["gameobject"]:
            self.go_spawns[gid].append((mapid, x, y, z))

    # -- obszary i prostokąty ---------------------------------------------

    def _build_areas(self):
        """Buduje model obszarów: prostokąt WMA + prostokąty pięter (DungeonMap)."""
        dm_by_map = defaultdict(list)
        dm_by_id = {}
        for row in self.dbc.get("dungeonmap", ()):
            dmid, mapid, floor, minx, maxx, miny, maxy, flags = row
            # MinX/MaxX ograniczają position_y (poziomo), MinY/MaxY — position_x (pionowo)
            rect = (maxx, minx, maxy, miny)
            if not rect_valid(rect):
                continue
            dm_by_map[mapid].append((floor, dmid, rect))
            dm_by_id[dmid] = (mapid, floor)

        self.area_info = {}
        for wid, w in self.wma.items():
            mapid, areaid, fname, l, r, t, b, dmap, ddf, parent = w
            itype = self.maps.get(mapid, (0, "", ""))[0]
            rect = (l, r, t, b) if rect_valid((l, r, t, b)) else None
            info = {
                "id": wid, "map": mapid, "area": areaid, "file": fname,
                "name": self.areas.get(areaid, (fname, 0, 0, 0))[0] if areaid else fname,
                "rect": rect, "floors": {}, "default_floor": 0,
                "instance": itype, "parent": parent, "continent": (areaid == 0),
                "capital": bool(self.areas.get(areaid, (None, 0, 0, 0))[3] & CAPITAL_FLAG)
                if areaid else False,
            }
            # piętra: dla obszarów z defaultDungeonFloor > 0 (np. Dalaran) oraz dla instancji
            floors = {}
            if ddf > 0 and ddf in dm_by_id and dm_by_id[ddf][0] == mapid:
                floors = {fl: rect for fl, _id, rect in dm_by_map.get(mapid, ())}
                info["default_floor"] = dm_by_id[ddf][1]
            elif itype in (INSTANCE_DUNGEON, INSTANCE_RAID):
                floors = {fl: rect for fl, _id, rect in dm_by_map.get(mapid, ())}
            if floors:
                info["floors"] = floors
            self.area_info[wid] = info

        self.wma_by_map = defaultdict(list)
        for wid, info in self.area_info.items():
            if info["rect"] or info["floors"]:
                self.wma_by_map[info["map"]].append(wid)
        self.area_by_file = {}
        for wid, info in self.area_info.items():
            if info["file"]:
                self.area_by_file.setdefault(info["file"].lower(), []).append(wid)

    def area_chain(self, aid):
        out, seen = [], set()
        while aid and aid not in seen:
            seen.add(aid)
            out.append(aid)
            a = self.areas.get(aid)
            aid = a[1] if a else 0
        return out

    def _build_floor_z(self):
        """Zakresy wysokości (Z) pięter, wyznaczone ze spawnów leżących wewnątrz
        dokładnie jednego prostokąta piętra. Służą do rozstrzygania spawnów, które
        leżą w kilku nakładających się prostokątach (np. Dalaran: miasto i Podziemia)."""
        self.floor_z = defaultdict(dict)   # wid -> piętro -> (min, max, mediana)
        by_map = defaultdict(list)
        for row in self.tdb["creature"]:
            by_map[row[2]].append((row[3], row[4], row[5]))
        for row in self.tdb["gameobject"]:
            by_map[row[2]].append((row[3], row[4], row[5]))
        for wid, info in self.area_info.items():
            if len(info["floors"]) < 2:
                continue
            zs = defaultdict(list)
            for X, Y, Z in by_map.get(info["map"], ()):
                inside = [fl for fl, r in info["floors"].items()
                          if 0.0 <= to_map(r, X, Y)[0] <= 100.0 and 0.0 <= to_map(r, X, Y)[1] <= 100.0]
                if len(inside) == 1:
                    zs[inside[0]].append(Z)
            for fl, vals in zs.items():
                vals.sort()
                self.floor_z[wid][fl] = (vals[0], vals[-1], vals[len(vals) // 2])

    def _pick_floor(self, wid, inside, Z):
        """Wybiera piętro dla spawnu leżącego w kilku prostokątach.

        Zwraca (piętro, niepewne). Preferowane jest piętro, którego zakres Z
        (z jednoznacznych spawnów) zawiera wysokość spawnu; przy remisie wygrywa
        najbliższa mediana, a gdy nic nie pasuje — największy prostokąt.
        """
        zr = self.floor_z.get(wid, {})
        cands = [fl for fl, _r in inside if fl in zr and zr[fl][0] <= Z <= zr[fl][1]]
        if cands:
            fl = min(cands, key=lambda f: (abs(zr[f][2] - Z), f))
            return fl, len(cands) > 1
        return max(inside, key=lambda fr: abs((fr[1][0] - fr[1][1]) * (fr[1][2] - fr[1][3])))[0], True

    def area_size(self, wid):
        info = self.area_info[wid]
        sizes = []
        if info["rect"]:
            r = info["rect"]
            sizes.append(abs((r[0] - r[1]) * (r[2] - r[3])))
        for r in info["floors"].values():
            sizes.append(abs((r[0] - r[1]) * (r[2] - r[3])))
        return min(sizes) if sizes else float("inf")

    @staticmethod
    def _depth(px, py):
        """Jak głęboko punkt leży w prostokącie mapy: 0 = na krawędzi, 50 = w środku."""
        return min(px, 100.0 - px, py, 100.0 - py)

    def resolve_spots(self, mapid, X, Y, Z=0.0):
        """Zwraca listę (wmaID, wariant, x%, y%, główny, niepewny, przybliżony, głębokość)
        dla map zawierających punkt.

        wariant 0 = prostokąt WorldMapArea, wariant > 0 = piętro z DungeonMap.
        Każda mapa, której prostokąt zawiera punkt, dostaje własny (poprawny dla niej)
        punkt — dzięki temu pin jest prawidłowy niezależnie od tego, którą mapę
        ogląda gracz.

        Ranking stref (porównanie z ARL na 633 NPC):
          1. „Szczegółowe” prostokąty — co najmniej SPECIFIC_AREA_RATIO razy mniejsze
             od największego kandydata, z punktem co najmniej SPECIFIC_DEPTH procent
             od krawędzi, albo prostokąt stolicy z punktem co najmniej CAPITAL_DEPTH
             procent od krawędzi — wybieramy najpierw, od najmniejszego. Tak
             rozpoznajemy miasto leżące w strefie (Stormwind w Elwynn, Darnassus
             w Teldrassilu).
          2. Pozostałe sortujemy wg głębokości punktu w prostokącie (najdalej od
             krawędzi), przy remisie mniejszy prostokąt.
        Prostokąty stref w WorldMapArea nakładają się, więc dawna reguła
        „najmniejszy prostokąt” częściej wskazywała złą strefę (81,7% trafień,
        sama głębokość 87,7%, reguła szczegółowości 95,6%, ze stolicami 96,7%).
        Zostawiamy maksymalnie MAX_ZONE_CANDS stref: pierwsza jest główna (p=1),
        pozostałe dostają z=1 („strefa przybliżona”). z=1 dostaje też punkt leżący
        tuż poza prostokątem strefy (pin jest wtedy przycięty do krawędzi).
        „Niepewny” (u=1) oznacza, że spawn leżał w kilku nakładających się
        prostokątach pięter i piętro wybrano heurystycznie.
        """
        zones = []       # (głębokość, rozmiar, wid, wariant, px, py, niepewny, w środku)
        continents = []  # (rozmiar, wid, wariant, px, py)
        for wid in self.wma_by_map.get(mapid, ()):
            info = self.area_info[wid]
            rect = info["rect"]
            if rect:
                px, py = to_map(rect, X, Y)
                size = abs((rect[0] - rect[1]) * (rect[2] - rect[3]))
                inside = 0.0 <= px <= 100.0 and 0.0 <= py <= 100.0
                if info["continent"]:
                    if -1.0 <= px <= 101.0 and -1.0 <= py <= 101.0:
                        continents.append((size, wid, 0, clamp(px), clamp(py)))
                elif info["instance"]:
                    if inside:
                        zones.append((self._depth(px, py), size, wid, 0, px, py, False, True))
                elif -1.0 <= px <= 101.0 and -1.0 <= py <= 101.0:
                    cpx, cpy = clamp(px), clamp(py)
                    zones.append((self._depth(cpx, cpy), size, wid, 0, cpx, cpy, False, inside))
            if info["floors"]:
                inside = []
                for fl, frect in info["floors"].items():
                    px, py = to_map(frect, X, Y)
                    if 0.0 <= px <= 100.0 and 0.0 <= py <= 100.0:
                        inside.append((fl, frect, px, py))
                if len(inside) == 1:
                    fl, frect, px, py = inside[0]
                    zones.append((self._depth(px, py),
                                  abs((frect[0] - frect[1]) * (frect[2] - frect[3])),
                                  wid, fl, px, py, False, True))
                elif len(inside) > 1:
                    fl, uncertain = self._pick_floor(wid, [(f, r) for f, r, _x, _y in inside], Z)
                    for f, frect, px, py in inside:
                        if f == fl:
                            zones.append((self._depth(px, py),
                                          abs((frect[0] - frect[1]) * (frect[2] - frect[3])),
                                          wid, fl, px, py, uncertain, True))
                            break

        if zones:
            amax = max(z[1] for z in zones)

            def rank_key(z):
                depth, size, wid, var = z[0], z[1], z[2], z[3]
                specific = size <= SPECIFIC_AREA_RATIO * amax and depth >= SPECIFIC_DEPTH
                if not specific and depth >= CAPITAL_DEPTH:
                    specific = self.area_info[wid].get("capital", False)
                if specific:
                    return (0, size, wid, var)          # szczegółowy: od najmniejszego
                return (1, -depth, size, wid, var)       # reszta: od najgłębszego

            zones.sort(key=rank_key)
        # W obszarze z piętrami wariant 0 to prostokąt całej instancji
        # (WorldMapArea), a nie alternatywna strefa. Jeśli ten sam obszar ma punkt
        # na konkretnym piętrze, główny zostaje punkt piętra, a wariant 0 jest
        # tylko przybliżeniem (z=1) — inaczej gracz dostawałby „strefę
        # przybliżoną” na dokładnym piętrze albo główny punkt z widoku całej
        # instancji zamiast z piętra, na którym NPC naprawdę stoi.
        floor_idx = {}
        for i, z in enumerate(zones):
            if z[3] > 0:
                floor_idx.setdefault(z[2], i)
        if floor_idx and zones and zones[0][3] == 0 and zones[0][2] in floor_idx:
            j = floor_idx[zones[0][2]]
            zones = [zones[j]] + zones[:j] + zones[j + 1:]

        spots = []
        for i, (depth, _size, wid, var, px, py, unc, inside) in enumerate(zones[:MAX_ZONE_CANDS]):
            if var > 0:
                # punkt na piętrze jest dokładny dla swojej mapy: z=1 tylko wtedy,
                # gdy leży na granicy prostokąta (w praktyce nie zdarza się,
                # bo do stref trafiają wyłącznie wnętrza)
                alt = not inside
            elif wid in floor_idx:
                # widok całej instancji przy istniejącym punkcie piętra: przybliżony
                alt = True
            else:
                alt = (i > 0) or not inside
            spots.append((wid, var, px, py, i == 0, unc, alt, depth))
        for (_size, wid, var, px, py) in continents:
            spots.append((wid, var, px, py, False, False, False, 0.0))
        return spots

    def entity_spots(self, spawns):
        """Zwraca {(wmaID, wariant): (x, y, główny, niepewny, przybliżony, głębokość)}
        — po jednym punkcie na mapę."""
        out = {}
        for mapid, X, Y, Z in spawns:
            for wid, var, px, py, primary, unc, alt, depth in self.resolve_spots(mapid, X, Y, Z):
                key = (wid, var)
                prev = out.get(key)
                if prev is None:
                    out[key] = (px, py, primary, unc, alt, depth)
                elif primary and not prev[2]:
                    out[key] = (px, py, True, unc, alt, depth)
        return out

    # -- receptury ---------------------------------------------------------

    def build(self):
        tdb, dbc = self.tdb, self.dbc

        # 1) spell -> profesja (SkillLineAbility); linia 776 = Runeforging
        spell_skill = {}
        for row in dbc["sla"]:
            skillline, spell, minrank = row[1], row[2], row[7]
            if skillline in PROFESSIONS or skillline == 776:
                sl = 250 if skillline == 776 else skillline
                prev = spell_skill.get(spell)
                if prev is None or minrank > prev[1]:
                    spell_skill[spell] = (sl, minrank, row[10], row[11])
        self.spell_skill = spell_skill

        # 2) spell -> wytwarzany przedmiot / nakładane ulepszenie
        spell_crafted, spell_enchant = {}, {}
        effect_hist = Counter()
        for sid, (sname, effects, itemtypes, miscs) in self.spells.items():
            for eff, it, mv in zip(effects, itemtypes, miscs):
                if eff not in CRAFT_EFFECTS:
                    continue
                if it:
                    effect_hist[eff] += 1
                    spell_crafted.setdefault(sid, it)
                elif eff == SPELL_EFFECT_ENCHANT_ITEM and mv:
                    spell_enchant.setdefault(sid, mv)
        self.diag.append("efekty wytwarzania z EffectItemType: %s" % dict(effect_hist))

        # 3) przedmioty
        items = {}
        for row in tdb["item_template"]:
            (entry, cls, sub, name, quality, buycount, buyprice, ilvl, reqlevel,
             reqskill, reqrank, repfac, reprank) = row[:13]
            teach = []
            for k in range(5):
                sid, trig = row[13 + 2 * k], row[14 + 2 * k]
                if sid and trig == 6:
                    teach.append(sid)
            items[entry] = {
                "class": cls, "subclass": sub, "name": name, "quality": quality,
                "price": buyprice, "reqskill": reqskill, "reqrank": reqrank,
                "repfac": repfac, "reprank": reprank, "teach": teach,
            }

        # 4) odkrycia
        discovery = {}
        for spellid, reqspell, reqval, chance in tdb["skill_discovery_template"]:
            discovery[spellid] = (reqspell, reqval, chance)

        # 5) przedmioty uczące receptur
        item_teach = defaultdict(list)   # spell -> [item]
        for entry, it in items.items():
            if it["class"] != 9:
                continue
            for sid in it["teach"]:
                if sid in spell_skill:
                    item_teach[sid].append(entry)

        # 6) zbiór receptur
        recipes = {}
        for sid, (skillline, minrank, trivial_high, trivial_low) in spell_skill.items():
            crafted = spell_crafted.get(sid, 0)
            # Receptura musi mieć efekt: wytwarzany przedmiot, nakładane ulepszenie,
            # przedmiot uczący albo odkrycie. Samo „bycie zaklęciem w linii
            # umiejętności” nie wystarcza — inaczej do bazy trafia zaklęcie samej
            # profesji (np. 53428 = Runeforging, bez żadnego efektu).
            if sid in NOT_RECIPES:
                continue
            if not (crafted or sid in spell_enchant or sid in item_teach
                    or sid in discovery or sid in EXTRA_RECIPES):
                continue
            recipes[sid] = {"prof": skillline, "crafted": crafted,
                            "enchant": spell_enchant.get(sid, 0), "minrank": minrank,
                            "items": sorted(item_teach.get(sid, [])),
                            "v": [], "t": [], "d": [], "q": [], "x": None}

        # trenerzy: receptury spoza SkillLineAbility (zabezpieczenie)
        trainer_rows = tdb["trainer_spell"]
        for tid, sid, cost, reqline, reqrank, reqlevel in trainer_rows:
            if sid in recipes or reqline not in PROFESSIONS:
                continue
            if spell_crafted.get(sid) or sid in spell_enchant or sid in discovery:
                recipes[sid] = {"prof": reqline, "crafted": spell_crafted.get(sid, 0),
                                "enchant": spell_enchant.get(sid, 0), "minrank": reqrank,
                                "items": [], "v": [], "t": [], "d": [], "q": [], "x": None}

        # 7) wymagany poziom umiejętności + progi trudności
        trainer_by_spell = defaultdict(list)
        for tid, sid, cost, reqline, reqrank, reqlevel in trainer_rows:
            trainer_by_spell[sid].append((tid, cost, reqline, reqrank, reqlevel))

        rank_stats = Counter()
        for sid, r in recipes.items():
            prof = r["prof"]
            rank = None
            tr = trainer_by_spell.get(sid)
            if rank is None:
                v = max((x[3] for x in tr), default=0) if tr else 0
                if v > 0:
                    rank = v
                    rank_stats["trener"] += 1
            if rank is None and r["items"]:
                rr = [items[i]["reqrank"] for i in r["items"]
                      if items[i]["reqskill"] == prof and items[i]["reqrank"] > 0]
                if rr:
                    rank = max(rr)
                    rank_stats["przedmiot uczący"] += 1
            if rank is None and sid in discovery and discovery[sid][1] > 0:
                rank = discovery[sid][1]
                rank_stats["odkrycie"] += 1
            if rank is None:
                cr = items.get(r["crafted"])
                if cr and cr["reqskill"] == prof and cr["reqrank"] > 0:
                    rank = cr["reqrank"]
                    rank_stats["przedmiot wytwarzany"] += 1
            if rank is None and r["minrank"] > 1:
                rank = r["minrank"]
                rank_stats["SkillLineAbility"] += 1
            r["skill"] = rank or 0

            sk = spell_skill.get(sid)
            r["yellow"] = sk[3] if sk else 0
            r["gray"] = sk[2] if sk else 0
            r["green"] = (r["yellow"] + r["gray"]) // 2 if (r["yellow"] or r["gray"]) else 0
        self.diag.append("źródło wymaganego poziomu: %s" % dict(rank_stats))

        # 8) sprzedawcy
        npcs = {}   # id -> rekord
        recipe_items = set()
        for sid, r in recipes.items():
            recipe_items.update(r["items"])

        def npc_record(nid):
            rec = npcs.get(nid)
            if rec is None:
                rec = npcs[nid] = {"v": [], "t": [], "spots": {}, "quests": []}
            return rec

        item_to_recipes = defaultdict(list)
        for sid, r in recipes.items():
            for item in r["items"]:
                item_to_recipes[item].append(sid)

        used_costs = set()
        for entry, item, cost in tdb["npc_vendor"]:
            if item not in recipe_items:
                continue
            rec = npc_record(entry)
            if not any(e["i"] == item and e["c"] == cost and e["e"] == 0 for e in rec["v"]):
                rec["v"].append({"i": item, "c": cost, "e": 0})
            if cost:
                used_costs.add(cost)
            for sid in item_to_recipes.get(item, ()):
                if entry not in recipes[sid]["v"]:
                    recipes[sid]["v"].append(entry)

        for event, guid, item, cost in tdb["game_event_npc_vendor"]:
            if item not in recipe_items:
                continue
            cid = self.guid_to_creature.get(guid)
            if not cid:
                continue
            rec = npc_record(cid)
            if not any(e["i"] == item and e["c"] == cost and e["e"] == event for e in rec["v"]):
                rec["v"].append({"i": item, "c": cost, "e": event})
            if cost:
                used_costs.add(cost)
            for sid in item_to_recipes.get(item, ()):
                if cid not in recipes[sid]["v"]:
                    recipes[sid]["v"].append(cid)

        # 9) trenerzy
        default_trainer = {cid: tid for cid, tid in tdb["creature_default_trainer"]}
        trainer_creatures = defaultdict(set)
        for cid, tid in default_trainer.items():
            trainer_creatures[tid].add(cid)
        self_stats = Counter()
        for tid, sid, cost, reqline, reqrank, reqlevel in trainer_rows:
            if sid not in recipes:
                continue
            cids = set(trainer_creatures.get(tid, ()))
            if not cids and tid in self.creature_spawns:
                cids = {tid}
                self_stats["self"] += 1
            for cid in sorted(cids):
                rec = npc_record(cid)
                if not any(e["s"] == sid for e in rec["t"]):
                    rec["t"].append({"s": sid, "m": cost, "r": reqrank, "l": reqlevel})
                if cid not in recipes[sid]["t"]:
                    recipes[sid]["t"].append(cid)
            if not cids:
                self_stats["unresolved"] += 1
        self.diag.append("trenerzy: %s" % dict(self_stats))

        # 10) questy
        quests = {}
        starters = defaultdict(list)   # quest -> [creature]
        for cid, qid in tdb["creature_queststarter"]:
            starters[qid].append(cid)
        for row in tdb["quest_template"]:
            qid, level, rewardspell = row[0], row[1], row[2]
            rewards = [x for x in row[3:13] if x]
            if not rewards and rewardspell not in recipes:
                continue
            hit = False
            for item in rewards:
                for sid in item_to_recipes.get(item, ()):
                    if qid not in recipes[sid]["q"]:
                        recipes[sid]["q"].append(qid)
                        hit = True
            if rewardspell in recipes and qid not in recipes[rewardspell]["q"]:
                recipes[rewardspell]["q"].append(qid)
                hit = True
            if hit:
                quests[qid] = {"name": row[13], "level": level,
                               "giver": starters.get(qid, [0])[0]}
                for cid in starters.get(qid, []):
                    npc_record(cid)["quests"].append(qid)

        # 11) loot
        loot_tables = {
            "creature": defaultdict(list),
            "gameobject": defaultdict(list),
            "reference": defaultdict(list),
            "item": defaultdict(list),
            "fishing": defaultdict(list),
        }
        for key, tname in (("creature", "creature_loot_template"),
                           ("gameobject", "gameobject_loot_template"),
                           ("reference", "reference_loot_template"),
                           ("item", "item_loot_template"),
                           ("fishing", "fishing_loot_template")):
            for entry, item, ref, chance, group in tdb.get(tname, []):
                loot_tables[key][entry].append((item, ref, chance, group))

        def expand(kind, entry, depth=0, mult=1.0):
            """Rozwija tabelę łupów (wraz z referencjami) do listy (przedmiot, szansa).

            W tym TDB wiersze referencji mają często jednocześnie Item i Reference
            (zwykle równe sobie), więc referencja ma pierwszeństwo przed przedmiotem.
            """
            out = []
            for item, ref, chance, group in loot_tables[kind].get(entry, ()):
                if ref and depth < 3:
                    sub = mult * (chance / 100.0 if chance else 1.0)
                    if group:
                        sub = 0.0          # szansa nieznana (grupa łupów)
                    out.extend(expand("reference", ref, depth + 1, sub))
                    if item and item != ref and item in loot_tables["reference"]:
                        out.extend(expand("reference", item, depth + 1, sub))
                elif item:
                    out.append((item, (chance * mult) if group == 0 else 0.0))
            return out

        lootid_creatures = defaultdict(list)
        for row in tdb["creature_template"]:
            if row[4]:
                lootid_creatures[row[4]].append(row[0])
        goloot_objects = defaultdict(list)
        for row in tdb["gameobject_template"]:
            if row[1] in (3, 25) and row[3]:
                goloot_objects[row[3]].append(row[0])

        mobs, gos = {}, {}

        def add_drop(sids, kind, eid, chance):
            for sid in sids:
                r = recipes[sid]
                for d in r["d"]:
                    if d["k"] == kind and d["n"] == eid:
                        if chance and not d["h"]:
                            d["h"] = round(chance, 2)
                        break
                else:
                    r["d"].append({"k": kind, "n": eid, "h": round(chance, 2) if chance else 0})

        container_items = set()
        for kind in ("creature", "gameobject", "item", "fishing"):
            for entry in loot_tables[kind]:
                for item, chance in expand(kind, entry):
                    sids = item_to_recipes.get(item)
                    if not sids:
                        continue
                    if kind == "creature":
                        for cid in lootid_creatures.get(entry, ()):
                            add_drop(sids, 1, cid, chance)
                            mobs.setdefault(cid, {})
                    elif kind == "gameobject":
                        for gid in goloot_objects.get(entry, ()):
                            add_drop(sids, 2, gid, chance)
                            gos.setdefault(gid, {})
                    elif kind == "item":
                        add_drop(sids, 3, entry, chance)
                        container_items.add(entry)
                    elif kind == "fishing":
                        add_drop(sids, 4, entry, chance)

        # ograniczenie liczby źródeł dropu (światowe dropy mają ich setki)
        for sid, r in recipes.items():
            drops = r["d"]
            r["dn"] = len(drops)
            if len(drops) > MAX_DROPS:
                drops.sort(key=lambda x: (-x["h"], x["k"], x["n"]))
                r["d"] = drops[:MAX_DROPS]
        used_mobs, used_gos = set(), set()
        for r in recipes.values():
            for d in r["d"]:
                if d["k"] == 1:
                    used_mobs.add(d["n"])
                elif d["k"] == 2:
                    used_gos.add(d["n"])
        mobs = {k: v for k, v in mobs.items() if k in used_mobs}
        gos = {k: v for k, v in gos.items() if k in used_gos}

        # 12) odkrycia
        for sid, r in recipes.items():
            if sid in discovery:
                reqspell, reqval, chance = discovery[sid]
                r["x"] = {"r": reqspell, "s": reqval, "h": round(chance, 2)}

        # receptury nabywane wraz z nauką profesji (SkillLineAbility.AcquireMethod == 1)
        acq = {}
        for row in dbc["sla"]:
            if row[1] in PROFESSIONS or row[1] == 776:
                acq[row[2]] = row[9]
        for sid, r in recipes.items():
            r["basic"] = 1 if (acq.get(sid) == 1 and not (r["v"] or r["t"] or r["d"] or r["q"] or r["x"])) else 0
        self.diag.append("receptury nabywane z profesją: %d"
                         % sum(1 for r in recipes.values() if r["basic"]))

        # 13) nazwy, frakcje, spawny NPC
        ctemplate = {row[0]: row for row in tdb["creature_template"]}
        ft = dbc["factiontemplates"]
        factions = dbc["factions"]
        used_factions = set()
        for nid, rec in npcs.items():
            t = ctemplate.get(nid)
            rec["name"] = t[1] if t else "?"
            rec["subname"] = (t[2] or "") if t else ""
            rec["faction"] = ""
            rec["faction_id"] = 0
            if t:
                fid = ft.get(t[3], 0)
                fac = factions.get(fid)
                if fac and fac[1] >= 0:
                    rec["faction"] = fac[0]
                    rec["faction_id"] = fid
                    used_factions.add(fid)
            rec["spots"] = self.entity_spots(self.creature_spawns.get(nid, []))
            # mapy, na których stoi NPC (przydatne, gdy nie ma prostokąta mapy)
            rec["maps"] = sorted(set(s[0] for s in self.creature_spawns.get(nid, [])))

        gtemplate = {row[0]: row for row in tdb["gameobject_template"]}
        for kind, table, spawns in ((1, mobs, self.creature_spawns), (2, gos, self.go_spawns)):
            for eid, rec in table.items():
                if kind == 1:
                    t = ctemplate.get(eid)
                    rec["name"] = t[1] if t else "?"
                else:
                    t = gtemplate.get(eid)
                    rec["name"] = t[2] if t else "?"
                spots = self.entity_spots(spawns.get(eid, []))
                best = {}
                for (wid, _var), val in spots.items():
                    cur = best.get(wid)
                    if cur is None or (val[2] and not cur[2]) or (val[2] == cur[2] and val[5] > cur[5]):
                        best[wid] = val
                wids = sorted(best,
                              key=lambda w: (self.area_info[w]["continent"],
                                             not best[w][2],
                                             -best[w][5],
                                             self.area_size(w)))
                rec["areas"] = [w for w in wids if not self.area_info[w]["continent"]][:4]

        # 14) obszary do zapisu
        area_out = {}
        for wid, info in self.area_info.items():
            if not (info["rect"] or info["floors"]):
                continue
            area_out[wid] = info

        for item in sorted(recipe_items):
            it = items.get(item)
            if it and it["repfac"]:
                used_factions.add(it["repfac"])

        self.recipes, self.npcs, self.quests = recipes, npcs, quests
        self.mobs, self.gos = mobs, gos
        self.items = items
        self.area_out = area_out
        self.used_costs = used_costs
        self.recipe_items = recipe_items
        self.container_items = container_items
        self.used_factions = used_factions

    # -- walidacja ---------------------------------------------------------

    def check_integrity(self):
        """Twarde kontrole spójności modelu.

        Zwraca listę naruszeń; budowa kończy się kodem 1, jeśli lista nie jest
        pusta (dzięki temu błędne dane nie trafiają do Data.lua po cichu).
        """
        problems = []
        recipes, npcs, quests = self.recipes, self.npcs, self.quests

        for sid, r in recipes.items():
            if r["prof"] not in PROFESSIONS:
                problems.append("receptura %d: nieznana profesja %s" % (sid, r["prof"]))
            if not (r["crafted"] or r["enchant"] or r["items"] or r["x"]):
                problems.append("receptura %d: brak efektu (przedmiot, ulepszenie, "
                                "przedmiot uczący albo odkrycie)" % sid)
            for item in r["items"]:
                if item not in self.items:
                    problems.append("receptura %d: przedmiot uczący %d nie istnieje"
                                    % (sid, item))
            if r["crafted"] and r["crafted"] not in self.items:
                problems.append("receptura %d: wytwarzany przedmiot %d nie istnieje"
                                % (sid, r["crafted"]))
            for nid in list(r["v"]) + list(r["t"]):
                if nid not in npcs:
                    problems.append("receptura %d: NPC %d nie istnieje" % (sid, nid))
            for qid in r["q"]:
                if qid not in quests:
                    problems.append("receptura %d: quest %d nie istnieje" % (sid, qid))

        for nid, rec in npcs.items():
            spots = rec["spots"]
            if not spots:
                continue
            if not any(v[2] for v in spots.values()):
                problems.append("NPC %d: brak punktu głównego" % nid)
            for (wid, var), val in spots.items():
                px, py, prim, unc, alt = val[0], val[1], val[2], val[3], val[4]
                area = self.area_out.get(wid)
                if area is None:
                    problems.append("NPC %d: obszar %d nie istnieje" % (nid, wid))
                    continue
                if not (0.0 <= px <= 100.0 and 0.0 <= py <= 100.0):
                    problems.append("NPC %d: współrzędne poza mapą (%s, %s)"
                                    % (nid, px, py))
                if prim and alt:
                    problems.append("NPC %d: punkt główny oznaczony jako "
                                    "przybliżona strefa" % nid)
                if prim and area["continent"]:
                    problems.append("NPC %d: punkt główny na kontynencie" % nid)

        for qid, q in quests.items():
            giver = q.get("giver")
            if giver and giver not in npcs:
                problems.append("quest %d: NPC %d nie istnieje" % (qid, giver))

        return problems

    def validate(self):
        recipes, npcs = self.recipes, self.npcs
        print("\n== Podsumowanie ==")
        per_prof = Counter(r["prof"] for r in recipes.values())
        for sid, key in PROFESSIONS.items():
            print("  %-15s %5d receptur" % (key, per_prof.get(sid, 0)))
        print("  razem: %d receptur, %d NPC, %d mobów, %d obiektów, %d questów, %d obszarów"
              % (len(recipes), len(npcs), len(self.mobs), len(self.gos), len(self.quests),
                 len(self.area_out)))
        src = Counter()
        for r in recipes.values():
            src["vendor"] += bool(r["v"])
            src["trener"] += bool(r["t"])
            src["drop"] += bool(r["d"])
            src["quest"] += bool(r["q"])
            src["odkrycie"] += bool(r["x"])
            src["z profesją"] += bool(r.get("basic"))
            if not (r["v"] or r["t"] or r["d"] or r["q"] or r["x"] or r.get("basic")):
                src["bez źródła"] += 1
        print("  receptury ze źródłem:", dict(src))
        no_spot = [nid for nid, rec in npcs.items() if not rec["spots"]]
        print("  NPC bez punktu na mapie: %d" % len(no_spot))
        for nid in no_spot[:25]:
            sp = self.creature_spawns.get(nid, [])
            print("     %-7d %-34s mapa=%s" % (nid, npcs[nid]["name"][:34],
                                               sorted(set(s[0] for s in sp))))
        n_prim = sum(1 for rec in npcs.values() for v in rec["spots"].values() if v[2])
        n_alt = sum(1 for rec in npcs.values() for v in rec["spots"].values() if v[4])
        n_unc = sum(1 for rec in npcs.values() for v in rec["spots"].values() if v[3])
        print("  punkty NPC: główne %d, przybliżona strefa (z=1) %d, niepewne piętro (u=1) %d"
              % (n_prim, n_alt, n_unc))
        floors = sum(1 for a in self.area_out.values() if a["floors"])
        print("  obszary z piętrami (DungeonMap): %d, z prostokątem WMA: %d"
              % (floors, sum(1 for a in self.area_out.values() if a["rect"])))

        if self.arl_npcs:
            print("\n== Walidacja z ARL (oracle) ==")

            def compare(spots, zone, ax, ay):
                """Zwraca (status, punkt, strefa) dla porównania z ARL.

                status: 'ok'          — strefa i współrzędne zgodne
                        'wsp'         — strefa zgodna, współrzędne różne
                        'strefa'      — brak naszej strefy o nazwie ARL, ale któryś
                                        punkt pasuje współrzędnymi
                        'niezgodne'   — ani strefa, ani współrzędne
                """
                hit = None
                for (wid, var), val in spots.items():
                    if norm_name(self.area_out[wid]["name"]) == norm_name(zone):
                        hit = (wid, var, val[0], val[1])
                        break
                if hit is not None:
                    wid, var, px, py = hit
                    if math.hypot(px - ax, py - ay) <= 3.0:
                        return "ok", (px, py), self.area_out[wid]["name"]
                    return "wsp", (px, py), self.area_out[wid]["name"]
                best = min(((math.hypot(v[0] - ax, v[1] - ay), wid, v[0], v[1])
                            for (wid, _var), v in spots.items()), default=None)
                if best and best[0] <= 3.0:
                    return "strefa", (best[2], best[3]), self.area_out[best[1]]["name"]
                if best:
                    return "niezgodne", (best[2], best[3]), self.area_out[best[1]]["name"]
                return "niezgodne", (0.0, 0.0), "?"

            for label, getter in (
                    ("NPC (vendorzy/trenerzy)",
                     lambda nid: npcs[nid]["spots"] if nid in npcs else None),
                    ("moby", lambda nid: self.entity_spots(self.creature_spawns[nid])
                     if nid in self.creature_spawns and nid not in npcs else None)):
                stats = Counter()
                samples = []
                for nid, (zone, ax, ay, aname) in self.arl_npcs.items():
                    spots = getter(nid)
                    if not spots:
                        continue
                    status, (px, py), zname = compare(spots, zone, ax, ay)
                    stats[status] += 1
                    if status != "ok" and len(samples) < 12:
                        samples.append((nid, aname, status, "ARL %s (%.1f, %.1f)" % (zone, ax, ay),
                                        "my %s (%.1f, %.1f)" % (zname, px, py)))
                total = sum(stats.values())
                print("  %s: porównane %d | zgodne: %d (%.1f%%) | strefa zgodna, współrzędne nie: %d"
                      " | współrzędne zgodne, inna strefa: %d | niezgodne: %d"
                      % (label, total, stats["ok"], 100.0 * stats["ok"] / max(1, total),
                         stats["wsp"], stats["strefa"], stats["niezgodne"]))
                for s in samples:
                    print("     ", s)

            mine = defaultdict(set)
            for sid, r in recipes.items():
                mine[r["prof"]].add(sid)
            theirs = defaultdict(set)
            for sid, rec in self.arl_recipes.items():
                if rec["prof"]:
                    theirs[rec["prof"]].add(sid)
            print("  receptury (moje / ARL / wspólne):")
            for sid, key in PROFESSIONS.items():
                a, b = mine.get(sid, set()), theirs.get(sid, set())
                print("    %-15s %4d / %4d / %4d   tylko u mnie: %d, tylko w ARL: %d"
                      % (key, len(a), len(b), len(a & b), len(a - b), len(b - a)))

            # wymagany poziom
            exact = known = 0
            for sid, rec in self.arl_recipes.items():
                r = recipes.get(sid)
                if not r or not r["skill"]:
                    continue
                known += 1
                exact += r["skill"] == rec["skill"]
            print("  wymagany poziom: znany dla %d receptur, zgodny z ARL: %d (%.1f%%)"
                  % (known, exact, 100.0 * exact / max(1, known)))

            # progi trudności
            n = ok_m = ok_t = ok_e = 0
            for sid, rec in self.arl_recipes.items():
                r = recipes.get(sid)
                if not r or not (r["yellow"] or r["gray"]):
                    continue
                n += 1
                ok_m += r["yellow"] == rec["med"]
                ok_t += r["gray"] == rec["triv"]
                ok_e += r["green"] == rec["easy"]
            print("  progi trudności: %d receptur | żółty zgodny: %d | szary zgodny: %d | zielony zgodny: %d"
                  % (n, ok_m, ok_t, ok_e))

    # -- zapis -------------------------------------------------------------

    def emit(self, out_path):
        L = []
        w = L.append
        w("-- NavigatorRec — baza danych (plik generowany, nie edytuj ręcznie)")
        w("-- Źródła: TrinityCore TDB 335 (GPLv2) + DBC 3.3.5a z AzerothCore (GPLv2)")
        w("--         + WorldMapArea.dbc / DungeonMap.dbc (dane klienta 3.3.5a).")
        w("-- Generator: tools/build_db.py")
        w("local D = {}")
        w("D.meta = { version = \"2.0\", tdb = %s, wma = %s, dm = %s }"
          % (lua_str(self.meta_tdb), lua_str(self.dbc.get("wma_source", "")),
             lua_str(self.dbc.get("dm_source", ""))))

        # profesje
        w("D.P = {")
        for sid, key in PROFESSIONS.items():
            w("[%d]={n=%s,l=%d,s=%d},"
              % (PROF_INDEX[sid], lua_str(key), sid, PROF_SPELLS[sid]))
        w("}")

        # receptury
        # typowe koszty/poziomy u trenerów (odchylenia trafiają do D.TE)
        trainer_links = defaultdict(list)
        for nid, rec in self.npcs.items():
            for e in rec["t"]:
                trainer_links[e["s"]].append((nid, e["m"], e["l"]))
        typical = {}
        trainer_exc = defaultdict(list)
        for sid, lst in trainer_links.items():
            cm = Counter(x[1] for x in lst).most_common(1)[0][0]
            cl = Counter(x[2] for x in lst).most_common(1)[0][0]
            typical[sid] = (cm, cl)
            for nid, m, l in lst:
                if m != cm or l != cl:
                    trainer_exc[nid].append((sid, m, l))

        w("D.R = {")
        for sid in sorted(self.recipes):
            r = self.recipes[sid]
            parts = ["p=%d" % PROF_INDEX[r["prof"]]]
            if r["items"]:
                parts.append("i={%s}" % ",".join(str(x) for x in r["items"]))
            if r["crafted"]:
                parts.append("c=%d" % r["crafted"])
            if r["enchant"]:
                parts.append("e=%d" % r["enchant"])
            if r["skill"]:
                parts.append("s=%d" % r["skill"])
            if r["yellow"]:
                parts.append("y=%d" % r["yellow"])
            if r["green"]:
                parts.append("g=%d" % r["green"])
            if r["gray"]:
                parts.append("z=%d" % r["gray"])
            if r["v"]:
                parts.append("v={%s}" % ",".join(str(x) for x in sorted(r["v"])))
            if r["t"]:
                parts.append("t={%s}" % ",".join(str(x) for x in sorted(r["t"])))
                cm, cl = typical.get(sid, (0, 0))
                if cm:
                    parts.append("tm=%d" % cm)
                if cl:
                    parts.append("tl=%d" % cl)
            if r["d"]:
                parts.append("d={%s}" % ",".join(
                    "{k=%d,n=%d%s}" % (d["k"], d["n"], (",h=%s" % fmt(d["h"], 2)) if d["h"] else "")
                    for d in r["d"]))
                if r.get("dn", 0) > len(r["d"]):
                    parts.append("dn=%d" % r["dn"])
            if r["q"]:
                parts.append("q={%s}" % ",".join(str(x) for x in sorted(r["q"])))
            if r["x"]:
                x = r["x"]
                parts.append("x={r=%d,s=%d,h=%s}" % (x["r"], x["s"], fmt(x["h"], 2)))
            if r.get("basic"):
                parts.append("b=1")
            w("[%d]={%s}," % (sid, ",".join(parts)))
        w("}")

        # NPC
        w("D.N = {")
        for nid in sorted(self.npcs):
            rec = self.npcs[nid]
            parts = ["n=%s" % lua_str(rec["name"])]
            if rec["subname"]:
                parts.append("s=%s" % lua_str(rec["subname"]))
            if rec["faction"]:
                parts.append("f=%s" % lua_str(rec["faction"]))
                parts.append("fi=%d" % rec["faction_id"])
            if rec["spots"]:
                parts.append("sp={%s}" % ",".join(
                    "{a=%d,v=%d,x=%s,y=%s%s%s%s}" % (wid, var, fmt(px), fmt(py),
                                                   ",p=1" if prim else "",
                                                   ",u=1" if unc else "",
                                                   ",z=1" if alt else "")
                    for (wid, var), (px, py, prim, unc, alt, _depth) in sorted(rec["spots"].items())))
            if not rec["spots"] and rec.get("maps"):
                parts.append("mp={%s}" % ",".join(str(m) for m in rec["maps"]))
            if rec["v"]:
                parts.append("v={%s}" % ",".join(
                    "{i=%d,c=%d,e=%d}" % (e["i"], e["c"], e["e"]) for e in rec["v"]))
            if rec["quests"]:
                parts.append("q={%s}" % ",".join(str(x) for x in sorted(rec["quests"])))
            w("[%d]={%s}," % (nid, ",".join(parts)))
        w("}")

        # wyjątki kosztu/poziomu u trenerów (reszta: tm/tl na recepturze)
        n_exc = 0
        w("D.TE = {")
        for nid in sorted(trainer_exc):
            rows = sorted(trainer_exc[nid])
            n_exc += len(rows)
            w("[%d]={%s}," % (nid, ",".join(
                "{s=%d,m=%d,l=%d}" % (sid, m, l) for sid, m, l in rows)))
        w("}")
        print("  wyjątki trenerów: %d powiązań u %d NPC (typowe: %d receptur)"
              % (n_exc, len(trainer_exc), len(typical)))

        # obszary
        w("D.A = {")
        for wid in sorted(self.area_out):
            a = self.area_out[wid]
            parts = ["n=%s" % lua_str(a["name"])]
            if a["file"]:
                parts.append("k=%s" % lua_str(a["file"]))
            parts.append("a=%d" % a["area"])
            parts.append("m=%d" % a["map"])
            if a["instance"]:
                parts.append("i=%d" % a["instance"])
            if a["rect"]:
                parts.append("r={%s}" % ",".join(fmt(v, 2) for v in a["rect"]))
            if a["floors"]:
                parts.append("f={%s}" % ",".join(
                    "[%d]={%s}" % (fl, ",".join(fmt(v, 2) for v in rc))
                    for fl, rc in sorted(a["floors"].items())))
            if a["default_floor"]:
                parts.append("d=%d" % a["default_floor"])
            w("[%d]={%s}," % (wid, ",".join(parts)))
        w("}")

        # przedmioty (receptury, wytwarzane, waluty kosztów, pojemniki)
        cost_items = set()
        for cid in self.used_costs:
            for item, _cnt in self.dbc["costs"].get(cid, ([], 0, 0))[0]:
                cost_items.add(item)
        crafted_items = set(r["crafted"] for r in self.recipes.values() if r["crafted"])
        emit_items = sorted(self.recipe_items | cost_items | self.container_items | crafted_items)
        w("D.I = {")
        for item in emit_items:
            it = self.items.get(item)
            if not it:
                continue
            parts = ["n=%s" % lua_str(it["name"]), "q=%d" % it["quality"]]
            if item in self.recipe_items and it["price"]:
                parts.append("b=%d" % it["price"])
            if item in self.recipe_items and it["repfac"]:
                parts.append("rf=%d" % it["repfac"])
                parts.append("rr=%d" % it["reprank"])
            w("[%d]={%s}," % (item, ",".join(parts)))
        w("}")

        # moby i obiekty
        w("D.M = {")
        for eid in sorted(self.mobs):
            rec = self.mobs[eid]
            parts = ["n=%s" % lua_str(rec["name"])]
            if rec["areas"]:
                parts.append("a={%s}" % ",".join(str(x) for x in rec["areas"]))
            w("[%d]={%s}," % (eid, ",".join(parts)))
        w("}")
        w("D.G = {")
        for eid in sorted(self.gos):
            rec = self.gos[eid]
            parts = ["n=%s" % lua_str(rec["name"])]
            if rec["areas"]:
                parts.append("a={%s}" % ",".join(str(x) for x in rec["areas"]))
            w("[%d]={%s}," % (eid, ",".join(parts)))
        w("}")

        # questy
        w("D.Q = {")
        for qid in sorted(self.quests):
            q = self.quests[qid]
            parts = ["n=%s" % lua_str(q["name"]), "l=%d" % q["level"]]
            if q["giver"]:
                parts.append("g=%d" % q["giver"])
            w("[%d]={%s}," % (qid, ",".join(parts)))
        w("}")

        # koszty rozszerzone
        w("D.C = {")
        for cid in sorted(self.used_costs):
            items, honor, arena = self.dbc["costs"].get(cid, ([], 0, 0))
            parts = []
            if items:
                parts.append("i={%s}" % ",".join("{%d,%d}" % (i, c) for i, c in items))
            if honor:
                parts.append("h=%d" % honor)
            if arena:
                parts.append("p=%d" % arena)
            w("[%d]={%s}," % (cid, ",".join(parts)))
        w("}")

        # eventy
        events = {row[0]: row[1] for row in self.tdb["game_event"] if row[0] is not None}
        w("D.E = {")
        for eid in sorted(events):
            w("[%d]=%s," % (eid, lua_str(events[eid])))
        w("}")

        # frakcje
        w("D.F = {")
        for fid in sorted(self.used_factions):
            fac = self.dbc["factions"].get(fid)
            if fac:
                w("[%d]=%s," % (fid, lua_str(fac[0])))
        w("}")

        # mapy (dla NPC bez prostokąta mapy — np. w instancjach bez danych)
        used_maps = set()
        for rec in self.npcs.values():
            used_maps.update(rec.get("maps", ()))
        w("D.MAPS = {")
        for mid in sorted(used_maps):
            m = self.maps.get(mid)
            if m:
                w("[%d]={n=%s,i=%d}," % (mid, lua_str(m[1]), m[0]))
        w("}")

        w("NavigatorRec_Data = D")
        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        with open(out_path, "w", encoding="utf-8") as f:
            f.write("\n".join(L) + "\n")
        print("\nZapisano %s (%.1f KB, %d linii)" % (out_path, os.path.getsize(out_path) / 1024.0, len(L)))


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tdb", required=True)
    ap.add_argument("--dbc", required=True)
    ap.add_argument("--dbc-bin", default=None,
                    help="katalog z binarnymi WorldMapArea.dbc / DungeonMap.dbc")
    ap.add_argument("--out", required=True)
    ap.add_argument("--cache", default=".cache")
    ap.add_argument("--arl", default=None)
    args = ap.parse_args()

    t0 = time.time()
    print("Wczytywanie TDB…")
    tdb = load_tdb(args.tdb, args.cache)
    print("  wiersze TDB:", {k: len(v) for k, v in sorted(tdb.items())})
    print("Wczytywanie DBC…")
    dbc = load_dbc(args.dbc, args.cache, args.dbc_bin)
    print("  WorldMapArea:", dbc.get("wma_source"))
    print("  DungeonMap:", dbc.get("dm_source"))

    arl = None
    if args.arl:
        spell_line = {}
        for row in dbc["sla"]:
            sl, sp = row[1], row[2]
            if sl in PROFESSIONS or sl == 776:
                spell_line[sp] = 250 if sl == 776 else sl
        arl = load_arl(args.arl, spell_line)
        print("  ARL (oracle): %d NPC, %d receptur" % (len(arl[0]), len(arl[1])))

    print("Budowa modelu…")
    b = Builder(tdb, dbc, arl)
    b.meta_tdb = os.path.basename(args.tdb)
    b.build()
    for line in b.diag:
        print("  [diag]", line)
    b.validate()
    problems = b.check_integrity()
    if problems:
        print("\n== NARUSZENIA INTEGRALNOŚCI (%d) ==" % len(problems))
        for p in problems[:60]:
            print("  !", p)
        if len(problems) > 60:
            print("  … i %d więcej" % (len(problems) - 60))
        sys.exit(1)
    b.emit(args.out)
    print("Czas: %.1fs" % (time.time() - t0))


if __name__ == "__main__":
    main()
