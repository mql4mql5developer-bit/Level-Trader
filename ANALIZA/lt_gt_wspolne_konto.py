# -*- coding: utf-8 -*-
"""lt_gt_wspolne_konto.py — krzywa kapitalu: Grid Trader (Bounce na Renko 0,25 % z BES) i Level Trader
(krok 2,5 %) grajace NARAZ na jednym koncie (2026-12-11).

Wspolne konto, a nie suma dwoch niezaleznych krzywych: oba EA licza lot z % ryzyka od TEGO SAMEGO salda
konta (start + zamkniete wyniki obu EA, z hedgem i rolowaniem), jak dwa EA z Capital_Pct = 100 % na jednym
rachunku. Zysk jednego zwieksza loty drugiego, strata zmniejsza. Saldo wspolne liczone iteracyjnie (punkt staly):
  B_0 = saldo kazdego EA osobno, B_{n+1}(t) = start + wynik zamkniety GT(B_n) + wynik zamkniety LT(B_n);
lot w chwili t zalezy tylko od salda sprzed t, wiec iteracja zbiega (kilka przebiegow).

Grid Trader v77 (symulator gt45, Grid-Trader-Piramid-na-Git): wykres Renko 0,25 % (klocki ze sciezki M5),
BounceFromLow z klockow (odbicie 0,25 %, RSI < 50 — jak zestaw Renko v47), BES jak zestawy v76/v77 (dokup 0,07,
6 pozycji, progi 0,35 / 1,0 / 0,35 % wartosci lancucha, poduszka 0,10), zamkniecie na czarnym klocku od 0,25 %,
siatka 8 x 5 %, 1 lancuch na strefe, hedge EMA250 D1, lot z ryzyka 5 % (limit laczny 10 %).
Level Trader v09 (symulator lt_sim, US100 H1): 10 poziomow co 2,5 % od szczytu, TP poziom wyzej, Buy Limit +
kupno rynkowe tylko po spadku (Market_OnDropOnly), przeliczenie siatki o 1 %, lot z ryzyka 2 % na poziom do
spadku 45 % (pelna siatka = 20 % kapitalu), bez hedga i filtrow (domyslne v09).

Okno: 2025-05-26 ... 2026-10-20 (sciezka M5, jedyne dane z klockami Renko ze swiec < H1).
Wynik: CSV dzienny i PNG w ANALIZA/wykresy/.

  LT_DANE=/sciezka/do/Grid-Trader-Piramid-na-Git python3 ANALIZA/lt_gt_wspolne_konto.py
"""
import bisect
import csv
import os
import sys

TU = os.path.dirname(os.path.abspath(__file__))
GT = os.environ.get("LT_DANE")
if not GT:
    for kand in ("Grid-Trader-Piramid-na-Git", "grid-trader-piramid-na-git"):
        x = os.path.join(TU, "..", "..", kand)
        if os.path.isdir(x):
            GT = x
            break
    os.environ["LT_DANE"] = GT
sys.path.insert(0, os.path.join(GT, "ANALIZA"))
sys.path.insert(0, TU)

import gt45                                   # noqa: E402
import lt_sim                                 # noqa: E402
import us100_76_renko_ftc_vs_trail as V      # noqa: E402
import us100_77_renko020_ftc_bes as R        # noqa: E402

START, KONIEC = "2025-05-26", "2026-10-20"
KAPITAL = 40000.0
LT_KW = dict(step=2.5, depth=25.0, risk_pct=2.0, risk_dd=45.0, fill="spadek", regrid_pct=1.0)


def gt_konfig():
    V.SC = "M5"
    V.BEZ_HEDGE = False
    V.EMA_BRAMA = True
    c = V.konfig("RENKO_FTC_BLACK", dict(box=0.25, q=3, ln=2, pr=0.25))
    c.update(R.BES)
    c.update(wskOpen="BOUNCE", Renko_Bounce_Src="CHART", Bounce_MinMovePct=0.25,
             Bounce_RSI_Use=True, Bounce_RSI_Oversold=50.0, Bounce_RSI_Lookback=3,
             balance0=KAPITAL, start=START, end=KONIEC)
    return c


class Saldo:
    """Saldo konta w czasie: wartosc z ostatniego punktu SCISLE przed t (lot z salda sprzed swiecy)."""

    def __init__(self, czasy, wart):
        self.t, self.v = czasy, wart

    def __call__(self, ts):
        j = bisect.bisect_left(self.t, ts) - 1
        return self.v[j] if j >= 0 else KAPITAL


def zloz(gt_t, gt_v, lt_t, lt_v, baza_gt=KAPITAL, baza_lt=KAPITAL):
    """Suma wynikow dwoch serii na wspolnej osi czasu (wartosc ostatniego punktu <= t)."""
    os_t = sorted(set(gt_t) | set(lt_t))
    out = []
    i = j = 0
    vg, vl = baza_gt, baza_lt
    for ts in os_t:
        while i < len(gt_t) and gt_t[i] <= ts:
            vg = gt_v[i]; i += 1
        while j < len(lt_t) and lt_t[j] <= ts:
            vl = lt_v[j]; j += 1
        out.append((ts, KAPITAL + (vg - baza_gt) + (vl - baza_lt)))
    return out


def przebieg(fn_gt, fn_lt, D):
    c = gt_konfig()
    c["Kapital_Fn"] = fn_gt
    g = gt45.run(D, gt45.cfg(**c))
    l = lt_sim.sim(start=START, end=KONIEC, cap0=KAPITAL, bal_fn=fn_lt, **LT_KW)
    return g, l


def statystyki(krzywa):
    pk, dd, dd_t = -1e18, 0.0, ""
    for ts, v in krzywa:
        pk = max(pk, v)
        if (pk - v) / pk * 100.0 > dd:
            dd, dd_t = (pk - v) / pk * 100.0, ts[:10]
    lata = (gt45_dni(krzywa[0][0], krzywa[-1][0])) / 365.25
    kon = krzywa[-1][1]
    cagr = ((kon / KAPITAL) ** (1.0 / lata) - 1.0) * 100.0
    return dict(koniec=kon, zysk=kon - KAPITAL, cagr=cagr, dd=dd, dd_t=dd_t, calmar=cagr / dd if dd else 0.0)


def przesun(ts, minut):
    import datetime as dt
    return (dt.datetime.fromisoformat(ts[:19]) + dt.timedelta(minutes=minut)).strftime("%Y-%m-%d %H:%M:%S")


def gt45_dni(a, b):
    import datetime as dt
    return (dt.datetime.fromisoformat(b[:19]) - dt.datetime.fromisoformat(a[:19])).days


def main():
    D = V.dane_sc("M5")
    # osobno (kazdy EA na wlasnym saldzie 40 000)
    g0, l0 = przebieg(None, None, D)
    gt_t = list(g0["daty"])
    lt_t = [x[0] for x in l0["curve"]]
    gt_po = [przesun(x, 5) for x in gt_t]
    lt_po = [przesun(x, 60) for x in lt_t]
    print("Osobno: GT %d transakcji, wynik %.0f zl, CAGR %.2f %%, DD %.2f %% | LT %d TP, wynik %.0f zl, DD %.2f %%"
          % (g0["n"], g0["eq"] - KAPITAL, g0["cagr"], g0["maxdd"], l0["tp"], l0["eq_end"] - KAPITAL,
             l0["maxdd_pct"]))
    g, l = g0, l0
    for it in range(1, 11):
        # saldo znane po ZAMKNIECIU swiecy: GT (M5) +5 min, LT (H1) +60 min — bez zagladania w przyszlosc
        sal = zloz(gt_po, g["saldo"], lt_po, [x[1] for x in l["curve"]])
        fn = Saldo([x[0] for x in sal], [x[1] for x in sal])
        g_n, l_n = przebieg(fn, fn, D)
        roz = max(abs(a - b) for a, b in zip(g_n["saldo"], g["saldo"]))
        roz = max(roz, max(abs(a[1] - b[1]) for a, b in zip(l_n["curve"], l["curve"])))
        g, l = g_n, l_n
        print("  iteracja %d: najwieksza zmiana salda %.4f zl" % (it, roz))
        if roz < 0.01:
            break
    wsp = zloz(gt_t, g["equity"], lt_t, [x[2] for x in l["curve"]])
    suma = zloz(gt_t, g0["equity"], lt_t, [x[2] for x in l0["curve"]])
    sam_gt = [(a, b) for a, b in zip(gt_t, g0["equity"])]
    sam_lt = [(x[0], x[2]) for x in l0["curve"]]
    wyn = {}
    for nazwa, k in (("WSPOLNE KONTO (GT + LT naraz)", wsp), ("suma dwoch niezaleznych krzywych", suma),
                     ("sam Grid Trader", sam_gt), ("sam Level Trader", sam_lt)):
        s = statystyki(k)
        wyn[nazwa] = s
        print("%-34s koniec %9.0f zl (%+8.0f), CAGR %6.2f %%, MaxDD %5.2f %% (%s), CAGR/DD %5.2f" % (
            nazwa, s["koniec"], s["zysk"], s["cagr"], s["dd"], s["dd_t"], s["calmar"]))
    print("Wspolne konto: GT %d transakcji (wynik %.0f zl, hedge %.0f zl), LT %d TP (wynik %.0f zl, rolowanie %.0f zl), "
          "max pozycji LT %d" % (g["n"], g["eq"] - KAPITAL, g["hedge_pnl"], l["tp"], l["eq_end"] - KAPITAL,
                                 -l["roll"], l["max_pos"]))
    # CSV dzienny
    os.makedirs(os.path.join(TU, "wykresy"), exist_ok=True)
    dzien = {}
    for (ts, v), (_, s), in zip(wsp, suma):
        dzien[ts[:10]] = (v, s)
    gd, ld = {}, {}
    for ts, v in zip(gt_t, g["equity"]):
        gd[ts[:10]] = v
    for x in l["curve"]:
        ld[x[0][:10]] = x[2]
    cena = {}
    for ts, cl in zip(lt_sim.H[0], lt_sim.H[4]):
        if START <= ts[:10] <= KONIEC:
            cena[ts[:10]] = cl
    plik = os.path.join(TU, "wykresy", "lt_gt_wspolne_konto.csv")
    with open(plik, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["data", "konto_wspolne", "suma_niezaleznych", "wynik_GT_na_wspolnym", "wynik_LT_na_wspolnym",
                    "US100"])
        lg = ll = None
        for d in sorted(dzien):
            lg = gd.get(d, lg); ll = ld.get(d, ll)
            w.writerow([d, "%.2f" % dzien[d][0], "%.2f" % dzien[d][1],
                        "%.2f" % ((lg or KAPITAL) - KAPITAL), "%.2f" % ((ll or KAPITAL) - KAPITAL),
                        "%.1f" % cena[d] if d in cena else ""])
    print("CSV:", plik)
    wykres(plik, wyn)


def wykres(plik, wyn):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import matplotlib.dates as mdates
    import datetime as dt
    rows = list(csv.reader(open(plik, encoding="utf-8"), delimiter=";"))[1:]
    d = [dt.date.fromisoformat(r[0]) for r in rows]
    wsp = [float(r[1]) for r in rows]
    sm = [float(r[2]) for r in rows]
    g = [float(r[3]) for r in rows]
    lt = [float(r[4]) for r in rows]
    cn, cd = [], []
    for x, r in zip(d, rows):
        if r[5]:
            cd.append(x); cn.append(float(r[5]))
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 7.5), sharex=True, gridspec_kw=dict(height_ratios=[3, 1.4]),
                                 dpi=150)
    for a in (a1, a2):
        a.spines[["top", "right"]].set_visible(False)
        a.grid(axis="y", color="#e6e6e6", lw=0.8)
    s = wyn["WSPOLNE KONTO (GT + LT naraz)"]
    a1.plot(d, wsp, color="#1f5fa8", lw=2.0, label="Konto wspólne: GT + LT naraz (%.0f zł, CAGR %.1f %%, MaxDD %.1f %%)"
            % (s["koniec"], s["cagr"], s["dd"]))
    s2 = wyn["suma dwoch niezaleznych krzywych"]
    a1.plot(d, sm, color="#9a9a9a", lw=1.2, ls="--", label="Suma dwóch niezależnych krzywych (%.0f zł, MaxDD %.1f %%)"
            % (s2["koniec"], s2["dd"]))
    a1.axhline(KAPITAL, color="#bbbbbb", lw=0.8)
    a1.set_ylabel("Kapitał konta, zł")
    a1.set_title("US100: Grid Trader (Bounce na Renko 0,25 % z BES) + Level Trader (krok 2,5 %) na jednym koncie\n"
                 "start 40 000 zł, lot obu EA z % ryzyka od wspólnego salda", fontsize=11, loc="left")
    ax3 = a1.twinx()
    ax3.plot(cd, cn, color="#d08c2b", lw=0.9, alpha=0.7, label="US100 (prawa oś)")
    ax3.set_ylabel("US100", color="#d08c2b")
    ax3.spines[["top"]].set_visible(False)
    h1, l1 = a1.get_legend_handles_labels()
    h2, l2 = ax3.get_legend_handles_labels()
    a1.legend(h1 + h2, l1 + l2, loc="upper left", frameon=False, fontsize=9)
    a2.plot(d, g, color="#2e8b57", lw=1.4, label="wynik Grid Trader")
    a2.plot(d, lt, color="#8e44ad", lw=1.4, label="wynik Level Trader")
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
