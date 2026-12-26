# NavigatorRec — źródła danych i licencje

Kod addona (`Core.lua`, `GUI.lua`, `Map.lua`, `Tooltip.lua`, `Minimap.lua`,
`Locales.lua`) jest udostępniony na licencji **GNU General Public License v2** —
pełny tekst w pliku `LICENSE`.

Plik `Data.lua` jest **generowany** przez `tools/build_db.py` (nie edytuje się go
ręcznie) i zawiera bazę receptur, sprzedawców, trenerów, dropów, questów,
odkryć oraz współrzędnych. Powstał z poniższych źródeł.

## 1. TrinityCore — TDB 335 (GPLv2)

- Plik: `TDB_full_world_335.26091_2026_09_09.sql`, wydanie `TDB335.26091`
  (<https://github.com/TrinityCore/TrinityCore/releases/download/TDB335.26091/TDB_full_world_335.26091_2026_09_09.7z>)
- Licencja: GNU GPL v2 — plik `COPYING` w gałęzi `3.3.5`
  (<https://github.com/TrinityCore/TrinityCore/blob/3.3.5/COPYING>)
- Użyte tabele: `item_template`, `creature`, `creature_template`, `gameobject`,
  `gameobject_template`, `npc_vendor`, `game_event_npc_vendor`, `game_event`,
  `trainer_spell`, `creature_default_trainer`,
  `skill_discovery_template`, `creature_loot_template`,
  `gameobject_loot_template`, `reference_loot_template`, `item_loot_template`,
  `fishing_loot_template`, `quest_template`, `creature_queststarter`.

## 2. AzerothCore — konwersja DBC 3.3.5a do SQL (GPLv2)

- Plik: `AzerothcoreDBCToSQL.zip`, wydanie `v3.0.0-dev` repozytorium
  `azerothcore-wotlk`
  (<https://github.com/azerothcore/azerothcore-wotlk/releases/download/v3.0.0-dev/AzerothcoreDBCToSQL.zip>)
- Licencja: GNU GPL v2 — plik `LICENSE` w repozytorium
  (<https://github.com/azerothcore/azerothcore-wotlk/blob/master/LICENSE>)
- Użyte tabele: `spell_dbc`, `skilllineability_dbc`,
  `itemextendedcost_dbc`, `faction_dbc`, `factiontemplate_dbc`, `map_dbc`,
  `areatable_dbc`, `worldmaparea_dbc` (awaryjnie, gdy brak pliku binarnego).

## 2a. AzerothCore — baza świata (GPLv2)

- Katalog `data/sql/base/db_world` repozytorium `azerothcore-wotlk`, commit
  `be0162e7b6a63c146aa27840fe8d24d1eb201dc2`: `gameobject(_template)`, `creature(_template)`,
  `item_template` oraz tabele `*_loot_template` (`GatherData.lua`); `trainer(_spell)`,
  `creature_default_trainer`, `npc_vendor`, `conditions`, `game_event(_creature)` (`TrainData.lua`).
- Reguły zdobywania punktów: `Player::UpdateGatherSkill`, `Spell::CanOpenLock`,
  `Spell::EffectSkinning`.

## 3. EonsDBC — binarne pliki DBC klienta 3.3.5a (brak zadeklarowanej licencji)

- Repozytorium: <https://github.com/DreamCoreRev/EonsDBC>, gałąź `AzgathCore`
- Użyte pliki: `WorldMapArea.dbc`, `DungeonMap.dbc`, `AreaTable.dbc`
  (prostokąty obszarów, piętra instancji, nazwy obszarów) oraz
  `SkillLineAbility.dbc` (kolejność receptur w linkach profesji, `Links.lua`),
  `Lock.dbc`, `Spell.dbc` i `FactionTemplate.dbc` (`GatherData.lua`, `TrainData.lua`) oraz
  `ItemExtendedCost.dbc` (`TrainData.lua`).
- **Uwaga:** w repozytorium nie ma pliku licencji — w katalogu głównym są tylko
  `DBFilesClient/` i `README.md`, a samo README nie wspomina o licencji ani o
  prawach autorskich. Są to pliki danych wyekstrahowane z klienta gry 3.3.5a.
  `Data.lua` zawiera wartości z nich pochodne (prostokąty obszarów i pięter),
  więc przy publicznej dystrybucji addona warto mieć ten punkt na uwadze.

## 4. Ackis Recipe List (ARL) — wyłącznie walidacja

- ARL (`AckisRecipeList`, Copyright (c) 2009 Ackis, „All Rights Reserved")
  służył **wyłącznie jako wyrocznia** podczas budowy bazy: do porównania liczby
  receptur, wymaganych poziomów i progów kolorów oraz do wyboru heurystyki
  przypisywania spawnów do stref (porównano kilkanaście wariantów reguły,
  m.in. „najmniejszy prostokąt”, „najgłębiej w prostokącie”, „najbliżej środka”
  i regułę „szczegółowości” ze stolicami).
- Przykładowe linki profesji z ARL posłużyły do sprawdzenia kolejności bitów
  w `Links.lua` (np. First Aid: 17 z 17 receptur).
- Żadne dane z ARL nie trafiają do `Data.lua` ani do kodu addona — w bazie są
  wyłącznie wartości z TDB i DBC.

## 5. FrameXML 3.3.5a — dokumentacja API

- Nazwy funkcji, liczby argumentów i zachowanie szablonów (`FauxScrollFrame`,
  `UIPanelScrollBar`, `GameTooltip`, `ChatEdit_*`) były sprawdzane względem
  FrameXML 3.3.5a oraz katalogu funkcji wyekstrahowanego z silnika 3.3.5a.
- Żaden kod FrameXML nie został skopiowany do addona.

## 6. Strefy spawnów

- Strefy NPC, mobów i obiektów wyznaczono z plików `maps/*.map` (ID obszarów terenu
  3.3.5a, `wowgaming/client-data`) i tabel `creature` / `gameobject` AzerothCore.
- Trenerzy sześciu receptur dodanych w 1.2.0: `trainer_spell` AzerothCore.

## Narzędzia (nie wchodzą do addona)

- `tools/fix_zones.py` — poprawia strefy w `Data.lua` według terenu.
- `tools/build_db.py` — generator bazy danych (Python 3).
- Walidacja: `luaparse` (składnia Lua 5.1) i `fengari` (wykonanie kodu na mocku
  API WoW).
