# NavigatorRec

Addon do World of Warcraft **3.3.5a** (Wrath of the Lich King): wszystkie
receptury wszystkich profesji w jednym oknie, sprzedawcy i trenerzy jako piny na
mapie świata, informacje o recepturach w tooltipach oraz współrzędne gracza na
mapie.

## Co potrafi

- **3563 receptury w 12 profesjach**: Alchemia (253), Kowalstwo (512), Gotowanie
  (174), Zaklinanie (298), Inżynieria (306), Pierwsza pomoc (18), Inskrypcja
  (439), Jubilerstwo (558), Kuśnierstwo (539), Górnictwo (26), Krawiectwo (430),
  Runiczne kucie (10) — z wymaganym poziomem i progami trudności
  (żółty / zielony / szary).
- **Źródła każdej receptury**: sprzedawcy (cena, koszt rozszerzony, reputacja),
  trenerzy (koszt i poziom), dropy z mobów, obiektów, pojemników i łowienia,
  questy, odkrycia oraz receptury nabywane razem z profesją.
- **Piny na mapie świata** dla sprzedawców i trenerów. Tooltip pinu pokazuje
  nazwę NPC, listę jego receptur oraz odległość i kierunek od gracza; kliknięcie
  pinu otwiera w oknie addona listę receptur tego NPC.
- **Wybór strefy dla pinu**: prostokąty stref w `WorldMapArea.dbc` nakładają
  się, więc jeden spawn potrafi leżeć w kilku strefach. Addon zapisuje do
  czterech najlepszych kandydatów (2255 punktów dla 745 NPC): 756 głównych,
  821 oznaczonych jako „strefa przybliżona” i 8 jako „współrzędne przybliżone”,
  a 671 leży na mapach kontynentów. Pin strefy przybliżonej jest
  półprzezroczysty, a jego tooltip ostrzega, żeby nie sugerować pewności.
- **Piętra instancji**: na mapie piętra widać wyłącznie piny NPC stojących na
  tym piętrze — punkt z innego poziomu się nie pojawia. Punkt zapisany dla
  widoku całej instancji (bez przypisanego piętra) jest oznaczony jako „strefa
  przybliżona”, a jeśli w tej samej instancji istnieje dokładniejszy punkt na
  piętrze, to on jest punktem głównym.
- **Panel współrzędnych na mapie**: pozycja gracza (X/Y), pozycja kursora i nazwa
  strefy.
- **Tooltips** z informacją o recepturze przy: przedmiotach uczących
  i wytwarzanych, u sprzedawcy, w oknie łupów i przy rzucie łupu, przy
  nagrodach questów (przedmiotach i zaklęciach), w dzienniku questów,
  w poczcie, przy odkupie, u trenera (przedmiot, zaklęcie, ulepszenie),
  w domu aukcyjnym, w oknie rzemiosła (receptura i reagenty), w torbach,
  w ekwipunku, w oknie wymiany (obie strony), w banku gildii, a także przy
  linkach, zaklęciach z książki zaklęć i ulepszeniach.
- **Alt + klik** na przedmiocie, zaklęciu albo ulepszeniu otwiera powiązaną
  recepturę w oknie addona.
- Filtrowanie (znane / nieznane / dostępne), wyszukiwanie (działa też bez
  polskich znaków), sortowanie po poziomie lub nazwie, filtr po NPC.
- Język interfejsu: polski (domyślnie) albo angielski (`/nr lang en`).
- Przycisk na minimapie: LPM otwiera okno, PPM ukrywa przycisk.

## Instalacja

1. Rozpakuj `NavigatorRec-1.0.0.zip` do katalogu `Interface/AddOns/` klienta —
   ma powstać `Interface/AddOns/NavigatorRec/` z plikiem `NavigatorRec.toc`.
2. Uruchom grę i wpisz `/nr`.

## Polecenia

| Polecenie | Działanie |
|---|---|
| `/nr` | otwiera / zamyka okno |
| `/nr prof <nazwa>` | otwiera z wybraną profesją, np. `/nr prof alchemy` |
| `/nr search <tekst>` | wyszukuje recepturę |
| `/nr map all\|sel\|off` | tryb pinów: wszystkie / tylko wybranej receptury / wyłączone |
| `/nr coords on\|off` | panel współrzędnych na mapie |
| `/nr lang pl\|en` | język interfejsu |
| `/nr minimap` | pokazuje / ukrywa przycisk minimapy |
| `/nr reset` | przywraca domyślną pozycję okna |
| `/nr stats` | statystyki bazy |
| `/nr help` | lista poleceń |

Działa też pełna nazwa `/navigatorrec` oraz aliasy `profesja`, `szukaj`, `jezyk`,
`pomoc`.

## Obsługa

- LPM na wierszu listy — szczegóły receptury; LPM na źródle — mapa otwiera się
  na właściwej strefie z zaznaczonym NPC.
- Kółko myszy i strzałki paska przewijania — przewijanie o 3 wiersze.
- Kliknięcie przycisku wytwarzanego przedmiotu, gdy otwarte jest pole czatu —
  wstawia link do czatu.
- Przycisk trybu pinów na mapie: LPM przełącza tryb (wszystkie / wybrana /
  wyłączone), PPM otwiera okno addona.
- Escape zamyka okno.

## Skąd pochodzą dane

Baza w `Data.lua` jest generowana z TrinityCore TDB 335, danych DBC 3.3.5a
(AzerothCore) oraz plików `WorldMapArea.dbc` / `DungeonMap.dbc` / `AreaTable.dbc`
(EonsDBC). Szczegóły, adresy pobrania i licencje: `CREDITS.md`.

## Jak to było sprawdzane

- Składnia Lua wszystkich plików (w tym `Data.lua`, 967,8 KB) — bez błędów.
- Zgodność z Lua 5.1 (klient 3.3.5a): skan konstrukcji niedostępnych w 5.1
  (`goto`, `table.unpack`, `//`, `io`/`os`/`require`) — brak trafień.
- Wykonanie kodu na mocku API WoW: **452 kontrole, 0 błędów**, w dwóch
  wariantach środowiska (z `hooksecurefunc` i `SetBackdrop` oraz bez nich).
  Testy działają pod Lua 5.3 (fengari), więc zachowanie specyficzne dla 5.1
  jest sprawdzane osobno.
- Test mutacyjny: **28 celowych uszkodzeń** (usunięte resolvery tooltipa,
  dopasowanie linku po tekście nazwy, `SetSpell` traktujący indeks spellbooka
  jak ID receptury, zły krok i odwrócony kierunek kółka myszy, brak
  `EnableMouseWheel`, zepsuty `OnVerticalScroll`, domyślny krok strzałek paska,
  brak resetu przewijania, brak odświeżenia po zmianie języka, surowe `#0`
  w odkryciu, usunięta preferencja strefy w `GetBestSpot`, piny z widoku całej
  instancji na piętrach, usunięta alfa i ostrzeżenie pinu, `%d` w tłumaczeniu,
  globalne `tinsert`) — **wszystkie 28 wykryte**.
- Audyt nazw API względem katalogu funkcji i metod wyekstrahowanego z silnika
  3.3.5a: wszystkie użyte funkcje globalne, metody ramek i tooltipa, szablony
  `CreateFrame`, obiekty fontów, zdarzenia i handlery skryptów istnieją
  w 3.3.5a. Jedyny wyjątek to `hooksecurefunc`, którego nie ma w tym katalogu —
  funkcja jest używana przez inne addony 3.3.5a, a kod addona ma własny
  zamiennik na wypadek jej braku.
- Twarde kontrole integralności w generatorze: receptura bez efektu,
  nieistniejący przedmiot / NPC / quest, NPC bez punktu głównego, punkt główny
  oznaczony jako przybliżona strefa albo leżący na kontynencie, współrzędne
  poza mapą, obszar bez danych. Przy naruszeniu budowa kończy się kodem 1
  i **nie zapisuje** `Data.lua`.
- Przebudowa bazy jest deterministyczna: ponowny build daje plik identyczny
  co do bajtu.
- Porównanie z ARL (wyrocznia, 670 NPC z pinami): strefa ARL występuje wśród
  naszych pinów w **668/670 (99,7%)** przypadków, główna strefa jest zgodna
  w **648/670 (96,7%)**, a główny punkt mieści się w tolerancji 3,0 jednostek
  (|Δx| ≤ 3,0 i |Δy| ≤ 3,0) w **640/670 (95,5%)**.

**Addon nie był uruchamiany w prawdziwym kliencie gry.** Mock API jest
przybliżeniem; jeśli w grze coś zachowuje się inaczej, niż opisuje to ten plik,
to jest to do zgłoszenia.

## Ograniczenia

- 14 NPC nie ma pinu:
  - 10 bez danych pozycji w bazie: 2880, 12245, 12246, 18821, 18822, 21474,
    21485, 26081, 26947, 34040;
  - 4 w instancjach bez prostokątów map: Lieutenant General Andorov (Ruins of
    Ahn'Qiraj), Aged Dalaran Wizard i Thomas Yance (The Escape From Durnholde),
    Indormi (The Battle for Mount Hyjal) — w tooltipie pokazuje się nazwa mapy
    zamiast pinu.
- 97 receptur nie ma w bazie żadnego źródła (część przedmiotów klasy 9 ma
  w TDB `spellid = 0`) — okno pokazuje wtedy „brak znanego źródła”.
- 4 NPC mają 8 punktów oznaczonych jako „współrzędne przybliżone”
  (Shen'dralar Provisioner, Koren, Ythyar, Okuno) — przypisanie piętra przy
  nakładających się prostokątach jest heurystyczne.
- 22 z 670 porównanych z ARL NPC ma główną strefę inną niż w ARL (np. czterech
  sprzedawców z Eversong Woods jest u nas przypisanych do Silvermoon City,
  a część NPC z pogranicza Alterac / Hillsbrad i Tirisfal / Western Plaguelands
  do sąsiedniej strefy). Strefa ARL nadal jest wśród naszych pinów w 668/670
  przypadkach — różnica dotyczy tylko tego, który pin jest główny. Dwa
  przypadki to różnica wersji danych: Waldor (ARL: Wailing Caverns, nasz TDB
  ma tylko spawn w The Barrens) i Namdo Bizzfizzle (ARL: Gnomeregan).
- Współrzędne gracza pochodzą z `GetPlayerMapPosition` (w 3.3.5a nie ma
  `UnitPosition`) — gdy gracz nie jest na wyświetlanej mapie, panel pokazuje
  „Ty: poza tą mapą”.
- W tej bazie żaden sprzedawca wydarzenia nie sprzedaje receptury (0 wpisów),
  więc oznaczenie „tylko podczas wydarzenia” nie ma na czym się objawić.
- Nazwy receptur i przedmiotów pochodzą z klienta gry (`GetSpellInfo`,
  `GetItemInfo`); nazwy NPC, stref i wydarzeń są w bazie po angielsku.

## Regeneracja bazy

```bash
python3 tools/build_db.py \
  --tdb <TDB_full_world_335.sql> \
  --dbc <katalog z plikami *_dbc.sql> \
  --dbc-bin <katalog z WorldMapArea.dbc i DungeonMap.dbc> \
  --out NavigatorRec/Data.lua --cache .cache
```

Opcjonalny `--arl <katalog ARL>` włącza wyłącznie walidację (porównanie stref,
współrzędnych, liczby receptur i progów) — żadne dane ARL nie trafiają do
wyniku. Przebudowa jest deterministyczna: ten sam zestaw źródeł daje plik
identyczny co do bajtu. Generator kończy się kodem 1 i nie zapisuje pliku, jeśli
kontrola integralności wykryje naruszenia.

## Licencja

Kod addona: **GNU GPL v2** (`LICENSE`). Baza danych `Data.lua` jest pochodną
źródeł opisanych w `CREDITS.md`.
