# CLAUDE.md — Level Trader

Rozmawiamy po polsku.

## Wersjonowanie

- Każda zmiana eksperta to nowa wersja w nowym pliku: `Level_Trader_vNN.mq5` (kopia poprzedniej wersji + zmiany).
  Starych plików nie nadpisujemy. Ostatnia wersja: **v10**.
- Historia zmian tylko w `Level_Trader_CHANGELOG.md` (wpis `### vNN`), **nie w komentarzach kodu**. W nagłówku pliku
  `.mq5` jest ogólny opis działania eksperta („JAK DZIAŁA EKSPERT”) — aktualizować go, gdy zmienia się działanie.
- `#property` (jak Grid Trader): `copyright "https://www.mql5.com/en/users/investingtrek"`,
  `link "https://www.mql5.com/en/users/investingtrek/seller"`, `version "1.0"`, `icon "InvestingTrek.ico"`
  (plik `.ico` w katalogu głównym repo, musi leżeć obok `.mq5` przy kompilacji). `#property description` bez numeru
  wersji roboczej.

## Ekspert

- Siatka poziomów kupna od szczytu (cała historia / N świec / ręcznie) co `Level_StepPct` % ceny szczytu albo
  `Level_StepPoints` punktów, `Level_Count` poziomów. Jedynym wyzwalaczem jest spadek ceny do poziomu:
  Buy Limit (`ENTRY_PENDING`) albo kupno rynkowe (`ENTRY_MARKET`). TP = poziom wyżej (`TP_LevelsUp`), najwyższy = szczyt.
  Po TP poziom wraca do gry. Jedna pozycja na poziom. Konto musi być typu hedging.
- Filtry i hedge przeniesione z Grid Trader TMS Piramidowanie v77 (repo Grid-Trader-Piramid-na-Git): reżim EMA
  (`EmaFilter_*`, wspólny z hedgem), SuperTrend filtra (`ST_Filter_*`, domyślnie D1), hedge tylko w trybie EMA
  (`Hedge_*`, bez SuperTrenda hedga), blokada po ręcznym zamknięciu — zmienna globalna `LT<magic>_HLOCK`.
- Kapitał EA (od v03, jak Wave Trader): sekcja inputów „Kapitał dla EA” na górze — `Capital_Pct` (% konta) i
  `Risk_Base` (balans / equity); `CapPct()`, `RiskCapital()`, też start krzywej kapitału.
- Ryzyko bez SL: do historycznego obsunięcia × 1,1 albo zadanego (`Risk_DropMode`, `RiskDropPct()`), jak Grid Trader v70.
- Komentarze zleceń i pozycji: `LT L<poziom> M<Magic>`, hedge `LT Hedge EMA<okres> M<Hedge_Magic>`. Odbudowa po
  restarcie czyta ` L<n>` — nie zmieniać tego znacznika. Obiekty: panele `LT1_`–`LT3_`, linie `LT<magic>_LN_`,
  zmienne paneli `LT<magic>_LT<n>_…`.
- Panele (wzór Grid Trader): USTAWIENIA, POZYCJE (tabela poziomów z ryzykiem poziomu i narastającym, ryzyko portfela,
  hedge, PO ZDJĘCIU HEDGA; od v02 wykres krzywej kapitału EA na tle ceny — `BuildEquityRows`, `EqRender`, jak Grid
  Trader), RYNEK / HEDGE.
- Zmiana inputów nie przeładowuje EA (globalne zostają) — stan zależny od inputów zerować w `OnInit` (od v05:
  `g_levelCount`, `g_peakBar` przed `UpdatePeak(true)`).
- Od v06: przeliczenie siatki usuwa wszystkie zlecenia EA i stawia nowe (`g_regrid`); auto-przesunięcie szczytu dopiero
  o `High_RegridPct` % (domyślnie 1). Domyślnie: lot 0.001, 10 poziomów co 2,5 %, ryzyko do spadku zadanego 45 %.
- Od v07: w `OnInit` zlecenia od nowa tylko po zmianie inputów siatki (podpis `GridInputsSig` w zmiennej terminala
  `LT<magic>_GSIG`) albo przesunięciu szczytu — nie przy zmianie TF / restarcie.
- Od v08: zdjęcie EA (REMOVE, CHARTCLOSE, TEMPLATE) usuwa zlecenia (`DeleteOrdersOnRemove`), Alert gdy się nie uda.
- Od v09: `Market_OnDropOnly` — kupno rynkowe poziomu nad ceną tylko po spadku do strefy, raz po starcie / przeliczeniu
  i po zdjęciu blokady (`g_lastZone`, `g_mktOK`); symulacja `ANALIZA/lt_fill.py` (`fill`, `regrid_pct` w `lt_sim.sim`).
- Od v10: wynik zrealizowany i krzywa kapitału liczą transakcje po pozycji (`DEAL_POSITION_ID` wejścia z Magic /
  Hedge_Magic — `EaPositionIds`, `DealOwner`), więc także zamknięcia ręczne, na SL, SO, innym programem.
- Dziennik: każde `Print` zaczyna się od `SrvTs()` — data i godzina serwera.
- W środowisku Claude nie ma kompilatora MQL5: kodu nie da się skompilować, trzeba to zaznaczać.
- Symulator siatki: `ANALIZA/lt_sim.py` (US100 H1, dane z repo Grid-Trader-Piramid-na-Git albo `LT_DANE`), przegląd
  szerokości `ANALIZA/lt_szerokosc.py`, raport `ANALIZA/RAPORT_US100_v02_SZEROKOSC_SIATKI.md` (krok 2–2,5 %, głęb. 40 %);
  % ryzyka na poziom do spadku 45 %: `ANALIZA/lt_ryzyko45.py`, `ANALIZA/RAPORT_US100_v04_RYZYKO_DO_45.md` (2 % na poziom).
- Wspólne konto z Grid Traderem (2026-12-11): `ANALIZA/lt_gt_wspolne_konto.py` — GT (Bounce na Renko 0,25 % z BES)
  i LT (krok 2,5 %) liczą lot od jednego salda konta (`lt_sim.sim(bal_fn=...)`, w `gt45` opcja `Kapital_Fn`),
  iteracja do punktu stałego; raport `ANALIZA/RAPORT_US100_GT_LT_WSPOLNE_KONTO.md`. Trzy EA (GT H1 Bounce + BES, GT Renko
  0,25 % FTC, LT): `ANALIZA/lt_gt3_wspolne_konto.py`, raport `ANALIZA/RAPORT_US100_3EA_WSPOLNE_KONTO.md`.
