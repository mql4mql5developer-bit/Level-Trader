# Grid Trader (Bounce na Renko 0,25 % z BES) + Level Trader (krok 2,5 %) na jednym koncie (2026-12-11)

Skrypt `lt_gt_wspolne_konto.py`, log `lt_gt_wspolne_konto.log`, krzywa `wykresy/lt_gt_wspolne_konto.png`
i dzienny CSV `wykresy/lt_gt_wspolne_konto.csv` (konto wspólne, suma niezależnych, wynik GT i LT, US100).

**Konto wspólne, nie suma krzywych:** oba EA liczą lot z % ryzyka od **tego samego salda** konta (start 40 000 zł +
zamknięte wyniki obu EA, z hedgem i rolowaniem), jak dwa EA z kapitałem 100 % na jednym rachunku. Zysk jednego
zwiększa loty drugiego, strata zmniejsza; obsunięcie liczone z sumy equity obu w tej samej chwili. Saldo wspólne
wyznaczone iteracyjnie (punkt stały: lot w chwili t zależy tylko od salda sprzed t, saldo z zamkniętej świecy);
zbieżność po 4 przebiegach (zmiana < 0,01 zł). Symulatory: `gt45.py` (opcja `Kapital_Fn`) i `lt_sim.py` (`bal_fn`).

**Okno:** 2025-05-26 … 2026-10-20 (1,4 roku) — jedyne dane z klockami Renko ze świec krótszych niż H1 (ścieżka M5).

| EA | nastawy |
|---|---|
| Grid Trader v77 | wykres Renko 0,25 % (klocki z M5), BounceFromLow z klocków (odbicie 0,25 %, RSI < 50 — jak zestaw Renko v47), BES jak zestawy v76/v77 (dokup 0,07, 6 pozycji, progi 0,35 / 1,0 / 0,35 % wartości łańcucha, poduszka 0,10), zamknięcie na czarnym klocku od 0,25 %, siatka 8 × 5 %, 1 łańcuch na strefę, hedge EMA250 D1, lot z ryzyka 5 % (limit łączny 10 %) |
| Level Trader v09 | 10 poziomów co 2,5 % od szczytu, TP poziom wyżej, Buy Limit + kupno rynkowe tylko po spadku, przeliczenie siatki o 1 %, lot z ryzyka 2 % na poziom do spadku 45 % (pełna siatka = 20 % kapitału), bez hedga i filtrów |

## Wyniki

| | koniec | wynik | CAGR | MaxDD (data) | CAGR / DD |
|---|---:|---:|---:|---:|---:|
| **Konto wspólne (GT + LT naraz)** | **48 874 zł** | **+8 874 zł** | **15,4 %** | **5,6 %** (2026-07-29) | **2,73** |
| suma dwóch niezależnych krzywych | 48 658 zł | +8 658 zł | 15,0 % | 5,5 % (2026-07-29) | 2,71 |
| sam Grid Trader | 47 050 zł | +7 050 zł | 12,3 % | 4,9 % (2026-07-29) | 2,49 |
| sam Level Trader | 41 608 zł | +1 608 zł | 2,9 % | 1,2 % (2026-03-31) | 2,43 |

Na koncie wspólnym: Grid Trader 160 transakcji, +7 099 zł (w tym hedge −2 748 zł); Level Trader 35 TP, +1 776 zł
(rolowanie −160 zł), najwyżej 5 poziomów naraz.

* **Wspólne konto daje o 216 zł więcej niż suma niezależnych krzywych** — loty obu EA rosną razem z zyskiem drugiego.
  W tym oknie różnica jest mała, bo okno jest krótkie i wzrostowe; przy stratach działa odwrotnie (mniejsze loty).
* **Level Trader wygładza krzywą tylko trochę:** w tym oknie indeks rzadko schodził o więcej niż 2,5 % od szczytu
  (najgłębiej ok. −12 % w marcu 2026, 4 poziomy). Obsunięcia konta wyznacza Grid Trader (lipiec 2026), LT w tym
  czasie stoi prawie płasko.
* **Ryzyko łączne w bessie (poza oknem testu):** pełna siatka LT do −45 % = 20 % kapitału, Grid Trader do 10 %
  kapitału (limit łączny, potem hedge) — razem do ok. 30 % salda konta.

## Zastrzeżenia

* Symulatory na świecach, nie tester MT5; kodu EA nie skompilowano (brak kompilatora w środowisku Claude).
* 1,4 roku bez bessy; LT na świecach H1, GT na ścieżce M5 — obie z tych samych notowań US100.pro.
* Bez wspólnego limitu depozytu: każdy EA sam pilnuje swojego ryzyka; nie sprawdzano poziomu depozytu konta.
