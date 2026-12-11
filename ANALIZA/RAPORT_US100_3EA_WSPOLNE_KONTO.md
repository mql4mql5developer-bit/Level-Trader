# Trzy EA naraz na jednym koncie: GT H1 Bounce + BES, GT Renko 0,25 % FTC, Level Trader (2026-12-11)

Skrypt `lt_gt3_wspolne_konto.py`, log `lt_gt3_wspolne_konto.log`, krzywa `wykresy/lt_gt3_wspolne_konto.png`,
dzienny CSV `wykresy/lt_gt3_wspolne_konto.csv` (konto wspólne, suma niezależnych, wynik każdego EA, US100).

**Konto wspólne, nie suma krzywych:** wszystkie trzy EA liczą lot z % ryzyka od tego samego salda konta (start
40 000 zł + zamknięte wyniki wszystkich, z hedgem i rolowaniem), każdy z własnym magic, hedgem i limitem ryzyka
(jak trzy EA z kapitałem 100 % na jednym rachunku). Obsunięcie z sumy equity w tej samej chwili. Saldo wspólne
iteracyjnie (punkt stały), zbieżność po 6 przebiegach. Okno 2025-05-26 … 2026-10-20 (1,4 roku).

| EA | nastawy |
|---|---|
| 1) GT H1 Bounce + BES | Grid Trader v77, świece H1: dołek H1, odbicie 0,10 %, bez RSI; BES (dokup 0,07, 6 pozycji, progi 0,35 / 1,0 / 0,35 % wartości łańcucha, poduszka 0,10); zamknięcie na czarnej świecy H1 od 0,25 % |
| 2) GT Renko 0,25 % FTC | Grid Trader v77, Renko 0,25 %: FTC qual 3, len 2; zamknięcie na czarnym klocku od 0,25 %; bez BES (zestaw `US100_v77_RENKO025-FTC-HEDGE-RISK10.set`) |
| oba GT | siatka 8 × 5 %, 1 łańcuch na strefę, hedge EMA250 D1, lot z ryzyka 5 % (limit łączny 10 %) |
| 3) Level Trader v09 | 10 poziomów co 2,5 %, TP poziom wyżej, kupno rynkowe tylko po spadku, lot z ryzyka 2 % na poziom do spadku 45 %, bez hedga |

## Wyniki

| | koniec | wynik | CAGR | MaxDD (data) | CAGR / DD |
|---|---:|---:|---:|---:|---:|
| **Konto wspólne (3 EA naraz)** | **58 305 zł** | **+18 305 zł** | **30,8 %** | **11,3 %** (2026-03-26) | **2,72** |
| suma trzech niezależnych krzywych | 55 892 zł | +15 892 zł | 27,0 % | 10,1 % (2026-03-26) | 2,68 |
| sam GT H1 Bounce + BES | 48 068 zł | +8 068 zł | 14,0 % | 5,4 % (2026-03-26) | 2,62 |
| sam GT Renko 0,25 % FTC | 46 217 zł | +6 217 zł | 10,9 % | 6,0 % (2026-03-26) | 1,82 |
| sam Level Trader | 41 608 zł | +1 608 zł | 2,9 % | 1,2 % (2026-03-31) | 2,43 |

Na koncie wspólnym:

| EA | transakcji | wynik | w tym hedge / rolowanie | najwięcej pozycji naraz |
|---|---:|---:|---:|---:|
| GT H1 Bounce + BES | 185 | +9 100 zł | hedge −2 959 zł | 7 |
| GT Renko 0,25 % FTC | 65 | +7 236 zł | hedge −3 758 zł | 2 |
| Level Trader | 35 TP | +1 969 zł | rolowanie −179 zł | 5 poziomów |

Najwyższy depozyt (dźwignia 1:20): oba GT razem 9 177 zł, LT 623 zł.

* **Wspólne konto: +2 413 zł więcej niż suma niezależnych krzywych** (+18 305 wobec +15 892 zł), ale też wyższe
  obsunięcie (11,3 wobec 10,1 %). Trzy EA składają się w jeden rachunek o większej dźwigni na saldo: każdy zysk
  podnosi loty wszystkich, więc w tym wzrostowym oknie zysk rośnie szybciej niż liniowo — i tak samo rosną straty.
* **Oba Grid Tradery tracą w tym samym czasie:** najgłębsze obsunięcie wszystkich trzech wariantów GT i konta
  przypada na 2026-03-26 (spadek US100 z ok. 26 300 pod koniec stycznia do ok. 23 100 pod koniec marca, około −12 %). Obie strategie grają ten sam indeks na tej samej
  siatce stref i tym samym hedgu EMA250, więc ich obsunięcia się dodają: dywersyfikacja między nimi jest mała.
* **Level Trader ma mały udział** (+1 969 zł): przy kroku 2,5 % rzadko schodzi niżej niż 2–4 poziomy; w marcu 2026
  stoi płasko z otwartymi poziomami, a odbicie po spadku domyka je z zyskiem w kwietniu.
* **Ryzyko łączne w bessie (poza oknem testu):** dwa GT po 10 % limitu (potem hedge) + pełna siatka LT do −45 %
  20 % — razem do ok. 40 % salda konta.

## Zastrzeżenia

* Symulatory (`gt45.py`, `lt_sim.py`) na świecach, nie tester MT5; kodu EA nie skompilowano.
* 1,4 roku bez bessy; Renko z klocków M5, LT na świecach H1.
* Każdy EA pilnuje tylko swojego ryzyka; bez wspólnego limitu konta i bez kontroli poziomu depozytu.
