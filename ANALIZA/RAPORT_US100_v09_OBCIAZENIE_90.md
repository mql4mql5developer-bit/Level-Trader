# Level Trader v09 — lot z % ryzyka i siatka tak, by spadek o 45 % zabierał 90 % konta (strata + depozyt)

Data: 2026-12-08. Skrypt: `ANALIZA/lt_obc90.py` (symulator `ANALIZA/lt_sim.py`, nowa miara `max_load`).

## Warunek i kalibracja

Ustawienia EA: `Lot_Mode = LOT_RISK`, `Risk_DropMode` = obsunięcie zadane, `Risk_DropPct = 45`,
`Lot_Multipliers = "1"`, `Lot_GrowthPct = 0`, `Capital_Pct = 100`, `Risk_Base` = balans,
`Risk_UseTotalLimit = false` (albo `Risk_MaxTotalPct` ≥ liczba poziomów × % na poziom).

Lot poziomu i (jak `PlannedLots`): L_i = C × r / (e_i − D), gdzie e_i = P × (1 − i × krok), D = 0,55 × P (−45 %).
Przy cenie D (pełna siatka kupiona):

- strata = n × r × C (każdy poziom traci dokładnie r % kapitału),
- depozyt = Σ L_i × D × m (m = depozyt / wartość pozycji, przy dźwigni 1:20 m = 5 %),
- warunek: strata + depozyt = 90 % C → **r = 0,9 / (n + m × Σ 0,55 / (1 − i × krok − 0,55))**.

Siatka musi kończyć się nad −45 % (poziom tuż nad −45 % dostałby ogromny lot); sprawdzone głębokości 20–40 %.

Przykład (kapitał 10 000, szczyt 31 616, 1 lot = 1 jedn. / pkt, 1:20):

| Siatka | % ryzyka na poziom | Lot poz. 1 | Lot ostatniego | Suma lotów | Strata przy −45 % | Depozyt | Poziom depozytu (equity / depozyt) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2 % × 20 (40 %) | 3,865 % | 0,0284 | 0,2445 | 1,460 | 7 730 | 1 269 | 179 % |
| 2,5 % × 14 (35 %) | 5,708 % | 0,0425 | 0,1805 | 1,160 | 7 991 | 1 009 | 199 % |
| 2,5 % × 10 (25 %) | 8,233 % | 0,0613 | 0,1302 | 0,882 | 8 233 | 767 | 230 % |

Na dnie scenariusza zostaje 10 % kapitału wolnego depozytu; poziom depozytu ~180–230 % (nad typowym stop out 50 %).

## Symulacja historyczna (US100 H1, 2010-09 – 2026-10)

Kapitalizacja (lot z bieżącego balansu, przeliczany co godzinę jak w EA), lot ciągły, próg nowego szczytu 1 %,
kupno rynkowe tylko po spadku (v09), bez hedga, spread 1,5 pkt przy 26 000, rolowanie kwartalne, bez swapu.
**Max. obciążenie** = (szczyt kapitału − equity + depozyt otwartych pozycji) / szczyt kapitału — historyczny
odpowiednik „90 %” ze scenariusza. Wszystkie najgorsze momenty: bessa 2022 (dno 2022-10-13, spadek ok. 36 %).

### Dźwignia 1:20 (depozyt 5 %)

| Siatka (głębokość) | % ryzyka / poz. | CAGR | MaxDD | CAGR / DD | Max. obciążenie | TP / rok | 2010–17 CAGR / DD | 2018–26 CAGR / DD |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1,5 % × 20 (30 %) | 4,08 % | 12,8 % | 47,7 % | 0,27 | 57,5 % | 67,6 | 7,7 / 8,8 % | 17,2 / 47,7 % |
| 2 % × 10 (20 %) | 8,31 % | 16,2 % | 60,3 % | 0,27 | 68,0 % | 34,8 | 12,7 / 14,1 % | 19,2 / 60,3 % |
| 2 % × 15 (30 %) | 5,43 % | 13,4 % | 46,9 % | 0,29 | 56,8 % | 39,9 | 8,2 / 9,2 % | 18,1 / 46,9 % |
| **2 % × 20 (40 %)** | **3,87 %** | **10,2 %** | **36,0 %** | 0,28 | **46,5 %** | **40,8** | 5,8 / 6,6 % | 14,0 / 36,0 % |
| 2,5 % × 8 (20 %) | 10,38 % | 15,2 % | 60,5 % | 0,25 | 68,3 % | 21,0 | 11,4 / 13,6 % | 18,5 / 60,5 % |
| 2,5 % × 10 (25 %) — domyślna v06+ | 8,23 % | 13,6 % | 55,0 % | 0,25 | 63,7 % | 22,6 | 8,9 / 10,8 % | 17,6 / 55,0 % |
| 2,5 % × 12 (30 %) | 6,78 % | 12,9 % | 47,0 % | 0,27 | 56,9 % | 24,3 | 7,3 / 8,9 % | 17,8 / 47,0 % |
| **2,5 % × 14 (35 %)** | **5,71 %** | **11,6 %** | **41,6 %** | 0,28 | **53,2 %** | 24,9 | 6,1 / 7,5 % | 16,3 / 41,6 % |
| 2,5 % × 16 (40 %) | 4,82 % | 9,7 % | 35,3 % | 0,27 | 45,1 % | 24,9 | 5,2 / 6,3 % | 13,6 / 35,3 % |
| 3 % × 10 (30 %) | 8,13 % | 13,5 % | 47,2 % | 0,29 | 57,1 % | 17,6 | 8,2 / 9,7 % | 18,2 / 47,2 % |
| 4 % × 5 (20 %) | 16,58 % | 16,4 % | 61,2 % | 0,27 | 69,0 % | 8,7 | 13,8 / 16,3 % | 18,7 / 61,2 % |
| 4 % × 10 (40 %) | 7,63 % | 10,5 % | 35,0 % | 0,30 | 45,9 % | 10,4 | 6,2 / 7,6 % | 14,2 / 35,0 % |
| 5 % × 6 (30 %) | 13,49 % | 13,8 % | 45,8 % | 0,30 | 55,7 % | 6,3 | 8,1 / 9,9 % | 18,8 / 45,8 % |
| 5 % × 8 (40 %) | 9,48 % | 10,2 % | 35,3 % | 0,29 | 45,4 % | 6,4 | 5,6 / 7,0 % | 14,1 / 35,3 % |

### Dźwignia 1:10 (depozyt 10 %) — większy depozyt, mniejszy % ryzyka

| Siatka | % ryzyka / poz. | CAGR | MaxDD | Max. obciążenie |
|---|---:|---:|---:|---:|
| 2 % × 15 (30 %) | 4,96 % | 12,2 % | 42,9 % | 60,9 % |
| 2,5 % × 10 (25 %) | 7,59 % | 12,5 % | 50,7 % | 66,8 % |
| 2,5 % × 14 (35 %) | 5,13 % | 10,4 % | 37,5 % | 58,4 % |
| 3 % × 10 (30 %) | 7,41 % | 12,3 % | 43,1 % | 61,2 % |

## Wnioski

1. Przy tym samym scenariuszu (−45 % = 90 % konta) relacja CAGR / MaxDD jest prawie stała (0,25–0,30). O wyborze
   siatki decyduje to, **ile siatka traci już przy historycznym spadku 2022 (−36 %)**.
2. **Płytka siatka (20–25 %)** daje najwyższy CAGR (13,6–16,8 %), ale przy spadku −36 % wszystkie poziomy są już
   kupione i głęboko pod wodą: MaxDD 55–61 %, obciążenie konta 64–69 %. Domyślna siatka v06 (2,5 % × 10) jest w tej
   grupie — przy 8,23 % na poziom historyczny spadek zabrałby ponad połowę kapitału.
3. **Głęboka siatka (35–40 %)** rozkłada ryzyko na spadek, którego historia jeszcze nie przyniosła: MaxDD 35–42 %,
   obciążenie 45–53 %, CAGR 10–11,6 %. Za ok. 3–5 pkt proc. CAGR mniej obsunięcie 2022 jest o ~15–20 pkt proc.
   płytsze.
4. Krok decyduje o liczbie wahań (2 %: ~41 TP / rok, 2,5 %: ~25, 4–5 %: 6–10) przy podobnym CAGR / DD.
5. Wyższa dźwignia (1:20 zamiast 1:10) zostawia więcej miejsca na stratę, więc dopuszcza wyższy % ryzyka.

## Rekomendacja

- **Siatka 2 % × 20 poziomów (40 %), `Risk_PercentPerLevel` = 3,87 %** przy 1:20 — najwięcej wahań (41 / rok),
  MaxDD 2022 36 %, obciążenie 46,5 %, CAGR 10,2 %.
- Kompromis: **2,5 % × 14 (35 %), 5,71 %** — CAGR 11,6 %, MaxDD 41,6 %, 25 wahań / rok.
- Przy dźwigni 1:10: 2,5 % × 14 → 5,13 %, 2 % × 15 → 4,96 % (wzór wyżej, `kalibruj()` w skrypcie).
- Dla domyślnej siatki v06 (2,5 % × 10) warunek 90 % daje 8,23 % na poziom — świadomie bardzo agresywne
  (historycznie −55 %).

## Ograniczenia

- To ustawienie jest bardzo agresywne: scenariusz −45 % zostawia 10 % konta, a spadek głębszy niż 45 % (2000–2002:
  −83 %, 2008: −54 % na NASDAQ 100) prowadzi do stop out — dolne poziomy siatki przy −45 % mają największe loty.
- Lot ciągły: przy 10 000 kapitału i kroku lota 0,01 zaokrąglenie w dół (np. 0,0284 → 0,02) obniży ryzyko i zysk
  górnych poziomów; wymagany depozyt i wartość punktu sprawdzić u brokera.
- Bez swapu dziennego (duże loty długo otwarte w bessie podniosą koszt), ścieżka w świecy H1 przybliżona,
  w symulatorze przesunięcie siatki przenosi też TP otwartych pozycji. EA nie było kompilowane ani testowane w MT5.
