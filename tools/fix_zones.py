#!/usr/bin/env python3
"""Poprawia strefy NPC, mobów i obiektów w Data.lua według danych terenu gry.

build_db.py zna tylko prostokąty map (WorldMapArea), a te się nakładają, więc strefę
zgaduje. Pliki maps/*.map (wyciągnięte z klienta 3.3.5a) mają ID obszaru dla każdego
kawałka terenu, więc strefa wynika wprost ze współrzędnych spawnu.

    python tools/fix_zones.py --sql <katalog z creature.sql i gameobject.sql>
        --areas areatable.csv --maps <cache> [--check]

--sql    AzerothCore, data/sql/base/db_world
--areas  AreaTable 3.3.5 jako CSV (kolumny ID, ParentAreaID)
--maps   katalog na kafle terenu; brakujące są dociągane z wowgaming/client-data
--check  tylko raport, bez zapisu (kod wyjścia 1, gdy coś się nie zgadza)

Uruchamiać po każdym build_db.py.
"""
import argparse
import collections
import csv
import io
import math
import os
import re
import struct
import sys
import threading
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "NavigatorRec", "Data.lua")
CLIENT = "https://github.com/wowgaming/client-data/releases/download/v20.0/Data.zip"
GRID = 1600.0 / 3
WORLD = (0, 1, 530, 571)
NEAR = 1.5      # tolerancja w % mapy: ten sam spawn w TDB i AzerothCore

# Wnętrza miast to modele, nie teren: teren zwraca strefę pod spodem albo dookoła.
# miasto: (strefa z terenu, warunek na wysokość)
CITIES = {
    1537: (1, lambda z: z >= 498),      # Ironforge
    1497: (85, lambda z: z < 0),        # Undercity
    3557: (3524, lambda z: z < -50),    # Exodar
    4395: (2817, lambda z: z > 600),    # Dalaran
    1637: (14, lambda z: z < 60),       # Orgrimmar: tylko NPC, patrz resolve()
}


class Remote(io.RawIOBase):
    """Plik HTTP czytany kawałkami, żeby nie pobierać całego archiwum (1,2 GB)."""

    def __init__(self, url):
        r = urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=0-0"}))
        self.url, self.pos = r.geturl(), 0
        self.size = int(r.headers["Content-Range"].split("/")[1])

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, off, whence=0):
        self.pos = (0, self.pos, self.size)[whence] + off
        return self.pos

    def readinto(self, buf):
        if self.pos >= self.size or not len(buf):
            return 0
        end = min(self.size, self.pos + len(buf)) - 1
        req = urllib.request.Request(self.url, headers={"Range": "bytes=%d-%d" % (self.pos, end)})
        data = urllib.request.urlopen(req).read()
        buf[:len(data)] = data
        self.pos += len(data)
        return len(data)


def cell(m, x, y):
    return m, int(32 - x / GRID), int(32 - y / GRID)


class Terrain:
    def __init__(self, folder):
        self.folder, self.tiles = folder, {}
        os.makedirs(folder, exist_ok=True)

    def path(self, key):
        return os.path.join(self.folder, "%03d%02d%02d.map" % key)

    def fetch(self, keys):
        todo = [k for k in set(keys) if not os.path.exists(self.path(k))]
        if not todo:
            return
        local = threading.local()

        def one(key):
            if not hasattr(local, "zip"):
                local.zip = zipfile.ZipFile(io.BufferedReader(Remote(CLIENT), 1 << 18))
                local.names = {os.path.basename(n): n for n in local.zip.namelist()}
            name = local.names.get(os.path.basename(self.path(key)))
            data = local.zip.read(name) if name else b""
            with open(self.path(key) + ".part", "wb") as f:
                f.write(data)
            os.replace(self.path(key) + ".part", self.path(key))

        with ThreadPoolExecutor(6) as pool:
            list(pool.map(one, todo))

    def area(self, m, x, y):
        key = cell(m, x, y)
        if key not in self.tiles:
            grid = None
            data = open(self.path(key), "rb").read() if os.path.exists(self.path(key)) else b""
            if data:
                off = struct.unpack_from("<I", data, 12)[0]
                magic, flags, whole = struct.unpack_from("<4sHH", data, off)
                if magic != b"AREA":
                    raise ValueError("nieznany format: " + self.path(key))
                grid = (whole,) * 256 if flags & 1 else struct.unpack_from("<256H", data, off + 8)
            self.tiles[key] = grid
        grid = self.tiles[key]
        if not grid:
            return 0
        return grid[(int(16 * (32 - x / GRID)) & 15) * 16 + (int(16 * (32 - y / GRID)) & 15)]


def section(text, name):
    start = text.index("D.%s = {\n" % name) + len("D.%s = {\n" % name)
    return start, text.index("\n}\n", start)


def rows(text, name):
    a, b = section(text, name)
    return [(int(re.match(r"\[(\d+)\]", l)[1]), l) for l in text[a:b].split("\n")]


def num(v):
    return ("%.1f" % v).rstrip("0").rstrip(".")


def project(rect, x, y):
    l, r, t, b = rect
    return (l - y) / (l - r) * 100, (t - x) / (t - b) * 100


def unproject(rect, px, py):
    l, r, t, b = rect
    return t - py / 100 * (t - b), l - px / 100 * (l - r)


def spawns(path, ids, wanted):
    """id -> [(mapa, x, y, z)]; ids = ile kolumn z ID, potem mapa; pozycja po phaseMask."""
    n = r"(-?[\d.]+(?:e[-+]?\d+)?)"
    rx = re.compile(r"\(\d+,\s*" + r"(\d+),\s*" * ids + r"(\d+),\s*" + r"-?\d+,\s*" * (4 if ids == 1 else 5)
                    + n + r",\s*" + n + r",\s*" + n + ",")
    out = collections.defaultdict(list)
    with open(path, encoding="utf8") as f:
        for line in f:
            m = rx.match(line)
            if not m:
                continue
            g = m.groups()
            for i in map(int, g[:ids]):
                if i in wanted:
                    out[i].append((int(g[ids]),) + tuple(map(float, g[ids + 1:])))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sql", required=True)
    ap.add_argument("--areas", required=True)
    ap.add_argument("--maps", required=True)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    text = open(DATA, encoding="utf8").read()
    parent = {int(r["ID"]): int(r["ParentAreaID"]) for r in csv.DictReader(open(args.areas, encoding="utf8"))}

    area, by_zone = {}, {}      # wma -> (mapa, areaID, prostokąt, piętra)
    rect = lambda s: tuple(float(v) for v in s.split(","))
    for wid, line in rows(text, "A"):
        a, m = int(re.search(r"\ba=(\d+)", line)[1]), int(re.search(r"\bm=(\d+)", line)[1])
        r = re.search(r"\br=\{([^}]*)\}", line)
        floors = re.search(r"\bf=\{(.*?\})\}", line)
        fl = {int(k): rect(v) for k, v in re.findall(r"\[(\d+)\]=\{([^}]*)\}", floors[1])} if floors else {}
        area[wid] = (m, a, rect(r[1]) if r else None, fl)
        if a and m in WORLD:
            by_zone[a] = wid

    tables = {k: rows(text, k) for k in "NMG"}
    mobs = spawns(os.path.join(args.sql, "creature.sql"), 3, {i for k in "NM" for i, _ in tables[k]})
    objs = spawns(os.path.join(args.sql, "gameobject.sql"), 1, {i for i, _ in tables["G"]})
    if not mobs or not objs:
        sys.exit("brak spawnów: nieznany układ kolumn SQL")

    terrain = Terrain(args.maps)
    terrain.fetch(cell(m, x, y) for src in (mobs, objs) for l in src.values() for m, x, y, _ in l if m in WORLD)

    def bounds(wid, x, y):
        """(piętro, prostokąt) mapy zawierającej punkt."""
        _, _, r, fl = area[wid]
        for v, fr in sorted(fl.items()):
            p = project(fr, x, y)
            if 0 <= p[0] <= 100 and 0 <= p[1] <= 100:
                return v, fr
        return 0, r

    def resolve(m, x, y, z, npc=False):
        zone = terrain.area(m, x, y)
        while parent.get(zone):
            zone = parent[zone]
        for city, (outside, inside) in CITIES.items():
            if zone == outside and inside(z) and (npc or city != 1637):
                r = bounds(by_zone[city], x, y)[1]
                p = project(r, x, y)
                if 0 <= p[0] <= 100 and 0 <= p[1] <= 100:
                    return by_zone[city]
        return by_zone.get(zone)

    stats, report, changed = collections.Counter(), [], {}

    # --- NPC: punkt tylko na mapie strefy, w której NPC naprawdę stoi
    for nid, line in tables["N"]:
        m = re.search(r"\bsp=\{((?:\{[^}]*\},?)*)\}", line)
        if not m:
            continue
        spots = [dict((k, float(v)) for k, v in re.findall(r"(\w+)=([-\d.]+)", s)) for s in re.findall(r"\{([^}]*)\}", m[1])]
        truth = collections.OrderedDict()
        for sp in mobs.get(nid, ()):
            if sp[0] in WORLD:
                wid = resolve(*sp, npc=True)
                if wid:
                    truth.setdefault(wid, []).append(sp)
        if not truth:
            # NPC tylko z wydarzeń: strefę sprawdzamy z zapisanego punktu głównego
            # (w miastach teren nic nie mówi, więc tam zostaje dotychczasowa)
            for s in spots:
                wid = int(s["a"])
                mp, aid, r, fl = area[wid]
                if s.get("p") and mp in WORLD and aid:
                    x, y = unproject(fl.get(int(s["v"]), r), s["x"], s["y"])
                    terrain.fetch([cell(mp, x, y)])
                    real = wid if aid in CITIES or aid in (1638, 3487) else resolve(mp, x, y, 0) or wid
                    truth.setdefault(real, []).append((mp, x, y, 0))
        if not truth:
            stats["NPC bez spawnu w świecie (bez zmian)"] += 1
            continue
        zones, rest = [], []
        for s in spots:
            wid = int(s["a"])
            mp, aid, r, fl = area[wid]
            if mp not in WORLD or not aid:
                rest.append(s)
                continue
            if wid not in truth:
                continue
            fr = fl.get(int(s["v"]), r)
            near = min(math.dist((s["x"], s["y"]), project(fr, q[1], q[2])) for q in truth[wid])
            if near > NEAR:
                x, y = unproject(fr, s["x"], s["y"])
                # NPC wędrujący: punkt z innego miejsca trasy, ale w dobrej strefie
                if resolve(mp, x, y, truth[wid][0][3], npc=True) != wid:
                    s["x"], s["y"] = project(fr, truth[wid][0][1], truth[wid][0][2])
            zones.append({"a": wid, "v": s["v"], "x": s["x"], "y": s["y"], "p": 1, "was": s.get("p", 0)})
        for wid, l in truth.items():
            if not any(z["a"] == wid for z in zones):
                v, fr = bounds(wid, l[0][1], l[0][2])
                px, py = project(fr, l[0][1], l[0][2])
                zones.append({"a": wid, "v": v, "x": min(100, max(0, px)), "y": min(100, max(0, py)), "p": 1, "was": 0})
        zones.sort(key=lambda s: -s["was"])     # dotychczasowy punkt główny zostaje pierwszy
        old = {int(s["a"]) for s in spots if s.get("p") and area[int(s["a"])][0] in WORLD}
        if old == set(truth):
            stats["NPC: dobra strefa główna"] += 1
        else:
            stats["NPC: zła strefa główna"] += 1
            report.append("NPC %d: %s -> %s" % (nid, sorted(old), sorted(truth)))
        if any(s.get("z") and area[int(s["a"])][0] in WORLD for s in spots):
            stats["NPC z pinami w sąsiednich strefach"] += 1
        out = []
        for s in zones + rest:
            out.append("{" + ",".join("%s=%s" % (k, num(s[k])) for k in ("a", "v", "x", "y", "p", "u", "z") if k in s) + "}")
        new = line[:m.start()] + "sp={" + ",".join(out) + "}" + line[m.end():]
        if new != line:
            changed[("N", nid)] = new

    # --- moby i obiekty: lista stref, od najliczniejszej
    for name, src in (("M", mobs), ("G", objs)):
        for nid, line in tables[name]:
            m = re.search(r",a=\{([\d,]*)\}", line)
            old = [int(v) for v in m[1].split(",") if v] if m else []
            count = collections.Counter(resolve(*sp) for sp in src.get(nid, ()) if sp[0] in WORLD)
            count.pop(None, None)
            if not count:
                stats[name + ": bez spawnu w świecie (bez zmian)"] += 1
                continue
            new = [w for w, _ in count.most_common()] + [w for w in old if area[w][0] not in WORLD]
            stats[name + (": strefy dobre" if set(old) == set(new) else ": strefy złe")] += 1
            if set(old) == set(new):
                continue
            lst = ",a={%s}" % ",".join(map(str, new))
            changed[(name, nid)] = (line[:m.start()] + lst + line[m.end():]) if m else re.sub(r"\},?$", lambda e: lst + e[0], line)

    for k, v in sorted(stats.items()):
        print("%5d  %s" % (v, k))
    print("\n".join(report))
    if args.check:
        sys.exit(1 if any("zł" in k or "sąsied" in k for k in stats) else 0)
    for name in "NMG":
        a, b = section(text, name)
        text = text[:a] + "\n".join(changed.get((name, i), l) for i, l in tables[name]) + text[b:]
    with open(DATA, "w", encoding="utf8") as f:
        f.write(text)
    print("zmienionych wierszy: %d" % len(changed))


if __name__ == "__main__":
    main()
