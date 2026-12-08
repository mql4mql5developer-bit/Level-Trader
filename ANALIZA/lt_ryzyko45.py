"""Level Trader: % ryzyka na poziom (Lot_Mode = LOT_RISK) liczonego do spadku 45 % od szczytu.
Siatka: krok 2 % szczytu, 20 poziomow (glebokosc 40 %), kapitalizacja (lot z biezacego balansu),
lot ciagly (bez zaokraglen do kroku brokera). Bez hedga i z hedgem EMA D1.
Uruchomienie: python3 lt_ryzyko45.py"""
import datetime as dt
import lt_sim as s

CAP0 = 10000.0
RYZ = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0]


def cagr(r, cap0=CAP0):
    yrs = r["yrs"]
    return ((r["eq_end"] / cap0) ** (1 / yrs) - 1) * 100 if r["eq_end"] > 0 else -100.0


def run(rp, hedge, start="2010-09-01", end="9999"):
    return s.sim(2.0, 40.0, hedge=hedge, start=start, end=end, risk_pct=rp, risk_dd=45.0, cap0=CAP0)


if __name__ == "__main__":
    for hedge in (False, True):
        print("=== %s ===" % ("hedge EMA D1" if hedge else "bez hedga"))
        for rp in RYZ:
            r = run(rp, hedge)
            a = run(rp, hedge, end="2018-01-01")
            b = run(rp, hedge, start="2018-01-01")
            print("ryz/poz %4.2f%%  pelna siatka do -45%% = %4.0f%% | CAGR %5.1f%%  MaxDD %5.1f%% (%s)  CAGR/DD %4.2f"
                  " | 2010-17 CAGR %5.1f%% DD %5.1f%% | 2018-26 CAGR %5.1f%% DD %5.1f%% | kapital %10.0f  maxlot %.2f"
                  % (rp, rp * 20, cagr(r), r["maxdd_pct"], r["maxdd_pct_t"], cagr(r) / max(r["maxdd_pct"], 0.01),
                     cagr(a), a["maxdd_pct"], cagr(b), b["maxdd_pct"], r["eq_end"], r["max_lots"]), flush=True)
