# Level Trader — historia zmian

Expert Advisor dla MetaTrader 5 (MQL5), plik `Level_Trader_vNN.mq5`. Zależności: `<Trade\Trade.mqh>` i od v02 `<Canvas\Canvas.mqh>`.

## Opis strategii

EA rozstawia od szczytu siatkę poziomów kupna w równych odstępach (% ceny szczytu albo punkty). Na każdym wolnym
poziomie pod ceną stoi zlecenie Buy Limit (albo EA kupuje rynkowo, gdy cena dojdzie do poziomu — bez zleceń).
Każda pozycja ma od razu Take Profit na poziomie wyżej; najwyższy poziom — na szczycie. Gdy pozycja sprzeda się na
TP, poziom jest wolny i EA znów stawia na nim zlecenie. Innego wyzwalacza niż spadek ceny do poziomu nie ma.

---

### v10 (2026-12-17)

- **Wynik zrealizowany EA liczony po pozycjach, nie tylko po magic transakcji.** Do zysku zrealizowanego (panel
  POZYCJE: „Zrealizowany (longi)”, TP / inne, hedge) i do krzywej kapitału EA wchodzą teraz wszystkie pozycje otwarte
  przez EA — transakcja wejścia z `Magic` (longi) albo `Hedge_Magic` (hedge) — także gdy zamknięto je inaczej niż
  przez EA: ręcznie z terminala, na TP / SL ustawionym ręcznie, stop outem albo innym programem (transakcja zamykająca
  ma wtedy zwykle magic 0 i dotąd była pomijana). Przynależność rozstrzyga `DEAL_POSITION_ID` (`EaPositionIds`,
  `DealOwner`); transakcje z magic EA bez znanej pozycji wejścia liczą się jak dotąd.
- Zamknięcia nie na TP (ręczne, SL, SO) trafiają do „zamknięte inaczej”.
- Do wyniku w panelu doliczana jest też opłata `DEAL_FEE` (jak w krzywej kapitału).
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v09 (2026-12-08)

- **Kupno rynkowe poziomu tylko po spadku** — nowy input `Market_OnDropOnly` (domyślnie true). Kupno rynkowe
  wolnego poziomu tuż nad ceną (`Pending_FillCurrent` albo `Entry_Mode = ENTRY_MARKET`) jest dozwolone tylko, gdy
  cena zeszła do strefy z góry (strefa głębsza niż przy poprzednim sprawdzeniu), raz po starcie / przeliczeniu siatki
  i raz po zdjęciu blokady (filtr, hedge, czas, spread). Wzrost do wyższej strefy zamyka okno, więc przy wzroście
  przez puste poziomy EA ich nie dokupuje — dostaną Buy Limit, gdy cena będzie nad nimi, i aktywują się po spadku.
  Stan: `g_lastZone`, `g_mktOK`, `g_wasBlocked` (zerowane w `OnInit` i po przeliczeniu siatki). false = jak v08.
- Panel USTAWIENIA: „+ kupno rynkowe poziomu nad ceną (po spadku)”.
- Symulacja `ANALIZA/lt_fill.py` (US100 H1 2010–2026, krok 2,5 %, 10 poziomów, stały lot, próg szczytu 1 %):
  kupna rynkowe są rzadkie (bez hedga 5 w 16 lat przy „zawsze”, 1 przy „po spadku”; z hedgem 8 / 3) — zysk, MaxDD
  i P/DD praktycznie bez zmian (bez hedga 6132 / 6118 / 6113 pkt rocznie przy zawsze / po spadku / wyłączone,
  P/DD 2,69 we wszystkich; z hedgem P/DD 3,17 / 3,10 / 3,36). Opcja porządkuje zachowanie, nie zmienia wyniku.
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v08 (2026-12-08)

- **Zdjęcie EA z wykresu usuwa zlecenia oczekujące** (`DeleteOrdersOnRemove` = true, domyślnie) przy każdym
  sposobie zdjęcia: usunięcie z listy ekspertów (REASON_REMOVE), zamknięcie wykresu (REASON_CHARTCLOSE), wczytanie
  szablonu (REASON_TEMPLATE) — dotąd tylko REASON_REMOVE. Zmiana TF, inputów i zamknięcie terminala zlecenia zostawiają.
- Gdy usunięcie się nie uda (handel algorytmiczny wyłączony, błąd serwera), EA podaje w dzienniku i w Alercie, ile
  zleceń zostało do usunięcia ręcznie (`CountEAPending`).
- Przy zdjęciu EA usuwana jest też zmienna podpisu siatki `LT<magic>_GSIG`.
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v07 (2026-12-08)

- **Zmiana timeframe’u wykresu nie przestawia zleceń.** MT5 woła `OnDeinit` / `OnInit` także przy zmianie TF lub
  symbolu wykresu (REASON_CHARTCHANGE) — v06 usuwał wtedy wszystkie zlecenia i stawiał nowe. Teraz w `OnInit` EA
  porównuje podpis inputów siatki (`GridInputsSig`: źródło szczytu, TF / świece / cena ręczna, przesuwanie za
  szczytem, tryb i wielkość kroku, liczba poziomów, TP, `High_RegridPct`) z zapisanym w zmiennej terminala
  `LT<magic>_GSIG`. Zlecenia od nowa tylko, gdy podpis się zmienił albo szczyt siatki się przesunął; zmiana TF,
  restart terminala i zmiana innych inputów zostawiają zlecenia, które stoją na cenie i TP bieżącej siatki
  (`ScanLevels` jak dotąd usuwa tylko niezgodne, a zmiana lota przestawia pojedyncze zlecenie).
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v06 (2026-12-08)

- **Przeliczenie siatki = nowe zlecenia.** Po każdym przeliczeniu siatki (start EA, zmiana inputów, przesunięcie
  szczytu) EA usuwa wszystkie swoje zlecenia Buy Limit (`DeleteAllPending`, flaga `g_regrid`) i w tym samym ticku
  stawia nowe na nowych poziomach (z aktualnym lotem i TP). Dziennik: „SIATKA przeliczona … usunięto N starych zleceń”.
- **Próg automatycznego przeliczenia** `High_RegridPct` (domyślnie 1 %): siatka idzie za nowym szczytem dopiero,
  gdy przebije on szczyt siatki o co najmniej x % (niższy szczyt — też o x % i tylko bez otwartych longów); 0 = każda
  zmiana jak dotąd. Szczyt dalej sprawdzany raz na świecę H1. Panel USTAWIENIA: wiersz „Przeliczenie siatki”
  z ceną progu.
- **Nowe ustawienia domyślne**: stały lot `StartLots` 0.001, `Level_Count` 10, `Level_StepPct` 2.5 (głębokość
  25 %), ryzyko liczone do spadku zadanego `Risk_DropMode = RDROP_SET`, `Risk_DropPct` 45.
- Otwarte pozycje zachowują TP nadany przy wejściu (EA nie modyfikuje TP pozycji przy przeliczeniu siatki).
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v05 (2026-12-08)

- **Poprawka: zmiana inputów siatki bez przeładowania EA.** Przy zmianie inputów (REASON_PARAMETERS) MT5 woła tylko
  `OnDeinit` / `OnInit`, a zmienne globalne zostają z poprzedniego startu. `UpdatePeak(true)` przebudowywał siatkę
  tylko przy zmianie szczytu albo `g_levelCount == 0`, więc nowa `Level_Count` (a także krok, tryb kroku i loty
  z mnożników) nie działała: panel pokazywał starą liczbę poziomów z dopiskiem „z N — reszta poniżej zera”.
  `OnInit` zeruje teraz `g_levelCount` i `g_peakBar` przed wyznaczeniem szczytu — siatka liczona od nowa z inputów.
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v04 (2026-12-08)

- **Poprawka rozcinania kolumn w tabelach paneli** (np. „Ryz yko” / „187 .66” w tabeli POZIOMY): wiersz dłuższy niż
  60 znaków jest rysowany kilkoma etykietami (OBJ_LABEL ucina po 63 znakach). Pozycja kolejnego kawałka była liczona
  z `TextGetSize` × korekta DPI kalibrowana na tytule w Arial Bold, co dla Consolas rozjeżdżało się o kilka pikseli —
  kawałek po 60. znaku stał z przerwą. Teraz kawałek k stoi na x + k × 60 × szerokość znaku, a szerokość znaku
  czcionki paneli jest mierzona z `OBJPROP_XSIZE` narysowanego pełnego kawałka (`g_lblCharW`; do pierwszego pomiaru
  `TextGetSize` × korekta). Czcionka proporcjonalna (Arial Bold) — jak dotąd.
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v03 (2026-12-08)

- **Sekcja „Kapitał dla EA” na górze okna inputów** (jak Wave Trader): `Capital_Pct` — jaki % kapitału konta
  (1..100, liczba całkowita) należy do tego EA, i `Risk_Base` — kapitał konta = balans albo equity (przeniesiony
  z sekcji „Ryzyko portfela”). Zastępuje `Risk_CapitalPct` z v01–v02 (stare pliki .set trzeba poprawić).
- Kapitał EA (`CapPct()`, `RiskCapital()`) wyznacza lot z ryzyka, limit łącznego ryzyka, % kapitału w tabeli
  poziomów, equity EA w panelach i — nowość — **start krzywej kapitału** w panelu POZYCJE (dotąd cały balans konta).
- `OnInit`: `Capital_Pct` poza 1..100 zatrzymuje EA (`INIT_PARAMETERS_INCORRECT`).
- Nie kompilowane (brak kompilatora MQL5 w środowisku Claude).

### v02 (2026-12-08)

- **Wykres krzywej kapitału w panelu POZYCJE** (port z Grid Trader v77, sekcja „KRZYWA KAPITAŁU” pod WYNIKIEM):
  kapitał EA (balans bez wyniku EA + skumulowany wynik transakcji longów i hedga, koszty, ostatni punkt z otwartymi
  pozycjami) i cena instrumentu, oba w % od początku zakresu; oś % po lewej, kwoty kapitału i ceny po prawej.
  Przyciski zakresu Całość / 2 lata / 1 rok / Od 1.01 / 6 mies. i Ukryj / Pokaż w nagłówku sekcji (stan zapamiętany
  w zmiennych `LT<magic>_LT2_R` / `_H`). Obraz `CCanvas` (zasób `LTEQ<magic>`), przycinany przy przewijaniu panelu;
  panel z wykresem ma min. 460 px szerokości. W testerze bez wizualizacji wykres nie jest liczony.
- Nowe inputy (sekcja paneli): `EqChart_Show`, `EqChart_HeightPx`, `EqChart_CapColor`, `EqChart_IdxColor`.
- Nowa zależność: `<Canvas\Canvas.mqh>`. Mechanika handlu bez zmian.
- Nieskompilowane (w środowisku Claude nie ma kompilatora MQL5).

### v01 (2026-12-08)

Pierwsza wersja.

- **Siatka:** szczyt z całej historii (D1 / W1 / MN1 — ten TF, który ma najdłuższą historię), z N świec wybranego TF
  albo wpisany ręcznie (`High_Mode`). Poziom i = szczyt − i × krok; krok `Level_StepPct` % ceny szczytu albo
  `Level_StepPoints` punktów; `Level_Count` poziomów (do 500). Szczyt liczony raz na świecę H1: wyższy przesuwa siatkę
  w górę (`High_FollowNewHigh`), niższy tylko bez otwartych longów (poziomy pozycji muszą zgadzać się z siatką).
- **Wejście (`Entry_Mode`):** zlecenia Buy Limit na wolnych poziomach pod ceną (`Pending_Ahead` — na ilu najbliższych,
  0 = wszystkich; `Pending_FillCurrent` — wolny poziom, pod którym już stoi cena, kupowany rynkowo) albo kupno rynkowe,
  gdy Ask stoi w przedziale (poziom i+1, poziom i] przy wolnym poziomie i. Jedna pozycja na poziom; zlecenie z nieaktualną
  ceną, TP albo lotem jest usuwane i stawiane od nowa.
- **Wyjście:** TP na poziomie `TP_LevelsUp` wyżej (domyślnie 1), górne poziomy — na szczycie.
- **Wolumen (`Lot_Mode`):** lot standardowy × mnożnik poziomu (`Lot_Multipliers` — lista po przecinku, ostatni
  powtarzany; `Lot_GrowthPct` — wzrost mnożnika o x % na poziom) albo lot z % ryzyka kapitału EA do poziomu obsunięcia
  (`Risk_PercentPerLevel` × mnożnik), `Risk_MaxLots`, `Risk_AllowMinLot`.
- **Ryzyko:** kapitał EA = balans / equity × `Risk_CapitalPct`; poziom ryzyka bez SL = historyczne obsunięcie × 1,1
  albo zadane `Risk_DropPct` (`Risk_DropMode`, jak Grid Trader v70), liczone od najwyższego z: szczyt siatki, Ask,
  najwyższe wejście longa (poziomy pod tym dnem — od wejścia). Opcjonalny limit łącznego ryzyka
  (`Risk_UseTotalLimit`, `Risk_MaxTotalPct`): otwarte ryzyko + ryzyko kolejnych poziomów od najbliższego w dół —
  poziom, który się nie mieści, i wszystkie niżej czekają.
- **Filtry (z Grid Trader v77):** reżim EMA (`EmaFilter_*`: EMA250 LOW D1, próg górny +2 %, potwierdzenia świec,
  próg awaryjny intrabar, odtwarzanie stanu z historii), SuperTrend filtra (`ST_Filter_*`, domyślnie D1 10 × 3,5),
  okno czasu i spread. EMA, ST i hedge blokują nowe wejścia; zlecenia oczekujące są wtedy usuwane albo zostają
  (`Blocked_Orders`). Czas i spread tylko wstrzymują nowe wejścia.
- **Hedge na EMA (z Grid Trader v77, tryb „tylko EMA”):** SELL `Hedge_Ratio` × longi w reżimie spadkowym albo na luce,
  rebalans za longami (TP zmniejsza hedge), zdjęcie po potwierdzonym powrocie nad próg górny albo intrabar
  (`Hedge_ExitIntrabar`), powrót po kolejnym zamknięciu pod średnią; blokada po ręcznym zamknięciu (`LT<magic>_HLOCK`,
  przetrwa restart), `Hedge_BlockLongs`, `Hedge_AutoExit`.
- **Panele (wzór Grid Trader):** USTAWIENIA (instrument, siatka, wielkość pozycji, ryzyko, filtry, stan wejść),
  POZYCJE (wynik z historii — TP / inne / otwarte / hedge; tabela poziomów: cena, TP, lot, stan POZ / ZLEC, wynik,
  ryzyko poziomu do poziomu ryzyka, narastająco i % kapitału, przy hedgu kolumna „Do hdg”; znaczniki Ask i poziomu
  ryzyka w tabeli; RYZYKO PORTFELA: hist. obsunięcie i poziom ryzyka, ryzyko otwarte i pełnej siatki — oba także do
  hist. DD, limit, depozyt pełnej siatki na dnie, potrzebna gotówka, zapas; wiersz hedga i sekcja PO ZDJĘCIU HEDGA),
  RYNEK / HEDGE (cena wobec siatki, reżim EMA, SuperTrend, hedge). Przeciągane, zwijane, przewijane, pozycja
  zapamiętana. Linie poziomów na wykresie (wolny / zlecenie / pozycja), szczyt i poziom ryzyka.
- Wymaga konta hedging (OnInit kończy się błędem na netting). `DeleteOrdersOnRemove` — usunięcie zleceń przy zdjęciu EA.
- Nieskompilowane (w środowisku Claude nie ma kompilatora MQL5).
