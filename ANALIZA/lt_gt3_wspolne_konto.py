# -*- coding: utf-8 -*-
"""lt_gt3_wspolne_konto.py — trzy EA naraz na jednym koncie (2026-12-11):

  1) GT H1     — Grid Trader v77 na swiecach H1: BounceFromLow z dolka H1 (odbicie 0,10 %, bez RSI), BES
                 (nastawy zestawow v76/v77: dokup 0,07, 6 pozycji, progi 0,35 / 1,0 / 0,35, poduszka 0,10),
                 zamkniecie na czarnej swiecy H1 od 0,25 % (uklad „H1 czarna swieca + BES” z
                 Grid-Trader-Piramid-na-Git/ANALIZA/RAPORT_US100_v77_RENKO025_VS_BOUNCE_H1.md),
  2) GT Renko  — Grid Trader v77 na Renko 0,25 %: Forex Trend Champion (qual 3, len 2), zamkniecie na czarnym
                 klocku od 0,25 %, bez BES (zestaw US100_v77_RENKO025-FTC-HEDGE-RISK10.set),
  3) LT        — Level Trader v09: 10 poziomow co 2,5 %, lot z ryzyka 2 % na poziom do spadku 45 %, bez hedga.

Oba Grid Tradery: siatka 8 x 5 %, 1 lancuch na strefe, hedge EMA250 D1, lot z ryzyka 5 % (limit laczny 10 %),
kazdy z wlasnym magic, hedgem i limitem. Wszystkie trzy licza lot od TEGO SAMEGO salda konta (start + zamkniete
wyniki wszystkich), saldo wspolne iteracyjnie (punkt staly), jak lt_gt_wspolne_konto.py.

Okno 2025-05-26 ... 2026-10-20 (sciezka M5). Wynik: wykresy/lt_gt3_wspolne_konto.{csv,png}.

  LT_DANE=/sciezka/do/Grid-Trader-Piramid-na-Git python3 ANALIZA/lt_gt3_wspolne_konto.py
"""
import csv
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import lt_gt_wspolne_konto as W               # noqa: E402  (ustawia sciezki i LT_DANE)
import gt45                                   # noqa: E402
import lt_sim                                 # noqa: E402
import us100_76_renko_ftc_vs_trail as V      # noqa: E402
import us100_77_renko020_ftc_bes as R        # noqa: E402

TU = os.path.dirname(os.path.abspath(__file__))
KAPITAL, START, KONIEC = W.KAPITAL, W.START, W.KONIEC


def konfig_h1_bes():
    V.SC, V.BEZ_HEDGE, V.EMA_BRAMA = "M5", False, True
    c = V.konfig("TRAIL_H1", dict(tf="H1", tr=0.15, piv=1))
    c.update(Trail_Mode="OFF", wskClose="BLACK", Close_Src="H1", CloseWithProfit=True, ProfitPercent=0.25)
    c.update(R.BES)
    c.update(balance0=KAPITAL, start=START, end=KONIEC)
    return c


def konfig_renko_ftc():
    V.SC, V.BEZ_HEDGE, V.EMA_BRAMA = "M5", False, True
    c = V.konfig("RENKO_FTC_BLACK", dict(box=0.25, q=3, ln=2, pr=0.25))
    c.update(balance0=KAPITAL, start=START, end=KONIEC)
    return c


GT = (("GT H1 Bounce + BES", konfig_h1_bes), ("GT Renko 0,25 % FTC", konfig_renko_ftc))
KOLORY = ("#2e8b57", "#c0392b", "#8e44ad")


def zloz(serie):
    """serie: lista (czasy, wartosci) z wartoscia startowa KAPITAL; wynik: KAPITAL + suma wynikow, wspolna os."""
    os_t = sorted(set().union(*[set(t) for t, _ in serie]))
    idx = [0] * len(serie)
    cur = [KAPITAL] * len(serie)
    out = []
    for ts in os_t:
        for k, (t, v) in enumerate(serie):
            while idx[k] < len(t) and t[idx[k]] <= ts:
                cur[k] = v[idx[k]]; idx[k] += 1
        out.append((ts, KAPITAL + sum(x - KAPITAL for x in cur)))
    return out


def przebieg(fn, D):
    wyn = []
    for _, kf in GT:
        c = kf()
        c["Kapital_Fn"] = fn
        wyn.append(gt45.run(D, gt45.cfg(**c)))
    lt = lt_sim.sim(start=START, end=KONIEC, cap0=KAPITAL, bal_fn=fn, **W.LT_KW)
    return wyn, lt


def main():
    D = V.dane_sc("M5")
    g0, l0 = przebieg(None, D)
    gt_t = list(g0[0]["daty"])
    assert all(list(g["daty"]) == gt_t for g in g0)
    lt_t = [x[0] for x in l0["curve"]]
    gt_po = [W.przesun(x, 5) for x in gt_t]
    lt_po = [W.przesun(x, 60) for x in lt_t]
    for (nazwa, _), g in zip(GT, g0):
        print("Osobno %-22s %4d transakcji, wynik %7.0f zl, CAGR %6.2f %%, DD %5.2f %%" % (
            nazwa, g["n"], g["eq"] - KAPITAL, g["cagr"], g["maxdd"]))
    print("Osobno %-22s %4d TP,          wynik %7.0f zl" % ("Level Trader", l0["tp"], l0["eq_end"] - KAPITAL))
    g, l = g0, l0
    for it in range(1, 12):
        sal = zloz([(gt_po, x["saldo"]) for x in g] + [(lt_po, [y[1] for y in l["curve"]])])
        fn = W.Saldo([x[0] for x in sal], [x[1] for x in sal])
        g_n, l_n = przebieg(fn, D)
        roz = max(max(abs(a - b) for a, b in zip(x["saldo"], y["saldo"])) for x, y in zip(g_n, g))
        roz = max(roz, max(abs(a[1] - b[1]) for a, b in zip(l_n["curve"], l["curve"])))
        g, l = g_n, l_n
        print("  iteracja %d: najwieksza zmiana salda %.4f zl" % (it, roz))
        if roz < 0.01:
            break
    lt_eq = [x[2] for x in l["curve"]]
    wsp = zloz([(gt_t, x["equity"]) for x in g] + [(lt_t, lt_eq)])
    suma = zloz([(gt_t, x["equity"]) for x in g0] + [(lt_t, [x[2] for x in l0["curve"]])])
    wiersze = [("WSPOLNE KONTO (3 EA naraz)", wsp), ("suma trzech niezaleznych krzywych", suma)]
    for (nazwa, _), x in zip(GT, g0):
        wiersze.append(("sam " + nazwa, list(zip(gt_t, x["equity"]))))
    wiersze.append(("sam Level Trader", [(x[0], x[2]) for x in l0["curve"]]))
    stat = {}
    for nazwa, k in wiersze:
        s = W.statystyki(k)
        stat[nazwa] = s
        print("%-36s koniec %9.0f zl (%+8.0f), CAGR %6.2f %%, MaxDD %5.2f %% (%s), CAGR/DD %5.2f" % (
            nazwa, s["koniec"], s["zysk"], s["cagr"], s["dd"], s["dd_t"], s["calmar"]))
    print("Na wspolnym koncie:")
    for (nazwa, _), x in zip(GT, g):
        print("  %-22s %4d transakcji, wynik %7.0f zl (hedge %6.0f zl), max pozycji %d, odrzucone %s" % (
            nazwa, x["n"], x["eq"] - KAPITAL, x["hedge_pnl"], x["max_pozycji"],
            {k: v for k, v in x["odrzuc"].items() if v}))
    print("  %-22s %4d TP,          wynik %7.0f zl (rolowanie %4.0f zl), max poziomow %d" % (
        "Level Trader", l["tp"], l["eq_end"] - KAPITAL, -l["roll"], l["max_pos"]))
    # najwiekszy laczny depozyt (dzwignia 1:20 jak w symulatorach)
    mg = zloz([(gt_t, [KAPITAL + m for m in x["margin"]]) for x in g])
    print("  max depozyt GT (oba) %.0f zl, LT %.0f zl" % (max(v for _, v in mg) - KAPITAL, l["max_margin"]))

    # CSV dzienny
    os.makedirs(os.path.join(TU, "wykresy"), exist_ok=True)
    dz = {}
    for (ts, v), (_, s) in zip(wsp, suma):
        dz[ts[:10]] = [v, s]
    ser = []
    for x in g:
        m = {}
        for ts, v in zip(gt_t, x["equity"]):
            m[ts[:10]] = v - KAPITAL
        ser.append(m)
    m = {}
    for y in l["curve"]:
        m[y[0][:10]] = y[2] - KAPITAL
    ser.append(m)
    cena = {ts[:10]: cl for ts, cl in zip(lt_sim.H[0], lt_sim.H[4]) if START <= ts[:10] <= KONIEC}
    plik = os.path.join(TU, "wykresy", "lt_gt3_wspolne_konto.csv")
    with open(plik, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["data", "konto_wspolne", "suma_niezaleznych", "wynik_GT_H1_BES", "wynik_GT_Renko_FTC",
                    "wynik_LT", "US100"])
        last = [0.0, 0.0, 0.0]
        for d in sorted(dz):
            for k in range(3):
                last[k] = ser[k].get(d, last[k])
            w.writerow([d, "%.2f" % dz[d][0], "%.2f" % dz[d][1]] + ["%.2f" % v for v in last]
                       + ["%.1f" % cena[d] if d in cena else ""])
    print("CSV:", plik)
    wykres(plik, stat)


def wykres(plik, stat):
    import datetime as dt
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.dates as mdates
    import matplotlib.pyplot as plt
    rows = list(csv.reader(open(plik, encoding="utf-8"), delimiter=";"))[1:]
    d = [dt.date.fromisoformat(r[0]) for r in rows]
    col = lambda k: [float(r[k]) for r in rows]
    cd = [x for x, r in zip(d, rows) if r[6]]
    cn = [float(r[6]) for r in rows if r[6]]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 7.8), sharex=True, gridspec_kw=dict(height_ratios=[3, 1.5]),
                                 dpi=150)
    for a in (a1, a2):
        a.spines[["top", "right"]].set_visible(False)
        a.grid(axis="y", color="#e6e6e6", lw=0.8)
    s = stat["WSPOLNE KONTO (3 EA naraz)"]
    s2 = stat["suma trzech niezaleznych krzywych"]
    a1.plot(d, col(1), color="#1f5fa8", lw=2.0, label="Konto wspólne, 3 EA naraz (%.0f zł, CAGR %.1f %%, MaxDD %.1f %%)"
            % (s["koniec"], s["cagr"], s["dd"]))
    a1.plot(d, col(2), color="#9a9a9a", lw=1.2, ls="--",
            label="Suma trzech niezależnych krzywych (%.0f zł, MaxDD %.1f %%)" % (s2["koniec"], s2["dd"]))
    a1.axhline(KAPITAL, color="#bbbbbb", lw=0.8)
    a1.set_ylabel("Kapitał konta, zł")
    a1.set_title("US100: trzy EA na jednym koncie 40 000 zł — lot każdego z % ryzyka od wspólnego salda\n"
                 "GT H1 Bounce + BES · GT Renko 0,25 % FTC + czarny klocek · Level Trader krok 2,5 %",
                 fontsize=11, loc="left")
    ax3 = a1.twinx()
    ax3.plot(cd, cn, color="#d08c2b", lw=0.9, alpha=0.7, label="US100 (prawa oś)")
    ax3.set_ylabel("US100", color="#d08c2b")
    ax3.spines[["top"]].set_visible(False)
    h1, l1 = a1.get_legend_handles_labels()
    h2, l2 = ax3.get_legend_handles_labels()
    a1.legend(h1 + h2, l1 + l2, loc="upper left", frameon=False, fontsize=9)
    for k, (nazwa, kol) in enumerate(zip(("GT H1 Bounce + BES", "GT Renko 0,25 % FTC", "Level Trader"), KOLORY)):
        a2.plot(d, col(3 + k), color=kol, lw=1.4, label="wynik " + nazwa)
    a2.axhline(0, color="#bbbbbb", lw=0.8)
    a2.set_ylabel("zł (wspólne konto)")
    a2.legend(loc="upper left", frameon=False, fontsize=9)
    a2.xaxis.set_major_formatter(mdates.DateFormatter("%Y-%m"))
    fig.tight_layout()
    png = plik.replace(".csv", ".png")
    fig.savefig(png)
    print("PNG:", png)


if __name__ == "__main__":
    main()
