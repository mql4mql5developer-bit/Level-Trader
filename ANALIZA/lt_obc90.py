"""Level Trader: % ryzyka na poziom (LOT_RISK, ryzyko do spadku 45 %) dobrany tak, by przy spadku indeksu
o 45 % od szczytu strata pelnej siatki + depozyt otwartych pozycji = 90 % kapitalu EA.

Lot poziomu i (jak PlannedLots w EA): L_i = C * r / (e_i - D), e_i = P (1 - i s), D = 0,55 P.
Przy cenie D: strata = n * C * r, depozyt = sum(L_i) * D * m (m = 1 / dzwignia).
Warunek: C * r * (n + m * D * sum 1 / (e_i - D)) = 0,9 C  ->  r = 0,9 / (n + m * sum 0,55 / (1 - i s - 0,55)).
Symulacja US100 H1 2010-2026 z kapitalizacja (lot z biezacego balansu), lot ciagly, prog szczytu 1 %,
kupno rynkowe tylko po spadku (v09), bez hedga. Uruchomienie: python3 lt_obc90.py"""
import lt_sim as s

DROP = 45.0
LOAD = 90.0
CAP0 = 10000.0


def kalibruj(step, n, lev):
    m = 1.0 / lev
    d = 1 - DROP / 100
    suma = sum(d / (1 - i * step / 100 - d) for i in range(1, n + 1))
    r = LOAD / 100 / (n + m * suma)
    strata = n * r * 100
    return r * 100, strata, LOAD - strata


def cagr(r):
    return ((r["eq_end"] / CAP0) ** (1 / r["yrs"]) - 1) * 100 if r["eq_end"] > 0 else -100.0


def wiersz(step, n, lev=20.0):
    rp, strata, depo = kalibruj(step, n, lev)
    kw = dict(risk_pct=rp, risk_dd=DROP, cap0=CAP0, lev=lev, fill="spadek", regrid_pct=1.0)
    r = s.sim(step, step * n, **kw)
    a = s.sim(step, step * n, end="2018-01-01", **kw)
    b = s.sim(step, step * n, start="2018-01-01", **kw)
    print("krok %.1f%% x %2d (gl. %4.1f%%) 1:%2.0f | ryz/poz %5.3f%% (strata %4.1f%% + depozyt %4.1f%%) | CAGR %5.1f%%"
          " MaxDD %5.1f%% (%s) CAGR/DD %4.2f | max obciazenie %5.1f%% | TP/r %5.1f | 10-17 %4.1f%%/%4.1f%%"
          " | 18-26 %4.1f%%/%4.1f%%"
          % (step, n, step * n, lev, rp, strata, depo, cagr(r), r["maxdd_pct"], r["maxdd_pct_t"],
             cagr(r) / max(r["maxdd_pct"], 0.01), r["max_load"], r["tp_per_year"],
             cagr(a), a["maxdd_pct"], cagr(b), b["maxdd_pct"]), flush=True)
    return rp


if __name__ == "__main__":
    for step in (1.5, 2.0, 2.5, 3.0, 4.0, 5.0):
        for depth in (20.0, 25.0, 30.0, 35.0, 40.0):
            n = int(round(depth / step))
            if step * n >= DROP - 0.5 or abs(step * n - depth) > 0.01:
                continue
            wiersz(step, n)
        print()
    print("--- dzwignia 1:10 (depozyt 10 %)")
    for step, n in ((2.0, 15), (2.5, 10), (2.5, 14), (3.0, 10)):
        wiersz(step, n, 10.0)
