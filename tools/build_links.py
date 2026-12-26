#!/usr/bin/env python3
"""Tworzy NavigatorRec/Links.lua: kolejność receptur w linkach "trade:" klienta 3.3.5a.

Link profesji (GetSpellLink, GetTradeSkillListLink) niesie bitmapę znanych receptur:
bit na każdy wiersz SkillLineAbility.dbc danej profesji, w kolejności wierszy PLIKU
(nie według ID), po 6 bitów na znak base64, od najmłodszego.

    python3 tools/build_links.py --dbc <SkillLineAbility.dbc> [--check]

--check  tylko porównuje wynik z istniejącym plikiem (kod wyjścia 1, gdy się różni)
"""
import argparse
import os
import re
import struct
import sys

ADDON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "NavigatorRec")
# Mining (Smelting) i Runeforging nie mają linków.
LINKABLE = {171, 164, 185, 333, 202, 129, 773, 755, 165, 197}
ALL_CLASSES = 1535  # 10 klas 3.3.5a (bez nieużywanego bitu 512)

HEAD = """-- NavigatorRec — kolejność receptur w linkach "trade:" (plik generowany, nie edytuj ręcznie)
-- Źródło: SkillLineAbility.dbc klienta 3.3.5a. Generator: tools/build_links.py
-- [profesja] = { ID zaklęcia dla kolejnych bitów linku }. Liczba ujemna: receptura tylko
-- dla niektórych klas; pozostałym klient nie ustawia bitu, więc jego brak nic nie znaczy.
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dbc", required=True)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    raw = open(args.dbc, "rb").read()
    magic, count, fields, size, _ = struct.unpack("<4s4I", raw[:20])
    if magic != b"WDBC" or fields != 14 or size != 56:
        sys.exit("to nie jest SkillLineAbility.dbc z 3.3.5a")
    rows = [struct.unpack_from("<14i", raw, 20 + i * size) for i in range(count)]

    data = open(os.path.join(ADDON, "Data.lua"), encoding="utf-8").read()
    profs = {int(line): int(pi) for pi, line in re.findall(r'^\[(\d+)\]=\{n="[^"]+",l=(\d+),s=\d+\}', data, re.M)}

    out = [HEAD + "NavigatorRec_Links = {"]
    for line, pi in sorted(profs.items(), key=lambda x: x[1]):
        if line not in LINKABLE:
            continue
        run = [r for r in rows if r[1] == line]
        classes = {}
        for r in run:
            classes[r[2]] = classes.get(r[2], 0) | (r[4] or ALL_CLASSES)
        ids = [r[2] if classes[r[2]] & ALL_CLASSES == ALL_CLASSES else -r[2] for r in run]
        out.append("[%d]={%s}," % (pi, ",".join(map(str, ids))))
        print("profesja %d: %d bitow" % (pi, len(ids)))
    text = "\n".join(out) + "\n}\n"

    path = os.path.join(ADDON, "Links.lua")
    if args.check:
        same = os.path.exists(path) and open(path, encoding="utf-8").read() == text
        print("zgodny" if same else "ROZNI SIE")
        sys.exit(0 if same else 1)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


if __name__ == "__main__":
    main()
