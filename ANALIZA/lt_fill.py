"""Level Trader v09: kupno rynkowe poziomu nad Ask (Pending_FillCurrent) — zawsze / tylko po spadku
(Market_OnDropOnly) / wylaczone. US100 H1, staly lot 1, bez hedga i z hedgem EMA D1.
Uruchomienie: python3 lt_fill.py"""
import lt_sim as s

DD = 45.0

def wiersz(step, depth, hedge, fill, regrid):
    r = s.sim(step, depth, hedge=hedge, fill=fill, regrid_pct=regrid)
    a = s.sim(step, depth, hedge=hedge, fill=fill, regrid_pct=regrid, end="2018-01-01")
    b = s.sim(step, depth, hedge=hedge, fill=fill, regrid_pct=regrid, start="2018-01-01")
    print("krok %.1f gl %2.0f %-5s regrid %.0f%% %-6s | %6.0f/r TP/r %5.1f rynk. %4d MaxDD %6.0f (%s) P/DD %4.2f"
          " | 10-17 P/DD %4.2f | 18-26 P/DD %4.2f | maxpoz %2d"
          % (step, depth, "hedge" if hedge else "brak", regrid, fill, r["per_year"], r["tp_per_year"], r["n_mkt"],
             r["maxdd"], r["maxdd_t"], r["profit"] / r["maxdd"], a["profit"] / max(a["maxdd"], 1),
             b["profit"] / max(b["maxdd"], 1), r["max_pos"]), flush=True)

if __name__ == "__main__":
    for hedge in (False, True):
        for fill in ("zawsze", "spadek", "brak"):
            wiersz(2.5, 25.0, hedge, fill, 1.0)
    print("--- kontrolnie: regrid 0 %, krok 2.5 / 25")
    for fill in ("zawsze", "spadek", "brak"):
        wiersz(2.5, 25.0, False, fill, 0.0)
