# Level Trader v02 — szerokość siatki na US100 H1 (stały lot, bez hedga i z hedgem EMA D1)

Data: 2026-12-08. Symulator: `ANALIZA/lt_sim.py`, przegląd: `ANALIZA/lt_szerokosc.py`
(dane H1 / D1 US100N z repo Grid-Trader-Piramid-na-Git, do 2026-10-20).

## Założenia testu

- Okres 2010-09-01 – 2026-10-20 (16,1 roku), świece H1, ścieżka w świecy O-L-H-C (wzrostowa) / O-H-L-C (spadkowa).
- Siatka od szczytu historycznego (szczyt tylko rośnie), krok = % ceny szczytu, głębokość 40 % (historyczne
  obsunięcie D1 = 37,5 %, × 1,1 = 41,2 %), czyli N = 40 / krok poziomów.
- Buy Limit na każdym wolnym poziomie, TP = poziom wyżej (najwyższy = szczyt), po TP poziom wraca do gry.
- **Stały lot 1 na poziom**, wyniki w punktach indeksu (1 lot = 1 pkt). Spread 1,5 pkt przy cenie 26 000
  (proporcjonalnie do ceny), rolowanie kwartalne kontraktu (luka płacona przez longi, otrzymywana przez hedge).
- Tryby:
  - **bez hedga** — tylko siatka, bez filtrów,
  - **hedge EMA D1** — reżim EMA250 z LOW D1 (+2 % próg górny, 1 zamknięcie pod średnią = spadek, 5 zamknięć nad
    progiem = wzrost, próg awaryjny −1 % intrabar), SELL = suma longów z rebalansem, zdjęcie intrabar nad progiem,
    blokada nowych wejść w reżimie spadkowym (`Hedge_BlockLongs = REGIME`),
  - **sam filtr EMA** (kontrolnie) — ta sama blokada wejść, bez hedga.
- Miary:
  - **P/DD** = zysk całego okresu / maks. obsunięcie krzywej kapitału (zamknięte + otwarte),
  - **stres** = strata pełnej siatki przy spadku od obecnego szczytu (31 616) o DD × 1,1 — to, co panel EA
    pokazuje jako ryzyko portfela; **P/stres** = zysk roczny / stres,
  - **TP/rok** = liczba złapanych wahań (zamkniętych pozycji na TP) w roku.

## Wyniki — bez hedga (głębokość 40 %)

| Krok % | Poziomy | Zysk / rok | TP / rok | MaxDD (2022-10) | P/DD | Stres | P/stres | P/DD 2010–17 | P/DD 2018–26 | Maks. pozycji |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1,0 | 40 | 17 273 | 156,6 | 91 144 | 3,06 | 261 980 | 6,6 % | 4,6 | 2,7 | 37 |
| 1,5 | 27 | 11 798 | 72,5 | 60 087 | 3,17 | 172 568 | 6,8 % | 4,9 | 2,8 | 24 |
| 2,0 | 20 | 9 078 | 42,0 | 45 499 | 3,22 | 127 828 | 7,1 % | 5,1 | 2,9 | 18 |
| 2,5 | 16 | 6 962 | 26,0 | 35 621 | 3,15 | 100 998 | 6,9 % | 5,0 | 2,8 | 14 |
| 3,0 | 14 | 6 105 | 19,0 | 30 137 | 3,27 | 90 646 | 6,7 % | 4,8 | 2,9 | 12 |
| 3,5 | 12 | 5 291 | 13,7 | 26 016 | 3,28 | 77 863 | 6,8 % | 4,5 | 3,0 | 10 |
| 4,0 | 10 | 4 711 | 11,2 | 22 215 | 3,42 | 60 753 | 7,8 % | 4,8 | 3,0 | 9 |
| 4,5 | 9 | 3 606 | 7,7 | 20 984 | 2,77 | 53 255 | 6,8 % | 4,4 | 2,4 | 8 |
| 5,0 | 8 | 3 535 | 6,8 | 17 305 | 3,30 | 47 337 | 7,5 % | 5,3 | 2,9 | 7 |
| 6,0 | 7 | 3 209 | 5,0 | 15 163 | 3,42 | 45 906 | 7,0 % | 5,2 | 3,0 | 6 |
| 7,0 | 6 | 2 478 | 3,3 | 13 701 | 2,92 | 39 515 | 6,3 % | 4,8 | 2,6 | 5 |
| 8,0 | 5 | 2 343 | 2,8 | 11 878 | 3,18 | 27 215 | 8,6 % | 5,4 | 2,9 | 4 |
| 10,0 | 4 | 1 944 | 1,8 | 7 898 | 3,97 | 20 507 | 9,5 % | 5,4 | 3,6 | 3 |

Kroki pośrednie (1,75 … 5,5) dają P/DD 2,8–3,5 i P/stres 6,0–6,9 % — bez wyraźnego maksimum.

## Wyniki — hedge EMA D1 (głębokość 40 %)

| Krok % | Zysk / rok | TP / rok | MaxDD (2023-03) | P/DD | P/stres | P/DD 2010–17 | P/DD 2018–26 | Wynik hedga | Maks. pozycji |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1,0 | 8 719 | 109,1 | 43 678 | 3,22 | 3,3 % | 2,9 | 2,9 | −44 544 | 19 |
| 1,5 | 5 949 | 50,3 | 30 478 | 3,15 | 3,4 % | 2,4 | 2,9 | −32 439 | 13 |
| 2,0 | 4 518 | 29,0 | 22 850 | 3,19 | 3,5 % | 2,7 | 2,9 | −24 587 | 10 |
| 2,5 | 3 498 | 18,5 | 18 525 | 3,05 | 3,5 % | 2,4 | 2,8 | −22 432 | 8 |
| 3,0 | 3 059 | 12,8 | 15 511 | 3,18 | 3,4 % | 1,8 | 3,0 | −17 381 | 7 |
| 3,5 | 2 530 | 9,4 | 14 259 | 2,86 | 3,2 % | 1,9 | 2,7 | −16 605 | 6 |
| 4,0 | 2 275 | 7,3 | 12 642 | 2,90 | 3,7 % | 2,4 | 2,7 | −13 890 | 5 |
| 5,0 | 1 619 | 4,6 | 9 611 | 2,72 | 3,4 % | 1,7 | 2,5 | −11 699 | 4 |
| 6,0 | 1 651 | 3,2 | 9 443 | 2,82 | 3,6 % | 2,1 | 2,7 | −7 814 | 4 |
| 8,0 | 1 313 | 2,0 | 6 265 | 3,38 | 4,8 % | 1,6 | 3,2 | −7 623 | 3 |
| 10,0 | 996 | 1,2 | 4 393 | 3,66 | 4,9 % | 1,2 | 3,5 | −5 045 | 2 |

Sam filtr EMA bez hedga (kontrolnie): P/DD 2,7–3,5, czyli nie lepiej niż bez filtra, a zysk o ~1/3 niższy
(np. krok 2 %: 6 042 / rok, P/DD 2,85 wobec 9 078 / rok, P/DD 3,22 bez filtra).

## Głębokość siatki 30 % i 50 % (kroki 2–5 %)

- Bez hedga: głębokość 30 % daje prawie ten sam zysk (najgłębsze poziomy rzadko grają) przy niższym stresie —
  P/stres 7,3–7,9 % wobec 7,1–7,8 % przy 40 % i 5,5–5,8 % przy 50 %. P/DD bez zmian (3,1–3,4).
- Z hedgem głębokość nie zmienia wyniku (blokada wejść w spadku zatrzymuje siatkę nad 30 %).
- Przy 30 % ostatnie poziomy kończą się nad historycznym dnem 2022 (−36 %) — przy głębszym krachu siatka nie kupuje.
  40 % pokrywa historyczne obsunięcie i jest rozsądnym ustawieniem domyślnym.

## Wnioski

1. **Przy stałym locie relacja zysku do obsunięcia prawie nie zależy od szerokości siatki.** P/DD bez hedga
   mieści się w 3,0–3,4 dla kroków 1–6 %, P/stres w 6,4–7,8 %. Węższa siatka łapie wielokrotnie więcej wahań
   (2 %: 42 TP / rok, 5 %: 6,8 TP / rok), ale zysk i obsunięcie rosną razem z liczbą poziomów. Szerokość to więc
   wybór liczby złapanych wahań i rozdrobnienia ryzyka, a nie poprawa relacji zysk / ryzyko — ryzyko ustawia się
   lotem na poziom.
2. Pojedyncze „najlepsze” kroki (4,0 %: P/DD 3,42; 4,75 %: 3,47) to dopasowanie siatki do konkretnych dołków
   historii — sąsiednie kroki (4,25 %: 2,79; 4,5 %: 2,77) są wyraźnie gorsze. Nie wybierać kroku po samym maksimum.
3. Kroki 8–10 % mają formalnie najlepsze P/DD (3,2–4,0), ale to 2–3 wahania rocznie i 4–5 poziomów — wynik
   zależy od kilku transakcji, przeczy też celowi „złapać jak najwięcej wahań”.
4. Poniżej 2 % przybywa wahań, ale rośnie liczba jednocześnie otwartych pozycji (1 %: do 37), depozyt i koszt
   rolowania, a lot na poziom przy tym samym ryzyku musi być ~2× mniejszy niż przy 2 % (granica min. lota
   brokera, zaokrąglenia). Zysk na wahanie przy 1 % ≈ 300 pkt, więc spread jeszcze nie przeszkadza.
5. **Hedge EMA D1 obcina zysk i obsunięcie mniej więcej o połowę — P/DD bez poprawy (2,7–3,2 wobec 3,0–3,4).**
   Hedge kosztuje (krok 2 %: −24 587 pkt w 16 lat), w latach 2010–17 wyraźnie pogarsza wynik (P/DD 1,7–2,9 wobec
   4,5–5,3), a w latach 2018–26 ma takie samo P/DD jak wersja bez hedga (2,5–3,0). Jego zaletą jest mniejsza strata w
   długiej bessie (MaxDD 2022 o ~50 % niższe przy tym samym locie) — przy hedgu można grać ~2× większym lotem przy
   tym samym obsunięciu, co daje podobny zysk jak bez hedga. Sam filtr EMA bez hedga jest najgorszy.
6. Obsunięcie wszystkich wariantów pochodzi z bessy 2022 (bez hedga dno 2022-10-13, z hedgem 2023-03-15 —
   hedge zdejmowany intrabar w odbiciach i zakładany ponownie).

## Rekomendacja

- **Krok 2,0–2,5 % ceny szczytu, głębokość 40 % (16–20 poziomów)** — najwięcej wahań (26–42 TP / rok)
  przy P/DD 3,15–3,22, tym samym co szerokie siatki, i rozsądnej liczbie pozycji (14–18). Wynik stabilny w obu
  połówkach (2010–17: 5,0–5,1, 2018–26: 2,8–2,9) i na krokach sąsiednich (1,75–2,75 %: P/DD 3,0–3,3).
- Jeśli liczba pozycji lub min. lot brokera ogranicza: **3,0 %** (14 poziomów, 19 TP / rok, P/DD 3,27).
- **Bez hedga** przy lotach liczonych z ryzyka do DD × 1,1 (panel EA). Z hedgem EMA D1 te same kroki
  (2,0–3,0 %) zachowują się tak samo pod względem P/DD; hedge wybierać, gdy ważniejsza jest płytsza strata w długiej
  bessie niż wynik — wtedy z ~2× większym lotem dla podobnego zysku.
- Lot: przy kroku 2 % stres pełnej siatki = 127 828 pkt × lot (spadek o 41,2 % od obecnego szczytu), historyczne
  MaxDD = 45 499 pkt × lot. Przykład: przy 1 USD / pkt na 1 lot i stresie = 50 % kapitału 10 000 USD lot na poziom
  ≈ 0,04.

## Ograniczenia

- Test punktowy na jednym instrumencie (US100), stały lot przez 16 lat — wynik w punktach przeważają lata
  wysokich cen (2018–26). Proporcje między krokami są wiarygodniejsze niż wartości bezwzględne.
- Swap dzienny nie jest liczony (tylko spread i rolowanie kwartalne). Przy wielu pozycjach (krok < 2 %) swap
  długich pozycji obniży wynik proporcjonalnie do liczby otwartych lotów.
- Ścieżka w świecy H1 przybliżona (O-L-H-C / O-H-L-C); TP i wejście w tej samej świecy mogą być niedoszacowane
  przy bardzo wąskich krokach (< 1,5 %).
- Symulator odwzorowuje logikę EA v02, ale EA nie było kompilowane ani testowane w MT5 — wyniki do potwierdzenia
  w testerze strategii.
