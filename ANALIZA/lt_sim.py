# -*- coding: utf-8 -*-
"""lt_sim.py — symulator Level Trader v02 na sciezce H1 (US100).

Model EA:
  * szczyt = najwyzsze High calej historii do poprzedniej swiecy (siatka tylko w gore),
  * poziom i = szczyt x (1 - i x krok%), N = ceil(glebokosc / krok),
  * Buy Limit na kazdym wolnym poziomie pod Ask (Pending_Ahead = 0) + kupno rynkowe
    wolnego poziomu, pod ktorym stoi Ask (Pending_FillCurrent), gap = wypelnienie po open,
  * TP = poziom wyzej (poziom 1 -> szczyt), wyjscie po Bid >= TP (gap: po open),
  * staly lot 1 na poziom (wyniki w punktach indeksu na 1 lot),
  * hedge (opcja): rezim EMA250 z LOW na D1, prog gorny +2 %, 1 zamkniecie pod srednia
    = spadek, 5 zamkniec nad progiem = wzrost, prog awaryjny -1 % intrabar; SELL = suma
    longow, rebalans; zdjecie intrabar nad progiem gornym; blokada wejsc w calym rezimie
    spadkowym i gdy hedge stoi (Hedge_BlockLongs = REGIME); zlecenia usuwane,
  * rolowanie kontraktu: luka kwartalna placona przez longi, otrzymywana przez hedge,
  * spread proporcjonalny do ceny: 1,5 pkt przy 26 000.
Sciezka w swiecy: wzrostowa O-L-H-C, spadkowa O-H-L-C.
"""
import csv, math, datetime as dt, os, sys

TU = os.path.dirname(os.path.abspath(__file__))
DANE = os.environ.get("LT_DANE", os.path.join(TU, "..", "..", "Grid-Trader-Piramid-na-Git"))
H1F = "US100.pro_H1_200908310000_202610201800.csv"
D1F = "US100.pro_Daily_200908310000_202610200000.csv"


def czytaj(nazwa, d1):
    t, o, h, l, c = [], [], [], [], []
    with open(os.path.join(DANE, nazwa), newline="", encoding="utf-8-sig") as f:
        for row in csv.reader(f, delimiter="\t"):
            if not row or row[0].startswith("<"):
                continue
            if d1:
                ts, r = row[0].replace(".", "-") + " 00:00:00", row[1:]
            else:
                ts, r = row[0].replace(".", "-") + " " + row[1], row[2:]
            t.append(ts); o.append(float(r[0])); h.append(float(r[1])); l.append(float(r[2])); c.append(float(r[3]))
    return t, o, h, l, c


H = czytaj(H1F, False)
D = czytaj(D1F, True)


def rolowania(t, o, c):
    czasy = [dt.datetime.fromisoformat(x) for x in t]
    out = {}
    for y in sorted({x.year for x in czasy}):
        for m in (3, 6, 9, 12):
            d = dt.date(y, m, 1)
            pt = [d + dt.timedelta(k) for k in range(31)
                  if (d + dt.timedelta(k)).month == m and (d + dt.timedelta(k)).weekday() == 4]
            fr = pt[2]
            od = dt.datetime.combine(fr - dt.timedelta(2), dt.time(12))
            do = dt.datetime.combine(fr - dt.timedelta(1), dt.time(6))
            for k in range(1, len(czasy)):
                if od <= czasy[k - 1] <= do and (czasy[k] - czasy[k - 1]).total_seconds() > 3600:
                    out[k] = o[k] - c[k - 1]
                    break
    return out


ROLL = rolowania(H[0], H[1], H[4])

# --- rezim EMA D1 (stan przed kazdym dniem) ---
EMA_P, BUF, NEED_UP, NEED_DN, EMERG = 250, 2.0, 5, 1, 1.0
dt_, do_, dh_, dl_, dc_ = D
ema = []
a = 2.0 / (EMA_P + 1)
for i, x in enumerate(dl_):
    ema.append(x if i == 0 else ema[-1] + a * (x - ema[-1]))
# stan po zamknieciu dnia i: (up, cntUp, cntDn, ma)
stan = []
up, cu, cd = dc_[0] > ema[0] * (1 + BUF / 100), 0, 0
for i in range(len(dc_)):
    ma = ema[i]; cl = dc_[i]
    cu = cu + 1 if cl > ma * (1 + BUF / 100) else 0
    cd = cd + 1 if cl < ma else 0
    if cu >= NEED_UP: up = True
    elif cd >= NEED_DN: up = False
    stan.append((up, cu, cd, ma))
DIDX = {d[:10]: i for i, d in enumerate(dt_)}

# dla kazdej swiecy H1: indeks ostatniego dnia D1 zamknietego przed jej dniem
H1_DPREV = []
j = -1
dates = dt_
for ts in H[0]:
    day = ts[:10]
    while j + 1 < len(dates) and dates[j + 1][:10] < day:
        j += 1
    H1_DPREV.append(j)


def spread(px):
    return 1.5 * px / 26000.0


def sim(step, depth=40.0, hedge=False, ema_block=False, start="2010-09-01", end="9999",
        lot=1.0, lev=20.0, tp_up=1, risk_pct=None, risk_dd=45.0, cap0=0.0, equal_lot=False,
        fill="zawsze", regrid_pct=0.0):
    """fill: kupno rynkowe poziomu nad Ask (Pending_FillCurrent): zawsze | spadek (Market_OnDropOnly) | brak.
    regrid_pct: siatka idzie za nowym szczytem dopiero o x % (High_RegridPct)."""
    """hedge: hedge EMA + blokada w rezimie; ema_block: sam filtr EMA (bez hedga)."""
    t, o, h, l, c = H
    n_lv = int(math.ceil(depth / step - 1e-9))
    peak = 0.0
    pos = {}              # poziom -> [wejscie, loty]
    armed = set()         # poziomy ze zleceniem Buy Limit
    bal = cap0; tp_cnt = 0; maxdd_pct = 0.0; maxdd_pct_t = ""
    hl = 0.0; hent = 0.0; hreal = 0.0
    up = True; cu = 0; cd = 0; ma = 0.0; dlast = -1; ready = False
    intra_off = False; intra_day = -1
    eq_peak = cap0; maxdd = 0.0; maxdd_t = ""

    def lot_for(i, lv):
        # LOT_RISK: ryzyko poziomu = risk_pct % kapitalu (balans) do spadku risk_dd % od szczytu
        if risk_pct is None:
            return lot
        if equal_lot:
            # ten sam lot na kazdym poziomie, lacznie n_lv x risk_pct % do spadku risk_dd %
            per = sum(lv[j] - max(peak * (1 - risk_dd / 100.0), 0) for j in range(1, n_lv + 1))
            return max(bal, 0.0) * risk_pct * n_lv / 100.0 / per
        e = lv[i]; d = peak * (1 - risk_dd / 100.0)
        if d >= e: d = e * (1 - risk_dd / 100.0)
        return max(bal, 0.0) * risk_pct / 100.0 / (e - d)
    max_lots = 0.0; max_margin = 0.0; max_pos = 0
    hist = []; roll_cost = 0.0; cur_day = None; first = None
    use_reg = hedge or ema_block
    last_z = None; mkt_ok = True; was_blk = False; n_mkt = 0
    max_load = 0.0; max_load_t = ""

    def long_lots():
        return sum(p[1] for p in pos.values())

    def float_at(bid):
        f = sum((bid - p[0]) * p[1] for p in pos.values())
        if hl > 0:
            f += (hent - (bid + spread(bid))) * hl
        return f

    def hedge_set(target, bid):
        nonlocal hl, hent, hreal, bal
        if target > hl + 1e-9:
            hent = (hent * hl + bid * (target - hl)) / target
            hl = target
        elif target < hl - 1e-9:
            r = (hent - (bid + spread(bid))) * (hl - target)
            hreal += r; bal += r
            hl = target
            if hl <= 1e-9:
                hl = 0.0; hent = 0.0

    def tpv(p, lv):
        return lv[p - tp_up] if p - tp_up >= 1 else lv[0]

    for k in range(len(t)):
        ts = t[k]
        if ts < start:
            peak = max(peak, h[k])
        if ts >= end:
            break
        # rezim: kroki maszyny stanu po kazdym zamknietym dniu D1
        dp = H1_DPREV[k]
        while dlast < dp:
            dlast += 1
            m = ema[dlast]; cl = dc_[dlast]
            if not ready:
                up = cl > m * (1 + BUF / 100); ready = dlast >= EMA_P
            cu = cu + 1 if cl > m * (1 + BUF / 100) else 0
            cd = cd + 1 if cl < m else 0
            if cu >= NEED_UP: up = True
            elif cd >= NEED_DN: up = False
            ma = m
            if intra_off and (up or cd > 0):
                intra_off = False
        if ts < start:
            continue
        if first is None:
            first = ts
        if k in ROLL:
            g = ROLL[k]
            cst = g * long_lots()
            bal -= cst; roll_cost += cst
            if hl > 0:
                bal += g * hl; hreal += g * hl
        day = ts[:10]
        if day != cur_day:
            if cur_day is not None:
                hist.append((cur_day, bal + float_at(c[k - 1])))
            cur_day = day
        upper = ma * (1 + BUF / 100)
        emlvl = ma * (1 - EMERG / 100)
        lv = [peak * (1 - i * step / 100.0) for i in range(n_lv + 2)]
        stp = peak * step / 100.0

        pts = [o[k], l[k], h[k], c[k]] if c[k] >= o[k] else [o[k], h[k], l[k], c[k]]
        prev = None
        for px in pts:
            if prev is None:
                evs = [px]
            else:
                lo_, hi_ = min(prev, px), max(prev, px)
                cands = {px}
                for i in range(1, n_lv + 1):
                    bq = lv[i] - spread(lv[i])
                    if lo_ < bq < hi_: cands.add(bq)
                for p in pos:
                    v = tpv(p, lv)
                    if lo_ < v < hi_: cands.add(v)
                if use_reg and ma > 0:
                    for v in (upper, emlvl):
                        if lo_ < v < hi_: cands.add(v)
                evs = sorted(cands, reverse=(px < prev))
            gap = prev is None
            for bid in evs:
                ask = bid + spread(bid)
                for p in list(pos):
                    v = tpv(p, lv)
                    if bid >= v - 1e-9:
                        e, lt = pos.pop(p)
                        bal += ((max(v, bid) if gap else v) - e) * lt
                        tp_cnt += 1
                if use_reg and ma > 0 and ready:
                    if up and bid < emlvl:               # luka awaryjna
                        up = False; cu = 0
                    if intra_off and bid < emlvl:
                        intra_off = False
                if hedge and ma > 0 and ready:
                    ll = long_lots()
                    if ll <= 0:
                        if hl > 0: hedge_set(0.0, bid)
                        intra_off = False
                    elif up:
                        if hl > 0: hedge_set(0.0, bid)
                    elif hl > 0 and not intra_off and bid > upper:
                        hedge_set(0.0, bid); intra_off = True
                    elif hl > 0:
                        hedge_set(ll, bid)                 # rebalans
                    elif not intra_off and bid <= upper:
                        hedge_set(ll, bid)                 # zalozenie
                blocked = use_reg and ma > 0 and ready and (not up or hl > 0)
                if peak <= 0:
                    continue
                z = int(math.floor((peak - ask) / stp + 1e-9))
                if last_z is not None:
                    if z > last_z: mkt_ok = True
                    elif z < last_z: mkt_ok = False
                if was_blk and not blocked: mkt_ok = True
                last_z = z; was_blk = blocked
                if blocked:
                    armed.clear()
                    continue
                for i in range(1, n_lv + 1):
                    if i not in pos and i in armed and ask <= lv[i] + 1e-9:
                        pos[i] = [min(lv[i], ask) if gap else lv[i], lot_for(i, lv)]
                        armed.discard(i)
                if fill != "brak" and (fill == "zawsze" or mkt_ok) and 1 <= z <= n_lv and z not in pos:
                    pos[z] = [ask, lot_for(z, lv)]                    # Pending_FillCurrent
                    mkt_ok = False; n_mkt += 1
                for i in range(1, n_lv + 1):
                    if i not in pos and lv[i] < ask:
                        armed.add(i)
                gap = False
            prev = px
        if h[k] > peak * (1 + regrid_pct / 100.0) or (peak <= 0 and h[k] > 0):
            peak = h[k]
            armed.clear(); last_z = None; mkt_ok = True
        ll = long_lots()
        max_lots = max(max_lots, ll); max_pos = max(max_pos, len(pos))
        max_margin = max(max_margin, (ll + hl) * c[k] / lev)
        for px in (l[k], h[k]):
            eq = bal + float_at(px)
            if eq > eq_peak: eq_peak = eq
            if eq_peak - eq > maxdd:
                maxdd = eq_peak - eq; maxdd_t = ts[:10]
            if eq_peak > 0 and (eq_peak - eq) / eq_peak * 100 > maxdd_pct:
                maxdd_pct = (eq_peak - eq) / eq_peak * 100; maxdd_pct_t = ts[:10]
            if eq_peak > 0:
                # obciazenie konta: obsuniecie od szczytu kapitalu + depozyt otwartych pozycji
                ld = (eq_peak - eq + (ll + hl) * px / lev) / eq_peak * 100
                if ld > max_load:
                    max_load = ld; max_load_t = ts[:10]
    last = k - 1 if ts >= end else k
    hist.append((cur_day, bal + float_at(c[last])))
    yrs = (dt.datetime.fromisoformat(t[last]) - dt.datetime.fromisoformat(first)).days / 365.25
    eq_end = bal + float_at(c[last])
    return dict(step=step, depth=depth, n=n_lv, profit=eq_end, per_year=eq_end / yrs, yrs=yrs,
                maxdd=maxdd, maxdd_t=maxdd_t, maxdd_pct=maxdd_pct, maxdd_pct_t=maxdd_pct_t, eq_end=eq_end, first=first, tp_per_year=tp_cnt / yrs, tp=tp_cnt, n_mkt=n_mkt, max_load=max_load, max_load_t=max_load_t,
                roll=roll_cost, hedge=hreal, max_lots=max_lots, max_pos=max_pos,
                max_margin=max_margin, open_end=len(pos), peak=peak, hist=hist)


def max_hist_dd():
    pk, best = 0, 0
    for hh, ll in zip(D[2], D[3]):
        pk = max(pk, hh); best = max(best, (pk - ll) / pk * 100)
    return best


def stres(step, depth, peak, dd_pct):
    n = int(math.ceil(depth / step - 1e-9))
    bot = peak * (1 - dd_pct / 100)
    s = 0.0
    for i in range(1, n + 1):
        e = peak * (1 - i * step / 100)
        b = bot if bot < e else e * (1 - dd_pct / 100)
        s += e - b
    return s


if __name__ == "__main__":
    print("max hist DD D1 %.2f%%, rolowan %d" % (max_hist_dd(), len(ROLL)))
