# NavigatorRec

Addon do World of Warcraft **3.3.5a** (Wrath of the Lich King): wszystkie
receptury wszystkich profesji w jednym oknie, sprzedawcy i trenerzy jako piny na
mapie świata, informacje o recepturach w tooltipach oraz współrzędne gracza na
mapie.

## Co potrafi

- **3567 receptur w 12 profesjach**: Alchemia (254), Kowalstwo (514), Gotowanie
  (174), Zaklinanie (299), Inżynieria (306), Pierwsza pomoc (17), Inskrypcja
  (440), Jubilerstwo (558), Kuśnierstwo (539), Górnictwo (26), Krawiectwo (430),
  Runiczne kucie (10) — z wymaganym poziomem i progami trudności
  (żółty / zielony / szary).
- **Źródła każdej receptury**: sprzedawcy (cena, koszt rozszerzony, reputacja),
  trenerzy (koszt i poziom), dropy z mobów, obiektów, pojemników i łowienia,
  questy, odkrycia oraz receptury nabywane razem z profesją.
- **Piny na mapie świata** dla sprzedawców i trenerów. Tooltip pinu pokazuje
  nazwę NPC, listę jego receptur oraz odległość i kierunek od gracza; kliknięcie
  pinu otwiera w oknie addona listę receptur tego NPC.
- **Pin tylko tam, gdzie NPC naprawdę stoi**: strefa każdego spawnu pochodzi
  z danych terenu klienta 3.3.5a (`tools/fix_zones.py`), a nie z nakładających się
  prostokątów map. Do wersji 1.1.3 prostokąty dawały 27 NPC złą strefę główną,
  487 NPC dodatkowe piny w sąsiednich strefach, a 461 mobom z łupem strefy,
  w których nie występują.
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
- **Własne tooltipy addona**: tooltip pinu na mapie, przycisku wytwarzanego
  przedmiotu, przycisku minimapy i przycisku trybu pinów to własna ramka
  addona — tło z jednolitego koloru (bez żadnej tekstury z plików klienta),
  obramowanie z czterech linii i własne napisy. Nie zależą od `GameTooltip`
  klienta, który na części klientów 3.3.5a jest przezroczysty albo pokazuje
  pustą ramkę. Tooltip przedmiotu czyta prawdziwą treść z klienta (nazwa
  z kolorem jakości, poziom, statystyki), a gdy klient przedmiotu nie zna —
  pokazuje nazwę z bazy i poziom przedmiotu.
- **Rozmiar tooltipów gry**: po dopisaniu swoich linii addon ponownie wywołuje
  `Show()`, więc ramka i jej tło obejmują cały tekst. Do wersji 1.1.3 tego
  brakowało i linie addona wisiały pod tooltipem, bez tła.
- **Tło tooltipów gry**: gdy `GameTooltip` klienta nie ma widocznego tła (brak
  `Backdrop` w szablonie albo kolor tła z `alpha 0`), addon dodaje pod nim własną
  ramkę z jednolitym kolorem. Leży w warstwie niższej niż tooltip i jest
  zakotwiczona do jego narożników, więc nigdy nie zasłania tekstu ani tła
  klienta — na zdrowym kliencie jest niewidoczna. Tryby: `/nr tipbg auto`
  (domyślnie), `on` (zawsze — na wypadek przezroczystej tekstury tła w MPQ) i
  `off`. Samo `/nr tipbg` wypisuje, co addon widzi o tle obu tooltipów, a w
  trybie `auto` z widocznym tłem podpowiada `/nr tipbg on`. Gdy tooltip jest
  pokazany, dochodzi pomiar geometrii: liczba linii, prostokąt ramki, najniższa
  widoczna linia tekstu (nazwa regionu, dół, lewo, prawo, skrócony tekst),
  prostokąt i warstwa podkładu oraz werdykt, czy ostatnia linia wystaje poniżej
  ramki i o ile pikseli.
- **Alt + klik** na przedmiocie, zaklęciu albo ulepszeniu otwiera powiązaną
  recepturę w oknie addona.
- Filtrowanie (znane / nieznane / dostępne), wyszukiwanie (działa też bez
  polskich znaków), sortowanie po poziomie lub nazwie, filtr po NPC.
- Język interfejsu: polski (domyślnie) albo angielski (`/nr lang en`).
- Przycisk na minimapie: LPM otwiera okno, PPM ukrywa przycisk. Poziom i strata
  przycisku są liczone względem samej minimapy (nigdy nie schodzimy poniżej
  `MEDIUM`), więc inne dodatki podnoszące minimapę nie chowają ikony pod mapą.
  Przycisk jest pokazywany jawnie, a inicjalizacja powtarza próbę, jeśli
  minimapa nie była jeszcze gotowa; `/nr minimap` zawsze go przywraca.
- **Dwa widoki**: „Moje profesje" (domyślny) pokazuje wyłącznie profesje
  wykryte u gracza — w grze masz najwyżej 2 główne i 3 poboczne — z licznikiem
  „znane/wszystkie" przy każdej kategorii. „Wszystkie" to osobne menu z pełną
  bazą 12 profesji do swobodnego przeglądania i wyszukiwania. Przełącznik jest
  nad listą kategorii albo pod poleceniem `/nr mode mine|all`.
- **Zakładka „Zbieranie i zamki"** — Herbalism, Mining, Smelting, Skinning
  i Lockpicking, dopasowane do poziomu umiejętności postaci:
  - kolor mówi, czy jest szansa na punkt (pomarańczowy duża, żółty dobra,
    zielony mała, szary żadna, czerwony za trudne), a filtr „Dają punkty"
    ustawia najlepsze pozycje na górze;
  - zioła i żyły: co z nich wypada i w których strefach rosną; także moby,
    z których zbiera się zioła i rudę;
  - Smelting: progi punktów, składniki (klik prowadzi do rudy) i trenerzy;
  - Skinning: ranking stref, moby z poziomem i liczbą, skóry z szansą. Strefy
    startowe drugiej frakcji są oznaczone i spadają na liście;
  - Lockpicking: skrzynie i drzwi w świecie oraz lockboxy — z kieszeni (strefy
    i moby do okradania), z łupu i z łowienia;
  - klik w strefę pokazuje punkty na mapie, a „Na mapie" całą listę naraz.
    Na mapie świata przycisk „Zbieranie" przełącza umiejętności (LPM) i wyłącza
    piny (PPM). Przy ponad 350 punktach piny są równomiernie przerzedzane;
- **Zakładka „Nauka: profesje i Riding"** — kiedy można zrobić następny krok:
  - wszystkie progi 14 profesji (0-75, 75-150, … 375-450), także Herbalism,
    Skinning, First Aid, Cooking i Fishing: poziom postaci, wymagany skill, cena
    i trenerzy własnej frakcji. Lista jest ułożona według poziomu postaci;
  - Riding: cztery stopnie i Cold Weather Flying, z tańszymi sposobami dla
    paladyna, czarnoksiężnika i druida;
  - 177 wierzchowców od sprzedawców: wymagany Riding, poziom, cena (także
    w żetonach), reputacja i miejsce. Widać tylko te, które ta postać może kupić;
  - filtry „Teraz", „Później" i „Znane", a stopka mówi, czego brakuje do
    następnego progu. Klik w trenera albo sprzedawcę pokazuje go na mapie;
- **Znane receptury z kilku niezależnych źródeł**:
  - **link profesji** (`trade:`), który klient podaje dla każdej profesji
    w książce zaklęć — zawiera pełną listę znanych receptur, więc działa bez
    otwierania okna rzemiosła. Mówi też, czego postać nie zna, dlatego usuwa
    błędne wpisy zapisane przez starsze wersje. Nie obejmuje Mining
    i Runeforging (klient nie tworzy dla nich linków) — tu trzeba raz otworzyć
    okno profesji. Lista o innej długości niż w 3.3.5a jest pomijana,
    a `/nr scan` to zgłasza;
  - książka zaklęć — zakładki i linki (`GetNumSpellTabs` / `GetSpellTabInfo` /
    `GetSpellLink`, indeksy `offset+1 … offset+numSpells` dokładnie jak
    w `SpellBookFrame.lua` 3.3.5a). Nazw zaklęć nie porównujemy z nazwami
    receptur: „Corruption" czarnoksiężnika to nie kowalski topór;
  - `IsSpellKnown` — pytane raz podczas skanu o każdą recepturę z bazy, a nie
    przy każdym filtrowaniu listy;
  - **okno rzemiosła** (`GetTradeSkillRecipeLink`, `GetTradeSkillItemLink`,
    nazwa wiersza) — w stockowym kliencie 3.3.5a pokazuje wyłącznie receptury,
    które gracz ma, więc działa nawet wtedy, gdy książka zaklęć i `IsSpellKnown`
    zawodzą. Przy otwarciu
    addon na chwilę rozwija zwinięte grupy i zdejmuje filtry (klient podaje
    tylko widoczne wiersze), a po skanie przywraca Twoje ustawienia; okno cudzej profesji
    (link) jest pomijane, a wiersze nagłówków i filtry okna są uwzględniane
    w diagnostyce. Wiersze, które klient sam oznacza jako nieznane receptury
    (`unlearned`, `unknown`, `not known`), nigdy nie trafiają do znanych — to
    zabezpieczenie na wypadek zmodyfikowanego klienta albo serwera, który
    dodaje nieznane receptury do listy rzemiosła. Okno, które nie podaje nazwy
    profesji (`GetTradeSkillLine` zwraca `UNKNOWN`, np. w trakcie ładowania),
    jest pomijane w całości, a dopasowanie po nazwie wiersza działa tylko
    wtedy, gdy nazwa profesji jest znana bazie;
  - komunikat o nauce receptury — działa też przy zamkniętym oknie rzemiosła;
  - napis „Already known" na przedmiocie uczącym — wystarczy na niego najechać;
  - potwierdzonych receptur **nie kasuje** późniejszy pusty skan (robi to tylko
    link profesji), a trafienia zapisują się
    w `NavigatorRecDB.known` **osobno dla każdej postaci** — po jednym udanym
    wykryciu znasz je w kolejnych sesjach. `/nr known clear` czyści zapis.
    Po porzuceniu profesji jej receptury znikają także z zapisu.
  - Skan powtarza się po `SPELLS_CHANGED`, `LEARNED_SPELL_IN_TAB`,
    `SKILL_LINES_CHANGED`, `TRADE_SKILL_SHOW`, `TRADE_SKILL_UPDATE`,
    `TRADE_SKILL_FILTER_UPDATE`, po pierwszym otwarciu książki zaklęć oraz przy
    otwarciu okna addona, jeśli nic nie jest znane. `/nr scan` wypisuje stan
    każdego źródła, liczbę znanych receptur i próbkę diagnostyczną.
- **Wykrywanie profesji** łączy cztery źródła: listę umiejętności, zaklęcie
  profesji w książce zaklęć, nazwę zakładki książki i `IsSpellKnown`. Skill line
  z rankiem 0 (porzucona profesja) nie jest zaliczany do „moich profesji".
- **Filtry znane / nieznane / dostępne** działają w obu widokach. „Dostępne"
  znaczy: receptura nieznana, ale masz tę profesję i poziom wystarczający, żeby
  ją wykonać.
- **Tekst bez polskich znaków**: wszystko, co trafia na ekran (lokalizacja,
  nazwy z klienta, nazwy z bazy), przechodzi transliterację z zachowaniem
  wielkości liter (`Ż → Z`, `ł → l`), bo domyślny font 3.3.5a nie ma glifów dla
  tych znaków. Wyszukiwanie nadal działa bez polskich znaków.

## Instalacja

1. Rozpakuj `NavigatorRec-1.4.0.zip` do katalogu `Interface/AddOns/` klienta —
   ma powstać `Interface/AddOns/NavigatorRec/` z plikiem `NavigatorRec.toc`.
2. Uruchom grę i wpisz `/nr`.
   Po aktualizacji ze starszej wersji uruchom grę ponownie: `/reload` nie wczyta
   nowych plików.
3. Jeśli licznik znanych receptur pokazuje `0`, otwórz okno swojej profesji
   (np. Gotowanie) — skan okna rzemiosła wykrywa receptury niezależnie od książki
   zaklęć. Wynik `/nr scan` pokaże, które źródło zadziałało.

## Polecenia

| Polecenie | Działanie |
|---|---|
| `/nr` | otwiera / zamyka okno |
| `/nr prof <nazwa>` | otwiera z wybraną profesją, np. `/nr prof alchemy` |
| `/nr search <tekst>` | wyszukuje recepturę |
| `/nr mode mine\|all` | przełącza widok: moje profesje / wszystkie |
| `/nr gather [herb\|mine\|smelt\|skin\|lock] [map]` | zakładka „Zbieranie i zamki"; z `map` od razu na mapie |
| `/nr train [riding\|mounts\|<profesja>]` | zakładka „Nauka", np. `/nr train first aid` |
| `/nr scan` | skanuje książkę zaklęć i okno rzemiosła, wypisuje diagnostykę |
| `/nr known [clear]` | liczba znanych receptur; `clear` czyści zapis tej postaci |
| `/nr map all\|sel\|off` | tryb pinów: wszystkie / tylko wybranej receptury / wyłączone |
| `/nr tipbg [auto\|on\|off]` | tło tooltipów gry; bez argumentu wypisuje diagnostykę, a z pokazanym tooltipem także geometrię |
| `/nr coords on\|off` | panel współrzędnych na mapie |
| `/nr lang pl\|en` | język interfejsu |
| `/nr minimap` | pokazuje / ukrywa przycisk minimapy |
| `/nr reset` | przywraca domyślną pozycję okna |
| `/nr stats` | statystyki bazy |
| `/nr help` | lista poleceń |

Działa też pełna nazwa `/navigatorrec` oraz aliasy `profesja`, `szukaj`, `tryb`,
`skan`, `jezyk`, `pomoc`.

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

Wersja 1.4.0: `python tests/run.py` (Lua 5.1, `pip install lupa`) — 3651 kontroli,
0 błędów. Atrapa API nie zastępuje
gry: wersja 1.4.0 nie była uruchamiana w prawdziwym kliencie.

Poniższe wyniki dotyczą wersji 1.1.3 i nie były powtarzane:

- Składnia Lua wszystkich plików (w tym `Data.lua`, 967,8 KB) — bez błędów.
- Zgodność z Lua 5.1 (klient 3.3.5a): skan konstrukcji niedostępnych w 5.1
  (`goto`, `table.unpack`, `//`, `io`/`os`/`require`) — brak trafień.
- Wykonanie kodu na mocku API WoW: **868 kontroli, 0 błędów** (w wariantach
  bez metod tła: 817), w pięciu wariantach środowiska (domyślnym, bez
  `hooksecurefunc`, bez `SetBackdrop`, bez fontów z szablonów FrameXML oraz ze
  wszystkimi brakami naraz).
  Testy działają pod Lua 5.3 (fengari), więc zachowanie specyficzne dla 5.1
  jest sprawdzane osobno.
- Test mutacyjny: **141 celowych uszkodzeń** (usunięte resolvery tooltipa,
  dopasowanie linku po tekście nazwy, `SetSpell` traktujący indeks spellbooka
  jak ID receptury, zły krok i odwrócony kierunek kółka myszy, brak
  `EnableMouseWheel`, zepsuty `OnVerticalScroll`, domyślny krok strzałek paska,
  brak resetu przewijania, brak odświeżenia po zmianie języka, surowe `#0`
  w odkryciu, usunięta preferencja strefy w `GetBestSpot`, piny z widoku całej
  instancji na piętrach, usunięta alfa i ostrzeżenie pinu, `%d` w tłumaczeniu,
  globalne `tinsert`, skan książki ignorujący linki `spell:` albo `enchant:`,
  `IsKnown` ignorujący wynik skanu, skan bez przebiegu `IsSpellKnown`, `IsKnown`
  odpytujący klienta przy każdym wywołaniu, porzucona profesja z rankiem 0
  zaliczona do „moich", wykrywanie profesji bez książki zaklęć,
  wyłączona transliteracja, widok „moje" pokazujący wszystkie profesje, licznik
  bez znanych receptur, brak komunikatu o niewykrytych profesjach, ikona
  zaklęcia z `GetSpellTexture` zamiast `GetSpellInfo`, tooltip dociągania
  danych zostający na ekranie, własny tooltip bez tła / z przezroczystym tłem /
  bez obramowania / bez tekstu / bez pokazania napisów / bez dopasowania
  rozmiaru / bez dzielenia tekstu z nową linią, przycisk minimapy nigdy nie
  pokazany albo z wpisanym na sztywno poziomem 8 i strata `MEDIUM`, błąd
  modułu przerywający inicjalizację, tooltip przedmiotu bez nazwy z bazy albo
  bez treści z klienta, ramka pomocnicza zostająca na ekranie po odczycie,
  skan okna rzemiosła nie pomijający cudzej profesji (link), wiersze-nagłówki
  okna rzemiosła traktowane jak receptury, skan okna rzemiosła bez linku
  wytwarzanego przedmiotu albo bez dopasowania po nazwie wiersza, oznaczanie
  wszystkich receptur o wspólnym przedmiocie, link receptury czytany tylko jako
  `spell:` (bez `enchant:`), okno rzemiosła nie oznaczające profesji gracza,
  dopasowanie po nazwie wiersza bez ograniczenia do profesji okna, pusty skan
  kasujący wcześniej potwierdzone receptury, nazwy z książki wyłączane, gdy
  w książce jest jakikolwiek link, `ScanAll` bez skanu okna rzemiosła, ponowka
  przy pustym stanie nigdy nie skanująca, otwarcie okna addona nie ponawiające
  skanu, znane receptury nie zapisywane w `SavedVariables`, zapis wczytujący ID
  spoza bazy receptur, `/nr known clear` nie usuwający zapisu postaci, zapis
  znanych receptur wspólny dla wszystkich postaci, diagnostyka `/nr scan` bez
  stanu okna rzemiosła albo bez ostrzeżenia o zawężonej liście, wiersze
  oznaczone przez klienta jako nieznane receptury trafiające do znanych, każdy
  wiersz okna rzemiosła uznany za nieznaną recepturę, diagnostyka `/nr scan` bez
  ostrzeżenia o pominiętych nieznanych wierszach, okno rzemiosła bez nazwy
  profesji (`UNKNOWN`) skanowane mimo wszystko, dopasowanie po nazwie wiersza,
  gdy nazwa profesji jest bazie nieznana, diagnostyka `/nr scan` bez ostrzeżenia
  o niegotowym oknie, brak tła tooltipa uznany za widoczne, podkład w tej samej
  warstwie co tooltip albo bez kotwic, podkład w zarezerwowanej warstwie
  `WORLD` nad tooltipem w `BACKGROUND`, brak sprawdzenia warstwy po jej
  ustawieniu, odwrócony warunek warstwy, podkład pokazany dla ukrytego
  tooltipa, odmowa warstwy przerywająca budowę podkładu, błąd `GetBackdrop`
  albo `GetBackdropColor` uznany za brak tła, wcięcie kotwic 12 px zamiast 2,
  własny rozmiar podkładu zamiast kotwic, linie obramowania w `OVERLAY` albo
  4 px grubości, brak wskazówki o trybie `on` przy widocznym tle, wskazówka
  o trybie `on` bez tła, brak wskazówki o trybie `auto` w trybie `off`, tło
  podkładu z pliku MPQ albo w warstwie
  `OVERLAY`, tryby `on`/`off` bez skutku, `/nr tipbg` bez diagnostyki, domyślny
  tryb `on`, odwrócony warunek „linia poniżej ramki" w geometrii, werdykt
  geometrii zawsze albo nigdy, ukryty region albo tekstura liczone jako ostatnia
  linia, najwyższa linia zamiast najniższej, wybór ostatniej linii po górze
  regionu, brak podpowiedzi albo podpowiedź przy pokazanym tooltipie, ukryty
  tooltip mierzony jak pokazany, brak komunikatu o nieudanym odczycie regionów,
  brak raportu o podkładzie albo prostokąt podkładu wzięty z tooltipa, warstwa
  podkładu zawsze nieznana, liczba linii zawsze nieznana, góra i dół ramki albo
  dół i lewo linii wypisane odwrotnie, tekst ostatniej linii nieucięty, ucięty
  do 5 bajtów, ucięty w środku znaku UTF-8 albo bez transliteracji, błąd
  `GetRegions`, odczytu prostokąta albo `IsShown` przerywający komendę, `%d`
  w liczbie linii) —
  **wszystkie 141 wykrytych**.
- Audyt nazw API względem katalogu funkcji i metod wyekstrahowanego z silnika
  3.3.5a: wszystkie użyte funkcje globalne, metody ramek i tooltipa, szablony
  `CreateFrame`, obiekty fontów, zdarzenia i handlery skryptów istnieją
  w 3.3.5a. Jedyny wyjątek to `hooksecurefunc`, którego nie ma w tym katalogu —
  funkcja jest używana przez inne addony 3.3.5a, a kod addona ma własny
  zamiennik na wypadek jej braku. Ikony zaklęć bierzemy z `GetSpellInfo`
  (trzecia wartość), bo `GetSpellTexture` w 3.3.5a przyjmuje indeks książki
  zaklęć i typ książki (`SpellBookFrame.lua`), a nie ID zaklęcia.
- Twarde kontrole integralności w generatorze: receptura bez efektu,
  nieistniejący przedmiot / NPC / quest, NPC bez punktu głównego, punkt główny
  oznaczony jako przybliżona strefa albo leżący na kontynencie, współrzędne
  poza mapą, obszar bez danych. Przy naruszeniu budowa kończy się kodem 1
  i **nie zapisuje** `Data.lua`.
- Przebudowa bazy jest deterministyczna: ponowny build daje plik identyczny
  co do bajtu.
- Strefy i punkty (1.2.0): dla 728 NPC ze spawnem w świecie gry strefa zgadza się
  z terenem w 728 przypadkach, a punkt ze spawnem AzerothCore (do 1,5% mapy)
  w 724. Pozostałe 4 (Zixil, który wędruje, i trzy kucharki święta Pielgrzyma) są
  w dobrej strefie. Porównanie z ARL z wersji 1.1.3 nie było powtarzane.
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
- Współrzędne gracza pochodzą z `GetPlayerMapPosition` (w 3.3.5a nie ma
  `UnitPosition`) — gdy gracz nie jest na wyświetlanej mapie, panel pokazuje
  „Ty: poza tą mapą”.
- W tej bazie żaden sprzedawca wydarzenia nie sprzedaje receptury (0 wpisów),
  więc oznaczenie „tylko podczas wydarzenia” nie ma na czym się objawić.
- Nazwy receptur i przedmiotów pochodzą z klienta gry (`GetSpellInfo`,
  `GetItemInfo`); nazwy NPC, stref i wydarzeń są w bazie po angielsku.
- Okno rzemiosła w stockowym kliencie 3.3.5a pokazuje wyłącznie receptury, które
  zna gracz — tak wynika z FrameXML 3.3.5a (brak obsługi wierszy nieznanych
  receptur) i z opisów `GetTradeSkillInfo`. Gdyby zmodyfikowany klient albo
  serwer dodał do tej listy receptury nieznane i nie oznaczył ich własnym typem
  wiersza, addon uznałby je za znane; w takim przypadku `/nr known clear`
  czyści zapis tej postaci.
- Zapis znanych receptur zakłada, że receptury zna się na stałe. Porzucenie
  profesji w 3.3.5a usuwa jej receptury, ale addon nie cofa tego w zapisie —
  po porzuceniu profesji użyj `/nr known clear`, żeby wyczyścić zapis tej postaci.

- Tło pod tooltipem gry obejmuje `GameTooltip` i `ItemRefTooltip`; tooltipy
  porównania przedmiotów (`ShoppingTooltip1..3`) i inne ramki tooltipów klienta
  nie są objęte. Tryb `auto` wykrywa brak `Backdrop` oraz kolor tła z `alpha 0`;
  nie wykryje przezroczystej tekstury tła w MPQ (wtedy `GetBackdrop` zwraca
  poprawne tło) — w takim przypadku pomaga `/nr tipbg on`, a diagnostyka
  `/nr tipbg` sama to podpowiada.
- Podkład leży w warstwie niższej niż tooltip i addon sprawdza to po każdym
  ustawieniu warstwy. Gdy klient odmówi zmiany warstwy albo tooltip jest
  w najniższej przypisywalnej warstwie (`BACKGROUND`) lub w warstwie spoza
  listy 3.3.5a, podkład nie jest pokazywany — nigdy nie zasłania tekstu
  tooltipa. Podkład znika razem z tooltipem, także gdy ten ukryje inny addon.
- Pomiar geometrii w `/nr tipbg` działa tylko dla tooltipa pokazanego w chwili
  wpisania komendy; na ukrytym prostokąty są nieaktualne, więc addon wypisuje
  wtedy podpowiedź. Pomiar jest wyłącznie diagnostyczny — niczego nie zmienia
  w rysowaniu tooltipa ani w podkładzie.

- Zbieranie: progi i szanse na punkt pochodzą z reguł AzerothCore (wymagany
  poziom +25 / +50 / +100). Serwer może mieć własne szanse. Liczby punktów to
  wszystkie możliwe miejsca, a nie to, co stoi w danej chwili. Punkty w lochach
  są tylko policzone, bez pinów.
- Nauka: progi i ceny pochodzą z AzerothCore, a ceny są bez zniżki za reputację.
  W pięciu miejscach baza podaje inny poziom postaci niż gra, więc są poprawione
  ręcznie (`LEVELS` w `tools/build_train.py`): Mining 40 i 55, Herbalism 40 oraz
  ostatnia ranga Blacksmithing i Jewelcrafting 65. Serwer może mieć własne
  wymagania; rozstrzyga okno trenera.
- Reputację u sprzedawcy wierzchowca addon odczytuje z panelu reputacji. Gdy
  frakcji tam nie widać (zwinięta grupa), pokazuje ją jako brakującą.

## Regeneracja bazy

```bash
python3 tools/build_db.py \
  --tdb <TDB_full_world_335.sql> \
  --dbc <katalog z plikami *_dbc.sql> \
  --dbc-bin <katalog z WorldMapArea.dbc i DungeonMap.dbc> \
  --out NavigatorRec/Data.lua --cache .cache
```

Potem strefy z danych terenu (`--check` tylko raportuje):

```bash
python3 tools/fix_zones.py \
  --sql <katalog z creature.sql i gameobject.sql AzerothCore> \
  --areas <AreaTable 3.3.5 jako CSV> --maps <katalog na kafle terenu>
```

Zbieranie i zamki (`GatherData.lua`):

```bash
python3 tools/build_gather.py \
  --sql <db_world AzerothCore> --dbc <pliki .dbc> --maps <katalog na kafle terenu>
```

Progi profesji, Riding i wierzchowce (`TrainData.lua`):

```bash
python3 tools/build_train.py \
  --sql <db_world AzerothCore> --dbc <pliki .dbc> --maps <katalog na kafle terenu>
```

Kolejność receptur w linkach profesji (`Links.lua`):

```bash
python3 tools/build_links.py --dbc <SkillLineAbility.dbc>
```

Opcjonalny `--arl <katalog ARL>` włącza wyłącznie walidację (porównanie stref,
współrzędnych, liczby receptur i progów) — żadne dane ARL nie trafiają do
wyniku. Przebudowa jest deterministyczna: ten sam zestaw źródeł daje plik
identyczny co do bajtu. Generator kończy się kodem 1 i nie zapisuje pliku, jeśli
kontrola integralności wykryje naruszenia.

## Licencja

Kod addona: **GNU GPL v2** (`LICENSE`). Baza danych `Data.lua` jest pochodną
źródeł opisanych w `CREDITS.md`.
