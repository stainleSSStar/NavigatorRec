"""Runs the addon in Lua 5.1 on a mock of the WoW 3.3.5a API.

    pip install lupa
    python tests/run.py [addon folder]
"""
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

TESTS = Path(__file__).resolve().parent
ADDON = Path(sys.argv[1]) if len(sys.argv) > 1 else TESTS.parent / "NavigatorRec"

lua = LuaRuntime(encoding="latin-1")
read = lambda p: p.read_bytes().decode("latin-1")
lua.execute(read(TESTS / "mock.lua"))
load = lua.eval('function(src, name, ns) NS = ns assert(loadstring(src, "@" .. name))("NavigatorRec", ns) end')
ns = lua.table()
for line in read(ADDON / "NavigatorRec.toc").splitlines():
    if line.strip().endswith(".lua"):
        load(read(ADDON / line.strip()), line.strip(), ns)
lua.execute(read(TESTS / "test.lua"))
sys.exit(1 if lua.globals().FAILED else 0)
