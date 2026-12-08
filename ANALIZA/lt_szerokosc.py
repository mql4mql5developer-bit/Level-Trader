"""Przeglad szerokosci siatki Level Trader na US100 H1 (staly lot 1 na poziom).
Tryby: brak (bez filtrow i hedga), hedge (hedge EMA D1 + blokada wejsc), ema (sam filtr EMA, bez hedga).
Uruchomienie: python3 lt_szerokosc.py  (dane: zmienna LT_DANE albo repo Grid-Trader-Piramid-na-Git obok)."""
import lt_sim as s

DD = s.max_hist_dd() * 1.1
KROKI = [1, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25, 4.5, 4.75, 5, 5.5, 6, 7, 8, 10]


def wiersz(mode, st, depth=40.0):
    kw = dict(hedge=mode == "hedge", ema_block=mode == "ema")
    r = s.sim(float(st), depth, **kw)
    a = s.sim(float(st), depth, end="2018-01-01", **kw)
    b = s.sim(float(st), depth, start="2018-01-01", **kw)
    stv = s.stres(float(st), depth, r["peak"], DD)
    print("%-5s d%2.0f %5.2f n=%2d %6.0f/r TP/r %5.1f MaxDD %6.0f (%s) P/DD %4.2f stres %7.0f P/stres %4.1f%%"
          " | 2010-17 P/DD %4.2f | 2018-26 P/DD %4.2f | rol %6.0f hedge %7.0f maxpoz %2d depozyt %6.0f"
          % (mode, depth, st, r["n"], r["per_year"], r["tp_per_year"], r["maxdd"], r["maxdd_t"],
             r["profit"] / r["maxdd"], stv, r["per_year"] / stv * 100, a["profit"] / max(a["maxdd"], 1),
             b["profit"] / max(b["maxdd"], 1), r["roll"], r["hedge"], r["max_pos"], r["max_margin"]), flush=True)


if __name__ == "__main__":
    for mode in ("brak", "hedge", "ema"):
        for st in KROKI:
            wiersz(mode, st)
    for mode in ("brak", "hedge"):
        for dp in (30.0, 50.0):
            for st in (2, 3, 4, 5):
                wiersz(mode, st, dp)
