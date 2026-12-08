# Level Trader v04 — % ryzyka na poziom przy ryzyku liczonym do spadku 45 % od szczytu

Data: 2026-12-08. Skrypt: `ANALIZA/lt_ryzyko45.py` (symulator `ANALIZA/lt_sim.py`, parametry `risk_pct`,
`risk_dd`, `cap0`, `equal_lot`).

## Ustawienia EA, których dotyczy test

- `Lot_Mode = LOT_RISK`, `Risk_PercentPerLevel` = szukane %, `Lot_Multipliers = "1"`, `Lot_GrowthPct = 0`,
- `Risk_DropMode` = obsunięcie zadane, `Risk_DropPct = 45`,
- `Level_StepPct = 2`, `Level_Count = 20` (głębokość 40 %), `Risk_Base` = balans, `Capital_Pct = 100`.

Lot poziomu w EA (`PlannedLots`): kapitał EA × `Risk_PercentPerLevel` % / (cena poziomu − szczyt × 0,55), liczony
co godzinę z bieżącego balansu. Każdy poziom ma to samo ryzyko pieniężne do −45 %, więc **pełna siatka przy spadku
o 45 % od szczytu traci 20 × `Risk_PercentPerLevel` % kapitału**. Głębsze poziomy dostają większy lot (bliżej
poziomu −45 %): przy szczycie 31 616 lot poziomu 20 jest ok. 8,6 × większy niż poziomu 1.

## Założenia symulacji

- US100 H1, 2010-09-01 – 2026-10-20 (16,1 roku), kapitał startowy 10 000, 1 lot = 1 jedn. waluty na punkt,
  kapitalizacja (lot z bieżącego balansu), lot ciągły — bez zaokrąglenia do kroku lota brokera.
- Spread 1,5 pkt przy 26 000, rolowanie kwartalne; bez swapu dziennego.
- Wejścia jak w EA: Buy Limit + kupno rynkowe bieżącego poziomu (`Pending_FillCurrent`), TP poziom wyżej.
- Hedge EMA D1 jak w raporcie o szerokości siatki (blokada wejść w reżimie spadkowym).

## Wyniki — bez hedga

| % ryzyka na poziom | Pełna siatka do −45 % | CAGR | MaxDD (2022-10-13) | CAGR / DD | 2010–17 CAGR / DD | 2018–26 CAGR / DD | Kapitał końcowy |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 0,50 % | 10 % | 1,3 % | 4,7 % | 0,28 | 0,8 % / 0,9 % | 1,8 % / 4,7 % | 12 367 |
| 1,00 % | 20 % | 2,7 % | 9,4 % | 0,28 | 1,6 % / 1,7 % | 3,5 % / 9,4 % | 15 285 |
| 1,50 % | 30 % | 4,0 % | 14,1 % | 0,29 | 2,4 % / 2,6 % | 5,4 % / 14,1 % | 18 878 |
| **2,00 %** | **40 %** | **5,4 %** | **18,8 %** | 0,29 | 3,3 % / 3,4 % | 7,2 % / 18,8 % | 23 302 |
| 2,50 % | 50 % | 6,8 % | 23,4 % | 0,29 | 4,1 % / 4,3 % | 9,1 % / 23,4 % | 28 746 |
| 3,00 % | 60 % | 8,2 % | 28,0 % | 0,29 | 4,9 % / 5,2 % | 10,9 % / 28,0 % | 35 439 |

## Wyniki — hedge EMA D1

| % ryzyka na poziom | Pełna siatka do −45 % | CAGR | MaxDD (2023-03-15) | CAGR / DD |
|---:|---:|---:|---:|---:|
| 1,00 % | 20 % | 0,9 % | 4,0 % | 0,23 |
| 2,00 % | 40 % | 1,8 % | 7,9 % | 0,23 |
| 3,00 % | 60 % | 2,7 % | 11,9 % | 0,23 |

## Porównanie: ten sam lot na każdym poziomie przy tym samym ryzyku pełnej siatki

Lot równy na wszystkich poziomach, dobrany tak, by pełna siatka do −45 % traciła tyle samo (20 × %):

| Odpowiednik % na poziom | Pełna siatka do −45 % | CAGR | MaxDD | CAGR / DD |
|---:|---:|---:|---:|---:|
| 1,00 % | 20 % | 3,5 % | 11,3 % | 0,31 |
| 2,00 % | 40 % | 7,0 % | 22,6 % | 0,31 |
| 2,50 % | 50 % | 8,8 % | 28,2 % | 0,31 |

Równy lot gra większym wolumenem na górnych poziomach, które łapią najwięcej wahań — przy tym samym ryzyku
scenariusza −45 % daje o ok. 30 % wyższy zysk i wyższe MaxDD, relacja CAGR / DD nieco lepsza (0,31 wobec 0,29).

## Wnioski

1. Wynik i obsunięcie rosną liniowo z % ryzyka — relacja CAGR / MaxDD jest stała (0,28–0,29 bez hedga). Wybór %
   to wybór, ile kapitału można stracić w scenariuszu spadku o 45 % od szczytu.
2. Historyczne MaxDD (bessa 2022, ok. −36 % od szczytu) to ok. **0,47 × pełnej siatki do −45 %** — siatka nie
   doszła do dna scenariusza, a najgłębsze poziomy (największe loty) prawie nie grały.
3. Hedge EMA D1 przy lotach z ryzyka obcina zysk ok. 3 × i MaxDD ok. 2,4 × — relacja gorsza (0,23). Przy ryzyku
   liczonym do zadanego spadku hedge niewiele daje: ryzyko scenariusza i tak jest ograniczone lotem.

## Rekomendacja

- **`Risk_PercentPerLevel` = 2,0 %** (bez hedga): spadek o 45 % od szczytu przy pełnej siatce = −40 % kapitału,
  historyczne MaxDD 18,8 %, CAGR ok. 5,4 %.
- Przy akceptacji −50 % w scenariuszu −45 %: **2,5 %** (MaxDD hist. 23,4 %, CAGR 6,8 %). Ostrożnie: 1,5 %
  (−30 % w scenariuszu, MaxDD 14 %, CAGR 4 %).
- Jeśli włączony `Risk_UseTotalLimit`, `Risk_MaxTotalPct` musi być ≥ 20 × % na poziom (przy 2 % — 40 %), inaczej
  limit zatrzyma dolne poziomy (domyślne 30 % przepuści tylko 15 poziomów).

## Ograniczenia

- **Minimalny lot**: przy kapitale 10 000 i 2 % lot poziomu 1 = 0,0147, poziomu 10 = 0,0253, poziomu 20 = 0,1265
  (1 lot = 1 jedn. / pkt). Krok lota 0,01 zaokrągla w dół (0,0147 → 0,01, −32 % wolumenu na górnych poziomach),
  więc rzeczywiste ryzyko i zysk będą niższe niż w tabeli; dokładne odwzorowanie wymaga kapitału rzędu 50 000+
  albo brokera z mniejszym krokiem lota. Sprawdzić wartość punktu na 1 lot u brokera.
- Bez swapu dziennego, ścieżka w świecy H1 przybliżona, EA nie było kompilowane ani testowane w MT5.
