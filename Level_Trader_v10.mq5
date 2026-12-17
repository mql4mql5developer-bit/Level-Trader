//+------------------------------------------------------------------+
//|                         Level Trader                             |
//|        Siatka poziomów kupna od szczytu, TP poziom wyżej (MQL5)  |
//+------------------------------------------------------------------+
//| Historia zmian jest prowadzona w osobnym pliku:                  |
//|   Level_Trader_CHANGELOG.md                                      |
//+------------------------------------------------------------------+
//| JAK DZIAŁA EKSPERT                                               |
//|                                                                  |
//| EA gra tylko BUY na symbolu wykresu. Konto musi być typu         |
//| hedging (każdy poziom to osobna pozycja).                        |
//|                                                                  |
//| 1. SIATKA POZIOMÓW. Od szczytu (cała historia, N świec albo      |
//|    wpisany ręcznie) EA odkłada Level_Count poziomów kupna co     |
//|    Level_StepPct % ceny szczytu albo co Level_StepPoints punktów |
//|    (poziom i = szczyt − i × krok). Nowy wyższy szczyt przesuwa   |
//|    siatkę w górę dopiero, gdy przebije szczyt siatki o           |
//|    High_RegridPct % (niższy — tylko bez otwartych longów). Przy  |
//|    każdym przeliczeniu (też po zmianie inputów) EA usuwa         |
//|    wszystkie swoje zlecenia oczekujące i stawia nowe na nowych   |
//|    poziomach.                                                    |
//|                                                                  |
//| 2. WEJŚCIE. Jedynym wyzwalaczem jest spadek ceny do poziomu:     |
//|    Entry_Mode = zlecenia Buy Limit na wolnych poziomach pod ceną |
//|    albo kupno rynkowe, gdy Ask zejdzie do poziomu (bez zleceń).  |
//|    Pending_FillCurrent dokupuje rynkowo wolny poziom tuż nad     |
//|    ceną; przy Market_OnDropOnly tylko po spadku pod niego (oraz  |
//|    raz po starcie i po zdjęciu blokady) — przy wzroście przez    |
//|    puste poziomy EA ich nie kupuje. Na każdym poziomie stoi      |
//|    najwyżej jedna pozycja.                                       |
//|                                                                  |
//| 3. WYJŚCIE. Pozycja od razu dostaje Take Profit na poziomie      |
//|    wyżej (TP_LevelsUp), najwyższa — na szczycie. Po TP poziom    |
//|    jest wolny i EA znów stawia na nim zlecenie / czeka na cenę.  |
//|                                                                  |
//| 4. WOLUMEN. Lot poziomu = lot standardowy × mnożnik poziomu      |
//|    (lista Lot_Multipliers, ostatni powtarzany, plus wzrost       |
//|    Lot_GrowthPct na poziom) albo lot z % ryzyka kapitału EA do   |
//|    poziomu obsunięcia (Lot_Mode = LOT_RISK).                     |
//|                                                                  |
//| 5. FILTRY. Reżim EMA (domyślnie EMA250 z LOW na D1, próg górny,  |
//|    potwierdzenia świec, próg awaryjny intrabar), SuperTrend D1,  |
//|    czas i spread. Filtr blokuje tylko NOWE wejścia; zlecenia     |
//|    oczekujące są wtedy usuwane (Blocked_Orders).                 |
//|                                                                  |
//| 6. HEDGE. W reżimie spadkowym EMA EA może zabezpieczyć longi     |
//|    pozycją SELL (Hedge_Ratio). Hedge schodzi po zamknięciach nad |
//|    progiem górnym albo intrabar po przebiciu progu; ręczne       |
//|    zamknięcie blokuje go (zmienna globalna LT<magic>_HLOCK).     |
//|                                                                  |
//| 7. RYZYKO. Kapitał EA = Capital_Pct % balansu albo equity konta  |
//|    (Risk_Base); od niego liczone są lot z ryzyka, limity, % w    |
//|    panelach i krzywa kapitału. Bez SL ryzyko poziomu i portfela  |
//|    liczone jest do historycznego obsunięcia × 1,1 albo obsunięcia|
//|    zadanego (Risk_DropMode). Opcjonalny limit łącznego ryzyka    |
//|    blokuje kolejne poziomy. Dziennik: każdy komunikat z czasem   |
//|    SERWERA.                                                      |
//|                                                                  |
//| 8. PANELE. USTAWIENIA, POZYCJE (tabela poziomów z ryzykiem       |
//|    każdego poziomu i narastająco, ryzyko portfela, hedge, sekcja |
//|    po zdjęciu hedga, krzywa kapitału EA na tle ceny) i RYNEK /   |
//|    HEDGE — przeciągane, zwijane, przewijane. Linie poziomów.     |
//|    Wynik zrealizowany EA obejmuje wszystkie pozycje otwarte      |
//|    przez EA (Magic / Hedge_Magic), także zamknięte ręcznie, na   |
//|    SL, stop out albo przez inny program.                         |
//+------------------------------------------------------------------+
#property copyright "https://www.mql5.com/en/users/investingtrek"
#property link      "https://www.mql5.com/en/users/investingtrek/seller"
#property version   "1.0"
// Logo InvestingTrek w oknie „Ogólne” eksperta i w Nawigatorze. Plik .ico
// musi leżeć obok pliku .mq5 przy kompilacji (wkompilowuje się w .ex5).
#property icon      "InvestingTrek.ico"
#property description "Level Trader: siatka poziomów kupna od szczytu, Take Profit na poziomie wyżej, filtry EMA i SuperTrend D1, hedge na reżimie EMA."
#include <Trade\Trade.mqh>
#include <Canvas\Canvas.mqh>   // wykres krzywej kapitału w panelu POZYCJE

CTrade trade;        // longi siatki i zlecenia oczekujące (Magic)
CTrade hedgeTrade;   // pozycje zabezpieczające (Hedge_Magic)

//===========================================================================+
//| 1. TYPY WYLICZENIOWE                                                     |
//|                                                                          |
//| Kolejność elementów jest ISTOTNA: MQL5 zapisuje w plikach .set liczbę,   |
//| a nie nazwę, więc nowe pozycje dopisujemy zawsze na KOŃCU listy.         |
//===========================================================================+
enum ENUM_LT_ENTRY
{
   ENTRY_PENDING = 0,  // Zlecenia oczekujace Buy Limit na poziomach
   ENTRY_MARKET  = 1   // Kupno rynkowe, gdy cena dojdzie do poziomu (bez zlecen)
};

enum ENUM_LT_STEP
{
   STEP_PCT    = 0,  // Co x % ceny szczytu
   STEP_POINTS = 1   // Co x punktow
};

enum ENUM_LT_HIGH
{
   HIGH_ALLTIME = 0,  // Szczyt calej historii (D1 / W1 / MN1)
   HIGH_BARS    = 1,  // Najwyzsze High z N swiec
   HIGH_MANUAL  = 2   // Szczyt wpisany recznie
};

enum ENUM_LT_LOTMODE
{
   LOT_FIXED = 0,  // Staly lot standardowy x mnoznik poziomu
   LOT_RISK  = 1   // Lot z % ryzyka kapitalu do poziomu obsuniecia
};

enum ENUM_LT_BLOCKED
{
   BLOCKED_DELETE = 0,  // Usun zlecenia oczekujace
   BLOCKED_KEEP   = 1   // Zostaw postawione zlecenia (nie stawiaj nowych)
};

enum ENUM_RISK_BASE
{
   RISK_BASE_BALANCE = 0,  // Balans
   RISK_BASE_EQUITY  = 1   // Equity
};

enum ENUM_RISK_DROP
{
   RDROP_HIST_X11 = 0,  // Historyczne obsuniecie + 10% rezerwy
   RDROP_SET      = 1   // Obsuniecie zadane w % (input nizej)
};

enum ENUM_HEDGE_MODE
{
   HEDGE_OFF = 0,  // Wylaczony
   HEDGE_ON  = 1   // Wlaczony — hedge na rezimie sredniej filtra EMA
};

enum ENUM_HEDGE_BLOCK
{
   HEDGE_BLOCK_OFF    = 0,  // Nie blokuj — siatka gra niezaleznie od hedga
   HEDGE_BLOCK_REGIME = 1,  // Caly rezim spadkowy
   HEDGE_BLOCK_OPEN   = 2   // Tylko dopoki hedge FAKTYCZNIE stoi
};

//===========================================================================+
//| 2. PARAMETRY WEJŚCIOWE                                                   |
//===========================================================================+
input string I_Cap = ">>  >>  >>  >>";               //=== Kapital dla EA ===
input int    Capital_Pct           = 100;            // % kapitalu konta dla tego EA (1..100)
input ENUM_RISK_BASE Risk_Base     = RISK_BASE_BALANCE; // Kapital konta: balans albo equity
input string break_cap             = "";             //-

input string I_Main = ">>  >>  >>  >>";              //=== Ustawienia ogolne ===
input int    Magic                 = 501;            // Magic Number longow siatki
input ENUM_LT_ENTRY Entry_Mode     = ENTRY_PENDING;  // Sposob wejscia na poziomie
input int    Slippage              = 50;             // Max. poslizg zlecen rynkowych (punkty)
input bool   DeleteOrdersOnRemove  = true;           // Usunac zlecenia oczekujace przy usunieciu EA?
input string break_main            = "";             //-

input string I_Grid = ">>  >>  >>  >>";              //=== Siatka poziomow ===
input ENUM_LT_HIGH High_Mode       = HIGH_ALLTIME;   // Zrodlo szczytu siatki
input ENUM_TIMEFRAMES High_TF      = PERIOD_D1;      // HIGH_BARS: timeframe swiec
input int    High_Bars             = 600;            // HIGH_BARS: ile swiec wstecz
input double High_Manual           = 0.0;            // HIGH_MANUAL: cena szczytu
input bool   High_FollowNewHigh    = true;           // Przesuwac siatke w gore za nowym szczytem?
input double High_RegridPct        = 1.0;            // Auto: przeliczyc siatke, gdy szczyt zmieni sie o min. x % (0 = kazda zmiana)
input ENUM_LT_STEP Level_StepMode  = STEP_PCT;       // Odstep poziomow: % ceny szczytu albo punkty
input double Level_StepPct         = 2.5;            // Odstep poziomow w % ceny szczytu
input double Level_StepPoints      = 2000;           // Odstep poziomow w punktach
input int    Level_Count           = 10;             // Liczba poziomow do rozstawienia
input int    TP_LevelsUp           = 1;              // TP: ile poziomow wyzej (najwyzszy = szczyt)
input int    Pending_Ahead         = 0;              // Zlecenia na ilu wolnych poziomach pod cena (0 = wszystkich)
input bool   Pending_FillCurrent   = true;           // Zlecenia: kupic rynkowo wolny poziom, pod ktorym juz jest cena?
input bool   Market_OnDropOnly     = true;           // Kupno rynkowe poziomu tylko po spadku pod niego (nie przy wzroscie)?
input ENUM_LT_BLOCKED Blocked_Orders = BLOCKED_DELETE; // Gdy filtr blokuje wejscia: zlecenia oczekujace
input string break_grid            = "";             //-

input string I_Lot = ">>  >>  >>  >>";               //=== Wielkosc pozycji ===
input ENUM_LT_LOTMODE Lot_Mode     = LOT_FIXED;      // Wolumen: staly lot albo z % ryzyka
input double StartLots             = 0.001;          // Lot standardowy (poziom z mnoznikiem 1)
input string Lot_Multipliers       = "1";            // Mnozniki poziomow 1,2,3... po przecinku (ostatni powtarzany)
input double Lot_GrowthPct         = 0.0;            // Mnoznik rosnie o x % na kazdy poziom nizej (0 = wylacz)
input double Risk_PercentPerLevel  = 0.5;            // LOT_RISK: ryzyko poziomu z mnoznikiem 1 (% kapitalu EA)
input bool   Risk_AllowMinLot      = false;          // LOT_RISK: min. lot brokera, gdy z ryzyka wychodzi mniej?
input double Risk_MaxLots          = 0.0;            // Max. lot jednej pozycji (0 = bez limitu)
input string break_lot             = "";             //-

input string I_Risk = ">>  >>  >>  >>";              //=== Ryzyko portfela ===
input ENUM_RISK_DROP Risk_DropMode = RDROP_SET;      // Bez SL: max. ryzyko liczone do
input double Risk_DropPct          = 45.0;           // Obsuniecie zadane w % od szczytu
input int    Risk_HistDDBars       = 0;              // Obsuniecie: ile swiec D1 wstecz (0 = cala historia)
input bool   Risk_UseTotalLimit    = false;          // Limit lacznego ryzyka (otwarte + kolejne poziomy)?
input double Risk_MaxTotalPct      = 30.0;           // Max. laczne ryzyko (% kapitalu EA)
input string break_risk            = "";             //-

input string I_Ema = ">>  >>  >>  >>";               //=== Filtr trendu EMA (rezim wspolny z hedgem) ===
input bool   EmaFilter_Use         = false;          // Wlacz filtr EMA (nowe longi tylko w trendzie wzrostowym)?
input ENUM_TIMEFRAMES EmaFilter_TF = PERIOD_D1;      // Timeframe sredniej
input int    EmaFilter_Period      = 250;            // Okres sredniej
input ENUM_MA_METHOD EmaFilter_Method = MODE_EMA;    // Metoda sredniej
input ENUM_APPLIED_PRICE EmaFilter_Price = PRICE_LOW; // Cena, z ktorej liczona jest srednia
input double EmaFilter_BufferPct   = 2.0;            // Prog GORNY: ile % NAD srednia konczy trend spadkowy
input int    EmaFilter_EntryBars   = 0;              // Ile zamkniec POD srednia zaczyna trend spadkowy (0 = jedno)
input int    EmaFilter_ExitBars    = 5;              // Zamkniec NAD progiem gornym konczacych spadek (0 = jedno)
input double EmaFilter_EmergencyPct = 1.0;           // Intrabar: % pod srednia = spadek OD RAZU (0 = wylacz)
input string break_ema             = "";             //-

input string I_St = ">>  >>  >>  >>";                //=== Filtr trendu SuperTrend ===
input bool   ST_Filter_Use         = false;          // Wlacz filtr ST (nowe longi tylko przy linii ST w gore)?
input ENUM_TIMEFRAMES ST_Filter_TF = PERIOD_D1;      // Timeframe SuperTrenda
input int    ST_Filter_Period      = 10;             // Okres ATR SuperTrenda
input double ST_Filter_Multiplier  = 3.5;            // Mnoznik ATR SuperTrenda
input int    ST_Filter_Lookback    = 200;            // Lookback (swiec historii do stabilizacji linii)
input string break_st              = "";             //-

input string I_Hedge = ">>  >>  >>  >>";             //=== Hedge na rezimie EMA ===
input ENUM_HEDGE_MODE Hedge_Mode   = HEDGE_OFF;      // Wlacz hedge?
input int    Hedge_Magic           = 1501;           // Magic pozycji hedgujacych (MUSI byc rozny od Magic)
input double Hedge_Ratio           = 1.0;            // Jaka czesc ekspozycji long hedgujemy (1.0 = pelna)
input double Hedge_RebalanceMin    = 0.0;            // Martwa strefa rebalansu w lotach (0 = sam krok wolumenu)
input ENUM_HEDGE_BLOCK Hedge_BlockLongs = HEDGE_BLOCK_REGIME; // Kiedy blokowac nowe wejscia siatki
input bool   Hedge_AutoExit        = true;           // Zdejmowac hedge automatycznie? false = tylko dziennik
input bool   Hedge_ManualLockPerm  = false;          // Blokada po recznym zdjeciu do usuniecia EA? false = srednia
input bool   Hedge_ExitIntrabar    = true;           // Zdejmowac hedge intrabar (gdy cena przebije prog gorny)?
input double Hedge_IntrabarBufferPct = 0.0;          // Zdjecie intrabar: % za progiem gornym
input string break_hedge           = "";             //-

input string I_Time = ">>  >>  >>  >>";              //=== Filtry czasu i spreadu ===
input bool   UseTimeLimit          = false;          // Nowe wejscia tylko w oknie czasu?
input int    StartTradingHour      = 9;              // Start okna: godzina (czas serwera)
input int    StartTradingMinute    = 0;              // Start okna: minuta
input int    EndTradingHour        = 21;             // Koniec okna: godzina
input int    EndTradingMinute      = 55;             // Koniec okna: minuta
input bool   UseSpreadFilter       = false;          // Filtr spreadu dla nowych wejsc?
input int    MaxSpread             = 300;            // Max. spread (punkty)
input string break_time            = "";             //-

input string I_Panel = ">>  >>  >>  >>";             //=== Panele i linie ===
input bool   ShowPanels            = true;           // Wyswietlaj panele na wykresie?
input int    PanelRefreshSec       = 5;              // Co ile sekund odswiezac panele (0 = kazdy tick)
input int    Panel1_X              = 5;              // Panel USTAWIENIA: pozycja X (piksele)
input int    Panel1_Y              = 25;             // Panel USTAWIENIA: pozycja Y (piksele)
input int    Panel1_Width          = 380;            // Panel USTAWIENIA: szerokosc przy AutoWidth = false
input bool   Panel1_AutoWidth      = true;           // Panel USTAWIENIA: dopasowac szerokosc do tresci?
input bool   Panel1_Expanded       = true;           // Panel USTAWIENIA: rozwiniety na starcie?
input int    Panel2_X              = 360;            // Panel POZYCJE: pozycja X (piksele)
input int    Panel2_Y              = 25;             // Panel POZYCJE: pozycja Y (piksele)
input int    Panel2_Width          = 600;            // Panel POZYCJE: szerokosc przy AutoWidth = false
input bool   Panel2_AutoWidth      = true;           // Panel POZYCJE: dopasowac szerokosc do tresci?
input bool   Panel2_Expanded       = true;           // Panel POZYCJE: rozwiniety na starcie?
input int    Panel3_X              = 1000;           // Panel RYNEK / HEDGE: pozycja X (piksele)
input int    Panel3_Y              = 25;             // Panel RYNEK / HEDGE: pozycja Y (piksele)
input int    Panel3_Width          = 400;            // Panel RYNEK / HEDGE: szerokosc przy AutoWidth = false
input bool   Panel3_AutoWidth      = true;           // Panel RYNEK / HEDGE: dopasowac szerokosc do tresci?
input bool   Panel3_Expanded       = true;           // Panel RYNEK / HEDGE: rozwiniety na starcie?
input int    PanelColGap           = 14;             // Odstep miedzy kolumna opisow a danych (px)
input int    PanelFontSize         = 8;              // Rozmiar czcionki w panelach
input string PanelFontName         = "Consolas";     // Czcionka paneli (najlepiej o stalej szerokosci)
input color  PanelBgColor          = C'22,28,38';    // Kolor tla paneli
input color  PanelHeaderColor      = C'70,130,180';  // Kolor paska naglowka
input color  PanelLabelColor       = clrGainsboro;   // Kolor etykiet
input color  PanelValueColor       = C'90,190,255';  // Kolor wartosci
input color  PanelSectionColor     = C'255,200,80';  // Kolor naglowkow sekcji
input bool   PanelTransparent      = false;          // Tlo paneli przezroczyste (za wykresem)?
input bool   PanelRememberPos      = true;           // Zapamietac pozycje i stan paneli miedzy restartami?
input bool   Lines_Show            = true;           // Rysowac linie poziomow na wykresie?
input color  Lines_FreeColor       = C'90,110,140';  // Linia: poziom wolny
input color  Lines_OrderColor      = clrDodgerBlue;  // Linia: poziom ze zleceniem
input color  Lines_PosColor        = clrLimeGreen;   // Linia: poziom z pozycja
input color  Lines_PeakColor       = clrGold;        // Linia: szczyt siatki
input color  Lines_DDColor         = clrTomato;      // Linia: poziom obsuniecia (ryzyko)
input bool   EqChart_Show          = true;           // Wykres krzywej kapitalu w panelu POZYCJE?
input int    EqChart_HeightPx      = 200;            // Wykres kapitalu: wysokosc (piksele)
input color  EqChart_CapColor      = clrLimeGreen;   // Wykres kapitalu: kolor linii kapitalu EA
input color  EqChart_IdxColor      = clrLightSkyBlue; // Wykres kapitalu: kolor linii instrumentu

//===========================================================================+
//| 3. STAŁE I ZMIENNE GLOBALNE                                              |
//===========================================================================+
#define LT_MAX_LEVELS     500   // twardy limit liczby poziomów
#define ENTRY_GUARD_SEC    10   // po kupnie rynkowym ten sam poziom nie wcześniej niż po x s
#define LEVEL_RETRY_SEC    30   // po błędzie zlecenia poziom czeka x s
#define HEDGE_RETRY_SEC    30   // odstęp prób otwarcia / rebalansu hedga
#define HEDGE_SYNC_SEC      5   // po operacji EA na hedgu nie wykrywamy ręcznych zmian

string   MySymbol = "";
double   bid = 0.0, ask = 0.0;
double   minLot = 0.0, maxLot = 0.0, lotStep = 0.0;
double   contractSize = 0.0, pointSize = 0.0, tickValue = 0.0, tickSize = 0.0;
int      digi = 2;
int      spreadPts = 0;
double   stopsDist = 0.0;     // SYMBOL_TRADE_STOPS_LEVEL w cenie

// --- siatka ---
double   g_peak       = 0.0;  // szczyt siatki
double   g_step       = 0.0;  // odstęp poziomów w cenie (stały w całej siatce)
int      g_levelCount = 0;    // faktyczna liczba poziomów (cena > 0)
double   g_lvl[];             // [0] = szczyt, [i] = poziom i (1..g_levelCount), [N+1] = dno
double   g_lvlLots[];         // planowany lot poziomu
double   g_mult[];            // mnożniki z Lot_Multipliers
datetime g_peakBar    = 0;    // świeca H1, na której ostatnio liczono szczyt
bool     g_regrid     = false;// siatka przeliczona — stare zlecenia do usunięcia przed nowymi
#define  LT_NOZONE    -1000000
int      g_lastZone   = LT_NOZONE; // strefa (poziom nad Ask) z poprzedniego ManageGrid
bool     g_mktOK      = true;      // Market_OnDropOnly: wolno kupić rynkowo poziom bieżącej strefy
bool     g_wasBlocked = false;     // wejścia zablokowane / wstrzymane w poprzednim ManageGrid
string   g_gridKey    = "";   // szczyt + krok — zmiana = przerysowanie linii

// --- stan poziomów (ScanLevels, co tick) ---
ulong    g_posTk[];   int g_posCnt[];  double g_posLots[]; double g_posEntry[]; double g_posPnl[];
ulong    g_ordTk[];   double g_ordLots[];
ulong    g_ordDel[];  int g_ordDelCnt = 0;   // zlecenia do usunięcia (nieaktualna cena, duplikaty)
int      g_offCnt = 0;  double g_offLots = 0.0;  double g_offPnl = 0.0;  // longi EA poza siatką
double   g_riskPeak = 0.0;  // najwyższe wejście longa EA (ScanLevels)
datetime g_lvlRetryAt[];
int      g_lastBuyLevel = -1;
datetime g_lastBuyAt    = 0;
int      g_zone         = -1;  // poziom, pod którym stoi Ask (Ask w (poz. z+1, poz. z])
string   g_blockWhy     = "";  // powód blokady nowych wejść (panel)
string   g_softWhy      = "";
bool     g_ui           = true;   // panele i linie (wyłączone w testerze bez wizualizacji)
string   g_riskWhy      = "";  // ostatni powód odrzucenia wg ryzyka (panel)
ENUM_ORDER_TYPE_TIME g_ordTimeType = ORDER_TIME_GTC;

// --- historia ceny: szczyt i obsunięcie ---
double   g_histHigh   = 0.0;
ENUM_TIMEFRAMES g_histHighTF = PERIOD_D1;
double   g_histDDPct  = 0.0;
ENUM_TIMEFRAMES g_histDDTF = PERIOD_D1;
int      g_histDDBars = 0;
datetime g_histRiskDay = 0;

// --- reżim EMA ---
int      g_hEmaFilter = INVALID_HANDLE;
bool     g_trendReady = false, g_trendUp = true;
double   g_trendMA = 0.0, g_trendClose = 0.0;
int      g_trendCntUp = 0, g_trendCntDown = 0;
datetime g_trendBarTime = 0;
string   g_trendCtx = "";

// --- SuperTrend filtra ---
int      g_hATR_Filter = INVALID_HANDLE;
double   stFilter_Level = 0.0;
int      stFilter_Dir   = 0;
datetime g_stFilterBarTime = 0, g_stFilterRetryAt = 0;

// --- hedge ---
double   g_hedgeLots = 0.0, g_hedgeAvg = 0.0, g_hedgeFloat = 0.0;
datetime g_hedgeOpened = 0;
double   g_hedgeExpected = 0.0;
datetime g_hedgeOpAt = 0;
bool     g_hedgeManualOff = false;
datetime g_hedgeManualAt = 0;
bool     g_hedgeExitNoted = false;
bool     g_hedgeIntraOff = false, g_hedgeIntraNoted = false;
datetime g_hedgeIntraBar = 0;

// --- statystyki z historii ---
double   g_statRealized = 0.0;     // zrealizowany wynik longów siatki
int      g_statTPCnt = 0;          // zamknięcia na TP
double   g_statTPProfit = 0.0;
int      g_statOtherCnt = 0;       // inne zamknięcia (ręczne, SL, SO, inny program)
double   g_statOtherProfit = 0.0;
double   g_hedgeRealized = 0.0;    // zrealizowany wynik hedga
bool     g_statDirty = true;
datetime g_statAt = 0;

// --- panele ---
#define PNL_HDR_H          20
#define PNL_PAD             6
#define PNL_BTN_W          18
#define PNL_MAXROWS       700
#define PNL_MINW          180
#define PNL_TEXT_SAFETY     6
#define PNL_LBL_CHUNK      60   // OBJ_LABEL pokazuje najwyżej 63 znaki — dłuższy wiersz w kawałkach
#define PNL_BTN_GAP         2
#define PNL_MIN_ROWS        3
#define PNL_BOTTOM_MARGIN   8
#define PROW_KV             0
#define PROW_SECTION        1
#define PROW_FULL           2
#define PROW_SPACER         3
#define PROW_CHART          4   // wiersz zajęty przez wykres krzywej kapitału (bez tekstu)
#define PNL_COUNT           3

struct LTPanel
{
   string prefix;      // przedrostek nazw obiektów na wykresie
   string title;       // tytuł na pasku nagłówka
   int    x;
   int    y;
   int    width;
   int    labelW;      // szerokość kolumny etykiet (px)
   bool   autoW;
   int    fixedW;
   bool   expanded;
   int    dragDX;
   int    dragDY;
   int    rowsDrawn;   // ile slotów ekranowych narysowano
   int    scroll;      // pierwszy widoczny wiersz bufora
   string calibTtl;    // tytuł z poprzedniej kalibracji
};

LTPanel g_panel[PNL_COUNT];
int     g_panelDrag  = -1;
double  g_panelTextK = 1.0;   // korekta pomiaru tekstu (skalowanie DPI)
double  g_lblCharW   = 0.0;   // szerokość znaku czcionki paneli zmierzona z narysowanej etykiety (px)
string  g_lblCharKey = "";    // czcionka i rozmiar, dla których zmierzono g_lblCharW

string  g_rowLabel[];
string  g_rowValue[];
color   g_rowColor[];
int     g_rowType[];
string  g_rowBtn[];          // przycisk w nagłówku sekcji ("EQ" = przyciski wykresu, "" = brak)
int     g_rowCount = 0;

// --- wykres krzywej kapitału EA na tle instrumentu (panel POZYCJE, jak Grid Trader) ---
// Wykres zajmuje w buforze panelu kilka wierszy PROW_CHART; render kładzie na nich
// jeden OBJ_BITMAP_LABEL z obrazem z CCanvas, przycinany OBJPROP_YOFFSET przy przewinięciu.
#define EQ_RANGES       5     // Całość, 2 lata, 1 rok, Od 1.01, 6 mies.
#define EQ_MINW       460     // minimalna szerokość panelu z wykresem (px)
#define EQ_PLOT_PAD     6     // margines między ramką obszaru wykresu a krzywymi (px)
CCanvas  g_eqCanvas;
bool     g_eqCanvasOK  = false;
int      g_eqCanvasW   = 0;
int      g_eqCanvasH   = 0;
int      g_eqRange     = 0;          // wybrany zakres (EqRangeName)
bool     g_eqHidden    = false;      // wykres ukryty przyciskiem „Ukryj”
int      g_eqRow0      = -1;         // pierwszy wiersz wykresu w buforze (-1 = brak)
int      g_eqRows      = 0;
datetime g_eqDealT[];                // czasy transakcji EA
double   g_eqDealCum[];              // skumulowany wynik zrealizowany po każdej transakcji
datetime g_eqFirst     = 0;          // pierwsza transakcja EA (0 = brak historii)
int      g_eqDealsSeen = -1;
datetime g_eqScanAt    = 0;
string   g_eqDiag      = "";

#define CLR_GOOD   C'150,230,150'
#define CLR_BAD    C'255,110,110'
#define CLR_WARN   C'255,200,80'
#define CLR_MUTED  C'130,140,155'
#define CLR_HDR    C'150,160,175'
#define CLR_INFO   C'150,200,255'
#define CLR_SUM    C'200,210,225'

//===========================================================================+
//| 4. ZDARZENIA TERMINALA                                                   |
//===========================================================================+
int OnInit()
{
   MySymbol = _Symbol;

   if(Magic == Hedge_Magic)
   {
      Print(SrvTs(), "BŁĄD: Hedge_Magic musi być różny od Magic.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(Capital_Pct < 1 || Capital_Pct > 100)
   {
      Print(SrvTs(), StringFormat("BŁĄD: Capital_Pct=%d musi leżeć w zakresie 1..100 — EA zatrzymany.", Capital_Pct));
      return INIT_PARAMETERS_INCORRECT;
   }
   if(Level_Count < 1)
   {
      Print(SrvTs(), "BŁĄD: Level_Count musi być >= 1.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if((Level_StepMode == STEP_PCT && Level_StepPct <= 0.0) ||
      (Level_StepMode == STEP_POINTS && Level_StepPoints <= 0.0))
   {
      Print(SrvTs(), "BŁĄD: odstęp poziomów musi być większy od zera.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(High_Mode == HIGH_MANUAL && High_Manual <= 0.0)
   {
      Print(SrvTs(), "BŁĄD: High_Mode = HIGH_MANUAL wymaga ceny szczytu w High_Manual.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Print(SrvTs(), "BŁĄD: Level Trader wymaga konta typu HEDGING — każdy poziom jest osobną "
            "pozycją, a hedge osobną pozycją SELL. Na koncie netting pozycje by się zlewały.");
      return INIT_FAILED;
   }
   if(Level_Count > LT_MAX_LEVELS)
      Print(SrvTs(), StringFormat("UWAGA: Level_Count %d ograniczony do %d.", Level_Count, LT_MAX_LEVELS));

   trade.SetExpertMagicNumber(Magic);
   trade.SetDeviationInPoints(Slippage);
   trade.SetTypeFillingBySymbol(MySymbol);
   hedgeTrade.SetExpertMagicNumber(Hedge_Magic);
   hedgeTrade.SetDeviationInPoints(Slippage);
   hedgeTrade.SetTypeFillingBySymbol(MySymbol);

   long expMode = SymbolInfoInteger(MySymbol, SYMBOL_EXPIRATION_MODE);
   g_ordTimeType = ((expMode & SYMBOL_EXPIRATION_GTC) != 0) ? ORDER_TIME_GTC : ORDER_TIME_DAY;
   if(g_ordTimeType == ORDER_TIME_DAY)
      Print(SrvTs(), "Symbol nie przyjmuje zleceń GTC — zlecenia oczekujące będą dzienne i odnawiane.");

   g_ui = ShowPanels && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   ParseMultipliers();
   GetData();

   // Średnia reżimu: zawsze — filtr, hedge i panel korzystają z jednego stanu.
   g_hEmaFilter = iMA(MySymbol, EmaFilter_TF, EmaFilter_Period, 0, EmaFilter_Method, EmaFilter_Price);
   if(g_hEmaFilter == INVALID_HANDLE)
      Print(SrvTs(), "UWAGA: nie udało się utworzyć średniej reżimu — błąd ", GetLastError());
   if(ST_Filter_Use)
   {
      g_hATR_Filter = iATR(MySymbol, ST_Filter_TF, ST_Filter_Period);
      if(g_hATR_Filter == INVALID_HANDLE)
         Print(SrvTs(), "UWAGA: nie udało się utworzyć ATR SuperTrenda — błąd ", GetLastError());
   }

   if(HedgeLockLoad())
      Print(SrvTs(), "HEDGE: blokada ręczna odczytana z terminala (od ",
            TimeToString(g_hedgeManualAt, TIME_DATE | TIME_MINUTES), ").");

   // Zmiana inputów (REASON_PARAMETERS), symbolu albo TF nie przeładowuje EA —
   // zmienne globalne zostają z poprzedniego startu. Siatka (liczba poziomów,
   // krok, loty) musi być policzona od nowa z bieżących inputów.
   g_levelCount = 0;
   g_peakBar    = 0;
   g_regrid     = false;
   g_lastZone   = LT_NOZONE;
   g_mktOK      = true;
   g_wasBlocked = false;
   double peakBefore = g_peak;
   HistRiskUpdate(true);
   UpdatePeak(true);
   // Zlecenia od nowa tylko po zmianie inputów siatki (podpis w zmiennej
   // terminala LT<magic>_GSIG). Zmiana TF, symbolu wykresu ani restart
   // terminala ich nie ruszają — ScanLevels usuwa tylko zlecenia, które nie
   // stoją na cenie / TP bieżącej siatki.
   {
      double sig  = GridInputsSig();
      bool   had  = GlobalVariableCheck(GridSigGV());
      bool   same = had && GlobalVariableGet(GridSigGV()) == sig;
      bool peakMoved = (peakBefore > 0.0 && MathAbs(g_peak - peakBefore) > tickSize * 0.5);
      g_regrid = (!same && had) || peakMoved;
      if(!same && had)
         Print(SrvTs(), "SIATKA: zmienione inputy siatki — zlecenia oczekujące zostaną postawione od nowa.");
      GlobalVariableSet(GridSigGV(), sig);
   }
   UpdateTrendEMAFilter();
   UpdateSTFilter();
   HedgeRefreshState();
   g_hedgeExpected = g_hedgeLots;
   ScanLevels();

   Print(SrvTs(), StringFormat("Level Trader start: %s, szczyt %.*f, %d poziomów co %s, wejście %s, TP %d poz. wyżej.",
         MySymbol, digi, g_peak, g_levelCount, StepText(),
         (Entry_Mode == ENTRY_PENDING) ? "Buy Limit" : "rynkowe", TPUp()));

   if(g_ui)
   {
      PanelsInit();
      PanelsRefresh();
   }
   DrawLines(true);
   EventSetTimer(5);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();

   if(reason == REASON_REMOVE)
   {
      if(GlobalVariableCheck(HedgeLockGV()))
      {
         HedgeLockClear();
         Print(SrvTs(), "HEDGE: blokada ręczna usunięta razem z EA.");
      }
   }

   // EA zdjęty z wykresu: usunięcie z listy, zamknięcie wykresu, inny szablon.
   // Zmiana TF / inputów / restart terminala — zlecenia zostają.
   bool removed = (reason == REASON_REMOVE || reason == REASON_CHARTCLOSE || reason == REASON_TEMPLATE);
   if(removed)
   {
      if(GlobalVariableCheck(GridSigGV())) GlobalVariableDel(GridSigGV());
      if(DeleteOrdersOnRemove)
      {
         int left = CountEAPending();
         if(left > 0)
         {
            bool can = (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && MQLInfoInteger(MQL_TRADE_ALLOWED) != 0);
            int  n   = can ? DeleteAllPending("EA usunięty z wykresu") : 0;
            left = CountEAPending();
            if(n > 0) Print(SrvTs(), StringFormat("EA usunięty z wykresu: usunięto %d zleceń oczekujących.", n));
            if(left > 0)
            {
               string msg = StringFormat("Level Trader %s M%d: NIE usunięto %d zleceń oczekujących%s — usuń je ręcznie.",
                                         MySymbol, Magic, left, can ? "" : " (handel algorytmiczny wyłączony)");
               Print(SrvTs(), msg);
               Alert(msg);
            }
         }
      }
   }

   if(g_hEmaFilter  != INVALID_HANDLE) IndicatorRelease(g_hEmaFilter);
   if(g_hATR_Filter != INVALID_HANDLE) IndicatorRelease(g_hATR_Filter);
   if(g_eqCanvasOK) { g_eqCanvas.Destroy(); g_eqCanvasOK = false; }

   PanelsDeleteAll();
   ObjectsDeleteAll(0, LinePrefix());
   ChartRedraw();
}

void OnTick()
{
   GetData();
   if(bid <= 0.0 || ask <= 0.0) return;

   HistRiskUpdate(false);
   UpdatePeak(false);
   UpdateTrendEMAFilter();
   UpdateSTFilter();

   ManageHedge();
   ManageGrid();

   static datetime lastPanel = 0;
   if(TimeCurrent() - lastPanel >= PanelRefreshSec)
   {
      lastPanel = TimeCurrent();
      if(g_ui)
      {
         UpdateHistoryStats(false);
         PanelsRefresh();
      }
      DrawLines(false);
   }
}

// Panele i linie odświeżają się także bez ticków (weekend, przerwa w notowaniach).
void OnTimer()
{
   static datetime lastTick = 0;
   datetime t = TimeCurrent();
   if(t == lastTick && !g_statDirty) return;
   lastTick = t;
   GetData();
   if(!g_ui) return;
   UpdateHistoryStats(false);
   ScanLevels();
   PanelsRefresh();
   DrawLines(false);
}

void OnTrade()
{
   g_statDirty = true;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!g_ui) return;

   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      for(int i = 0; i < PNL_COUNT; i++)
      {
         bool isUp = (sparam == g_panel[i].prefix + "UP");
         bool isDn = (sparam == g_panel[i].prefix + "DN");
         if(!isUp && !isDn) continue;

         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         int step = PanelMaxRows(g_panel[i]) - 1;
         if(step < 1) step = 1;
         PanelScroll(g_panel[i], i, isUp ? -step : step);
         return;
      }

      if(sparam == g_panel[1].prefix + "RB_EQH")
      {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         g_eqHidden = !g_eqHidden;
         if(PanelRememberPos) GlobalVariableSet(PanelGVName(g_panel[1], "H"), g_eqHidden ? 1.0 : 0.0);
         PanelScroll(g_panel[1], 1, 0);
         return;
      }

      string eqPre = g_panel[1].prefix + "RB_EQ";
      if(StringFind(sparam, eqPre) == 0)
      {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         int k = (int)StringToInteger(StringSubstr(sparam, StringLen(eqPre)));
         if(k >= 0 && k < EQ_RANGES)
         {
            g_eqRange = k;
            if(PanelRememberPos) GlobalVariableSet(PanelGVName(g_panel[1], "R"), (double)k);
         }
         PanelScroll(g_panel[1], 1, 0);
         return;
      }

      for(int i = 0; i < PNL_COUNT; i++)
      {
         if(sparam != g_panel[i].prefix + "BTN") continue;

         g_panel[i].expanded = !g_panel[i].expanded;
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         PanelSaveState(g_panel[i]);
         if(g_panel[i].expanded) PanelBuild(i);
         else                    RowsClear();
         PanelRender(g_panel[i]);
         ChartRedraw();
         return;
      }
      return;
   }

   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int x     = (int)lparam;
      int y     = (int)dparam;
      int state = (int)StringToInteger(sparam);   // bit 0 = lewy przycisk myszy
      for(int i = 0; i < PNL_COUNT; i++)
         PanelHandleDrag(g_panel[i], i, x, y, state);
   }
}

//===========================================================================+
//| 5. DANE INSTRUMENTU I NARZĘDZIA                                          |
//===========================================================================+
void GetData()
{
   bid = SymbolInfoDouble(MySymbol, SYMBOL_BID);
   ask = SymbolInfoDouble(MySymbol, SYMBOL_ASK);

   minLot       = SymbolInfoDouble(MySymbol, SYMBOL_VOLUME_MIN);
   maxLot       = SymbolInfoDouble(MySymbol, SYMBOL_VOLUME_MAX);
   lotStep      = SymbolInfoDouble(MySymbol, SYMBOL_VOLUME_STEP);
   contractSize = SymbolInfoDouble(MySymbol, SYMBOL_TRADE_CONTRACT_SIZE);
   digi         = (int)SymbolInfoInteger(MySymbol, SYMBOL_DIGITS);
   pointSize    = SymbolInfoDouble(MySymbol, SYMBOL_POINT);
   tickValue    = SymbolInfoDouble(MySymbol, SYMBOL_TRADE_TICK_VALUE);
   tickSize     = SymbolInfoDouble(MySymbol, SYMBOL_TRADE_TICK_SIZE);

   if(pointSize <= 0.0) pointSize = MathPow(10.0, -digi);
   if(tickSize  <= 0.0) tickSize  = pointSize;
   if(tickValue <= 0.0 && ask > 0.0)
   {
      // Broker nie podał wartości ticka — liczymy ją z wyniku ruchu o jeden tick.
      double pr = 0.0;
      if(OrderCalcProfit(ORDER_TYPE_BUY, MySymbol, 1.0, ask, ask + tickSize, pr) && pr > 0.0)
         tickValue = pr;
   }
   if(lotStep <= 0.0) lotStep = 0.01;

   spreadPts = (pointSize > 0.0) ? (int)MathRound((ask - bid) / pointSize) : 0;
   stopsDist = (double)SymbolInfoInteger(MySymbol, SYMBOL_TRADE_STOPS_LEVEL) * pointSize;
}

// Znacznik daty i godziny SERWERA na początku każdego komunikatu dziennika.
string SrvTs()
{
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   return "[" + TimeToString(t, TIME_DATE | TIME_SECONDS) + "] ";
}

int LotDigits()
{
   int d = 3;
   if(lotStep > 0.0) d = (int)MathMax(d, (int)MathRound(-MathLog10(lotStep)));
   return (int)MathMin(d, 8);
}

string LotStr(double lots) { return DoubleToString(lots, LotDigits()); }

string PxStr(double p)     { return DoubleToString(p, digi); }

double NormPrice(double p)
{
   if(tickSize > 0.0) p = MathRound(p / tickSize) * tickSize;
   return NormalizeDouble(p, digi);
}

// Wolumen w dół do kroku brokera; 0 = poniżej minimum.
double NormLotDown(double v)
{
   double step = (lotStep > 0.0) ? lotStep : 0.01;
   int    d    = (int)MathMax(0, MathRound(-MathLog10(step)));
   double r    = NormalizeDouble(MathFloor(v / step + 1e-8) * step, d);
   if(maxLot > 0.0 && r > maxLot) r = maxLot;
   if(r < minLot - 1e-10) return 0.0;
   return r;
}

// Wynik w walucie konta na 1,0 zmiany ceny przy danym wolumenie.
double MoneyPerPrice(double lots)
{
   if(lots <= 0.0 || tickSize <= 0.0 || tickValue <= 0.0) return 0.0;
   return tickValue * lots / tickSize;
}

double MarginFor(ENUM_ORDER_TYPE type, double lots, double price, bool &approx)
{
   approx = false;
   if(lots <= 0.0 || price <= 0.0) return 0.0;
   double m = 0.0;
   if(OrderCalcMargin(type, MySymbol, lots, price, m) && m > 0.0) return m;

   approx = true;
   double rate = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(MySymbol, SYMBOL_MARGIN_LONG)
                                          : SymbolInfoDouble(MySymbol, SYMBOL_MARGIN_SHORT);
   if(rate <= 0.0) rate = 1.0;
   double initial = SymbolInfoDouble(MySymbol, SYMBOL_MARGIN_INITIAL);
   if(initial > 0.0) return lots * initial * rate;
   long lev = AccountInfoInteger(ACCOUNT_LEVERAGE);
   if(lev <= 0) lev = 1;
   return lots * contractSize * price / (double)lev * rate;
}

string StepText()
{
   if(Level_StepMode == STEP_PCT)
      return StringFormat("%.2f%% szczytu (%s)", Level_StepPct, PxStr(g_step));
   return StringFormat("%.0f pkt (%s)", Level_StepPoints, PxStr(g_step));
}

bool IsTime(int startHour, int endHour, int startMinute, int endMinute)
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   int now = t.hour * 60 + t.min;
   int s   = startHour * 60 + startMinute;
   int e   = endHour * 60 + endMinute;
   if(s == e) return true;
   if(s < e)  return (now >= s && now < e);
   return (now >= s || now < e);   // okno przez północ
}

//===========================================================================+
//| 6. HISTORIA CENY: SZCZYT I OBSUNIĘCIE                                    |
//|                                                                          |
//| Największe obsunięcie instrumentu od szczytu do dołka po nim (jak        |
//| HistRiskUpdate w Grid Trader / Wave Trader). Risk_HistDDBars = 0 — cała  |
//| historia, TF z najdłuższą historią spośród D1, W1, MN1. Ten sam przebieg |
//| daje szczyt całej historii (High_Mode = HIGH_ALLTIME). Raz na świecę D1. |
//===========================================================================+
ENUM_TIMEFRAMES LongestHistoryTF()
{
   ENUM_TIMEFRAMES cand[3] = {PERIOD_D1, PERIOD_W1, PERIOD_MN1};
   ENUM_TIMEFRAMES tf = PERIOD_D1;
   datetime first = 0;
   for(int c = 0; c < 3; c++)
   {
      int nb = iBars(MySymbol, cand[c]);
      if(nb < 2) continue;
      datetime f = iTime(MySymbol, cand[c], nb - 1);
      if(f <= 0) continue;
      if(first == 0 || f < first - PeriodSeconds(PERIOD_D1)) { first = f; tf = cand[c]; }
   }
   return tf;
}

void HistRiskUpdate(bool force)
{
   datetime day = iTime(MySymbol, PERIOD_D1, 0);
   if(!force && day != 0 && day == g_histRiskDay && g_histDDBars > 0) return;

   ENUM_TIMEFRAMES tf = LongestHistoryTF();
   int n = iBars(MySymbol, tf);
   double hi[], lo[];
   ArraySetAsSeries(hi, false);
   ArraySetAsSeries(lo, false);
   if(n >= 2 && CopyHigh(MySymbol, tf, 0, n, hi) == n && CopyLow(MySymbol, tf, 0, n, lo) == n)
   {
      double peak = hi[0], best = 0.0;
      for(int i = 0; i < n; i++)
      {
         if(hi[i] > peak) peak = hi[i];
         double dd = (peak > 0.0) ? (peak - lo[i]) / peak * 100.0 : 0.0;
         if(dd > best) best = dd;
      }
      g_histHigh   = peak;
      g_histHighTF = tf;
      g_histDDPct  = best;
      g_histDDTF   = tf;
      g_histDDBars = n;
   }

   if(Risk_HistDDBars > 0)
   {
      int m = (int)MathMin(Risk_HistDDBars, iBars(MySymbol, PERIOD_D1));
      double h2[], l2[];
      ArraySetAsSeries(h2, false);
      ArraySetAsSeries(l2, false);
      if(m >= 2 && CopyHigh(MySymbol, PERIOD_D1, 0, m, h2) == m && CopyLow(MySymbol, PERIOD_D1, 0, m, l2) == m)
      {
         double peak = h2[0], best = 0.0;
         for(int i = 0; i < m; i++)
         {
            if(h2[i] > peak) peak = h2[i];
            double dd = (peak > 0.0) ? (peak - l2[i]) / peak * 100.0 : 0.0;
            if(dd > best) best = dd;
         }
         g_histDDPct  = best;
         g_histDDTF   = PERIOD_D1;
         g_histDDBars = m;
      }
   }

   if(g_histDDBars > 0) g_histRiskDay = day;
}

// Obsunięcie (%) używane jako poziom ryzyka: hist. × 1,1 albo zadane; 0 = nieznane.
double RiskDropPct()
{
   if(Risk_DropMode == RDROP_SET) return MathMax(0.0, MathMin(99.0, Risk_DropPct));
   if(g_histDDPct <= 0.0 || g_histDDPct >= 100.0) return 0.0;
   return MathMin(99.0, g_histDDPct * 1.1);
}

// Szczyt, od którego liczymy obsunięcie: szczyt siatki, Ask i najwyższe wejście longa EA
// (to ostatnie zbiera ScanLevels w g_riskPeak — bez pętli po pozycjach przy każdym wywołaniu).
double RiskPeak()
{
   return MathMax(g_riskPeak, MathMax(g_peak, ask));
}

// Cena dna przy obsunięciu dd% od szczytu; gdy wejście leży już niżej — dd% od wejścia.
double DropLevelFor(double entry, double ddPct, double peak)
{
   if(ddPct <= 0.0 || ddPct >= 100.0 || entry <= 0.0) return 0.0;
   double lvl = peak * (1.0 - ddPct / 100.0);
   if(lvl >= entry) lvl = entry * (1.0 - ddPct / 100.0);
   return lvl;
}

double RiskDropLevel(double entry)
{
   return DropLevelFor(entry, RiskDropPct(), RiskPeak());
}

// kapitał EA = kapitał konta (Risk_Base) × Capital_Pct %
double CapPct() { return (double)MathMax(1, MathMin(100, Capital_Pct)); }

double RiskCapital()
{
   double acc = (Risk_Base == RISK_BASE_EQUITY) ? AccountInfoDouble(ACCOUNT_EQUITY)
                                                : AccountInfoDouble(ACCOUNT_BALANCE);
   return acc * CapPct() / 100.0;
}

double RiskLimitMoney() { return RiskCapital() * Risk_MaxTotalPct / 100.0; }

// Strata pozycji long od wejścia do poziomu obsunięcia (waluta konta, >= 0).
double LevelRiskMoney(double entry, double lots)
{
   double dd = RiskDropLevel(entry);
   if(dd <= 0.0) return 0.0;
   return MathMax(0.0, entry - dd) * MoneyPerPrice(lots);
}

//===========================================================================+
//| 7. SIATKA POZIOMÓW                                                       |
//===========================================================================+
void ParseMultipliers()
{
   string s = Lot_Multipliers;
   StringReplace(s, ";", ",");
   StringReplace(s, " ", "");
   string parts[];
   int n = StringSplit(s, ',', parts);
   ArrayResize(g_mult, 0);
   for(int i = 0; i < n; i++)
   {
      if(StringLen(parts[i]) == 0) continue;
      double v = StringToDouble(parts[i]);
      if(v < 0.0) v = 0.0;
      int k = ArraySize(g_mult);
      ArrayResize(g_mult, k + 1);
      g_mult[k] = v;
   }
   if(ArraySize(g_mult) == 0)
   {
      ArrayResize(g_mult, 1);
      g_mult[0] = 1.0;
   }
}

// Mnożnik lota poziomu i (1..N): z listy (ostatni powtarzany) × wzrost na poziom.
double LevelMult(int i)
{
   int n = ArraySize(g_mult);
   double m = (n > 0) ? g_mult[MathMin(i - 1, n - 1)] : 1.0;
   if(Lot_GrowthPct != 0.0) m *= MathPow(1.0 + Lot_GrowthPct / 100.0, i - 1);
   return m;
}

// Planowany lot poziomu i; 0 = poziom pomijany (lot poniżej minimum brokera).
double PlannedLots(int i)
{
   if(i < 1 || i > g_levelCount) return 0.0;
   double mult = LevelMult(i);
   if(mult <= 0.0) return 0.0;

   double raw = 0.0;
   if(Lot_Mode == LOT_FIXED)
   {
      raw = StartLots * mult;
      double l = NormLotDown(raw + lotStep * 0.5);   // stały lot: do najbliższego kroku
      if(l <= 0.0 && raw > 0.0) l = minLot;
      if(Risk_MaxLots > 0.0 && l > Risk_MaxLots) l = NormLotDown(Risk_MaxLots);
      return l;
   }

   double price = g_lvl[i];
   double dd    = RiskDropLevel(price);
   double per   = (dd > 0.0) ? (price - dd) * MoneyPerPrice(1.0) : 0.0;
   if(per <= 0.0) return 0.0;
   raw = RiskCapital() * Risk_PercentPerLevel / 100.0 * mult / per;
   if(Risk_MaxLots > 0.0) raw = MathMin(raw, Risk_MaxLots);
   double l = NormLotDown(raw);
   if(l <= 0.0 && Risk_AllowMinLot && raw > 0.0) l = minLot;
   return l;
}

int TPUp() { return (TP_LevelsUp < 1) ? 1 : TP_LevelsUp; }

double LevelTP(int i)
{
   int k = i - TPUp();
   if(k <= 0) return g_lvl[0];
   return g_lvl[k];
}

// Poziom, pod którym stoi cena p: p w (poziom idx+1, poziom idx]. 0 = nad poziomem 1.
int LevelOfPrice(double p)
{
   if(g_step <= 0.0) return -1;
   double x   = (g_peak - p) / g_step;
   double tol = ((tickSize > 0.0) ? tickSize / g_step : 0.0) + 1e-9;
   return (int)MathFloor(x + tol);
}

void ComputePlannedLots()
{
   ArrayResize(g_lvlLots, g_levelCount + 2);
   ArrayInitialize(g_lvlLots, 0.0);
   for(int i = 1; i <= g_levelCount; i++)
      g_lvlLots[i] = PlannedLots(i);
}

void BuildGrid()
{
   int want = (Level_Count < 1) ? 1 : ((Level_Count > LT_MAX_LEVELS) ? LT_MAX_LEVELS : Level_Count);
   g_step = (Level_StepMode == STEP_PCT) ? g_peak * Level_StepPct / 100.0
                                         : Level_StepPoints * pointSize;
   if(g_step <= 0.0 || g_peak <= 0.0) { g_levelCount = 0; return; }

   int n = want;
   while(n > 0 && g_peak - n * g_step <= 0.0) n--;   // tylko poziomy z ceną > 0
   g_levelCount = n;

   ArrayResize(g_lvl, n + 2);
   for(int i = 0; i <= n + 1; i++)
      g_lvl[i] = NormPrice(MathMax(0.0, g_peak - i * g_step));
   g_lvl[0] = NormPrice(g_peak);

   ArrayResize(g_lvlRetryAt, n + 2);
   ArrayInitialize(g_lvlRetryAt, 0);
   ComputePlannedLots();
}

// Czy wybrana pozycja to long siatki tego EA (wołać po PositionGetTicket / SelectByTicket).
bool IsGridLong()
{
   return (PositionGetString(POSITION_SYMBOL) == MySymbol &&
           PositionGetInteger(POSITION_MAGIC) == Magic &&
           PositionGetInteger(POSITION_TYPE)  == POSITION_TYPE_BUY);
}

int CountGridLongs()
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(IsGridLong()) n++;
   }
   return n;
}

double CalcPeakSource()
{
   double p = 0.0;
   if(High_Mode == HIGH_MANUAL)
      p = High_Manual;
   else if(High_Mode == HIGH_BARS)
   {
      double h[];
      ArraySetAsSeries(h, true);
      int got = CopyHigh(MySymbol, High_TF, 0, (High_Bars < 1) ? 1 : High_Bars, h);
      if(got > 0) p = h[ArrayMaximum(h, 0, got)];
   }
   else
      p = g_histHigh;

   if(High_FollowNewHigh && High_Mode != HIGH_BARS)
   {
      double d0 = iHigh(MySymbol, PERIOD_D1, 0);
      if(d0 > p) p = d0;
   }
   return p;
}

//--------------------------------------------------------------------
// UpdatePeak
// Cel: szczyt siatki — raz na świecę H1 (i przy starcie).
// Uwagi: wyższy szczyt przesuwa siatkę w górę (High_FollowNewHigh); przy
//        nowym szczycie wszystkie TP (≤ stary szczyt) są już zrealizowane.
//        Niższy szczyt (HIGH_BARS: stary szczyt wypadł z okna, zmiana
//        High_Manual) — tylko gdy EA nie ma otwartych longów, bo poziomy
//        pozycji (komentarz L<n>) muszą zgadzać się z siatką.
//--------------------------------------------------------------------
void UpdatePeak(bool force)
{
   datetime bar = iTime(MySymbol, PERIOD_H1, 0);
   if(!force && bar == g_peakBar && g_levelCount > 0) return;

   double p = CalcPeakSource();
   if(p <= 0.0)
   {
      if(g_peak <= 0.0 && ask > 0.0 && force)
         Print(SrvTs(), "SIATKA: brak historii do wyznaczenia szczytu — czekam na dane.");
      return;
   }
   g_peakBar = bar;

   // Automatyczna zmiana szczytu dopiero o High_RegridPct % (mniej — siatka bez zmian,
   // żeby zleceń nie przestawiać przy każdym nowym maksimum).
   double thr = (g_peak > 0.0) ? MathMax(tickSize * 0.5, g_peak * MathMax(0.0, High_RegridPct) / 100.0)
                               : tickSize * 0.5;
   double np = g_peak;
   if(g_peak <= 0.0)
      np = p;
   else if(p >= g_peak + thr)
      np = (High_FollowNewHigh || High_Mode == HIGH_MANUAL) ? p : g_peak;
   else if(p <= g_peak - thr)
   {
      if(CountGridLongs() == 0) np = p;
   }

   if(force && High_Mode == HIGH_MANUAL) np = p;

   if(MathAbs(np - g_peak) > tickSize * 0.5 || g_levelCount == 0)
   {
      double old = g_peak;
      g_peak = np;
      BuildGrid();
      g_regrid = true;
      if(old > 0.0 && g_levelCount > 0)
         Print(SrvTs(), StringFormat("SIATKA: szczyt %s -> %s, poziomy przeliczone (%d x %s, dno %s).",
               PxStr(old), PxStr(g_peak), g_levelCount, PxStr(g_step), PxStr(g_lvl[g_levelCount])));
   }
   else
      ComputePlannedLots();   // co godzinę: lot z ryzyka zależy od kapitału
}

//--------------------------------------------------------------------
// Komentarz pozycji / zlecenia: "LT L<n> M<magic>". Zwraca n albo -1.
//--------------------------------------------------------------------
string LevelComment(int i) { return StringFormat("LT L%d M%d", i, Magic); }

int CommentLevel(string c)
{
   if(StringFind(c, "LT ") != 0) return -1;
   int p = StringFind(c, " L");
   if(p < 0) return -1;
   int n = 0, k = p + 2, digits = 0;
   while(k < StringLen(c))
   {
      ushort ch = StringGetCharacter(c, k);
      if(ch < '0' || ch > '9') break;
      n = n * 10 + (int)(ch - '0');
      digits++;
      k++;
   }
   return (digits > 0) ? n : -1;
}

void LevelArraysReset()
{
   int n = g_levelCount + 2;
   ArrayResize(g_posTk, n);    ArrayInitialize(g_posTk, 0);
   ArrayResize(g_posCnt, n);   ArrayInitialize(g_posCnt, 0);
   ArrayResize(g_posLots, n);  ArrayInitialize(g_posLots, 0.0);
   ArrayResize(g_posEntry, n); ArrayInitialize(g_posEntry, 0.0);
   ArrayResize(g_posPnl, n);   ArrayInitialize(g_posPnl, 0.0);
   ArrayResize(g_ordTk, n);    ArrayInitialize(g_ordTk, 0);
   ArrayResize(g_ordLots, n);  ArrayInitialize(g_ordLots, 0.0);
   ArrayResize(g_ordDel, 0);
   g_ordDelCnt = 0;
   g_offCnt = 0;  g_offLots = 0.0;  g_offPnl = 0.0;
}

void MarkOrderDelete(ulong tk)
{
   ArrayResize(g_ordDel, g_ordDelCnt + 1);
   g_ordDel[g_ordDelCnt++] = tk;
}

//--------------------------------------------------------------------
// ScanLevels
// Cel: obsadzenie poziomów — pozycje i zlecenia EA przypisane do poziomów.
// Uwagi: poziom pozycji z komentarza (L<n>); bez komentarza — z ceny wejścia
//        (poziom, pod którym weszła). Zlecenie musi stać DOKŁADNIE na cenie
//        poziomu i z właściwym TP — inaczej (siatka przesunięta, duplikat)
//        trafia na listę do usunięcia i zostanie postawione od nowa.
//--------------------------------------------------------------------
void ScanLevels()
{
   LevelArraysReset();
   g_zone = (g_levelCount > 0) ? LevelOfPrice(ask) : -1;
   g_riskPeak = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(IsGridLong()) g_riskPeak = MathMax(g_riskPeak, PositionGetDouble(POSITION_PRICE_OPEN));
   }
   if(g_levelCount <= 0) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(!IsGridLong()) continue;

      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double lots  = PositionGetDouble(POSITION_VOLUME);
      double pnl   = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      int    lv    = CommentLevel(PositionGetString(POSITION_COMMENT));
      if(lv < 1 || lv > g_levelCount) lv = LevelOfPrice(entry);

      if(lv < 1 || lv > g_levelCount)
      {
         g_offCnt++;
         g_offLots += lots;
         g_offPnl  += pnl;
         continue;
      }
      if(g_posCnt[lv] == 0) { g_posTk[lv] = tk; g_posEntry[lv] = entry; }
      else g_posEntry[lv] = (g_posEntry[lv] * g_posLots[lv] + entry * lots) / (g_posLots[lv] + lots);
      g_posCnt[lv]++;
      g_posLots[lv] += lots;
      g_posPnl[lv]  += pnl;
   }

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != MySymbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != Magic)    continue;
      if(OrderGetInteger(ORDER_TYPE)  != ORDER_TYPE_BUY_LIMIT) continue;

      double price = OrderGetDouble(ORDER_PRICE_OPEN);
      double tp    = OrderGetDouble(ORDER_TP);
      int    lv    = CommentLevel(OrderGetString(ORDER_COMMENT));
      if(lv < 1 || lv > g_levelCount) lv = LevelOfPrice(price);

      bool ok = (lv >= 1 && lv <= g_levelCount);
      if(ok) ok = (MathAbs(price - g_lvl[lv]) < tickSize * 0.5);
      if(ok) ok = (MathAbs(tp - LevelTP(lv)) < tickSize * 0.5);
      if(ok) ok = (g_ordTk[lv] == 0);
      if(!ok) { MarkOrderDelete(tk); continue; }

      g_ordTk[lv]   = tk;
      g_ordLots[lv] = OrderGetDouble(ORDER_VOLUME_CURRENT);
   }
}

// Łączne ryzyko otwartych longów EA do poziomu obsunięcia (od cen wejścia).
double TotalOpenRiskMoney()
{
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(!IsGridLong()) continue;
      total += LevelRiskMoney(PositionGetDouble(POSITION_PRICE_OPEN), PositionGetDouble(POSITION_VOLUME));
   }
   return total;
}

double GridLongLots()
{
   double lots = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(IsGridLong()) lots += PositionGetDouble(POSITION_VOLUME);
   }
   return lots;
}

double GridLongFloating()
{
   double pl = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(IsGridLong()) pl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return pl;
}

//===========================================================================+
//| 8. ZARZĄDZANIE SIATKĄ: ZLECENIA I WEJŚCIA                                |
//===========================================================================+

// Blokady z filtrów trendu i hedga — usuwają zlecenia (Blocked_Orders).
bool EntryBlocked(string &why)
{
   why = "";
   if(g_levelCount <= 0) { why = "brak siatki (szczyt nieznany)"; return true; }
   if(EmaFilter_Use && TrendIsDownNow())
   {
      why = "filtr EMA: reżim spadkowy";
      return true;
   }
   if(ST_Filter_Use && stFilter_Dir == -1)
   {
      why = StringFormat("filtr SuperTrend %s: trend spadkowy (linia %s)",
                         EnumToString(ST_Filter_TF), PxStr(stFilter_Level));
      return true;
   }
   if(HedgeBlocksLongs())
   {
      why = (g_hedgeLots > 0.0) ? "hedge otwarty" : "hedge: reżim spadkowy";
      return true;
   }
   return false;
}

// Blokady chwilowe — wstrzymują nowe wejścia, ale nie ruszają postawionych zleceń.
bool EntrySoftBlocked(string &why)
{
   why = "";
   if(UseTimeLimit && !IsTime(StartTradingHour, EndTradingHour, StartTradingMinute, EndTradingMinute))
   {
      why = "poza oknem czasu";
      return true;
   }
   if(UseSpreadFilter && spreadPts > MaxSpread)
   {
      why = StringFormat("spread %d > %d pkt", spreadPts, MaxSpread);
      return true;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      why = "handel algorytmiczny wyłączony";
      return true;
   }
   return false;
}

int CountEAPending()
{
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != MySymbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != Magic)    continue;
      if(OrderGetInteger(ORDER_TYPE)  != ORDER_TYPE_BUY_LIMIT) continue;
      n++;
   }
   return n;
}

int DeleteAllPending(string reason)
{
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != MySymbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != Magic)    continue;
      if(OrderGetInteger(ORDER_TYPE)  != ORDER_TYPE_BUY_LIMIT) continue;
      if(trade.OrderDelete(tk)) n++;
      else Print(SrvTs(), StringFormat("Nie udało się usunąć zlecenia #%I64u (%s) — retcode %u.",
                 tk, reason, trade.ResultRetcode()));
   }
   return n;
}

bool DeleteLevelOrder(int i, string reason)
{
   if(i < 1 || i > g_levelCount || g_ordTk[i] == 0) return false;
   if(trade.OrderDelete(g_ordTk[i]))
   {
      Print(SrvTs(), StringFormat("POZIOM %d: zlecenie #%I64u @ %s usunięte — %s.",
            i, g_ordTk[i], PxStr(g_lvl[i]), reason));
      g_ordTk[i] = 0;
      g_ordLots[i] = 0.0;
      return true;
   }
   Print(SrvTs(), StringFormat("POZIOM %d: nie udało się usunąć zlecenia #%I64u — retcode %u.",
         i, g_ordTk[i], trade.ResultRetcode()));
   g_lvlRetryAt[i] = TimeCurrent() + LEVEL_RETRY_SEC;
   return false;
}

bool PlaceLevelOrder(int i, double lots)
{
   double price = g_lvl[i];
   double tp    = LevelTP(i);
   if(tp - price < stopsDist) return false;
   if(trade.BuyLimit(lots, price, MySymbol, 0.0, tp, g_ordTimeType, 0, LevelComment(i)))
   {
      g_ordTk[i]   = trade.ResultOrder();
      g_ordLots[i] = lots;
      Print(SrvTs(), StringFormat("POZIOM %d: Buy Limit %s lota @ %s, TP %s (ryzyko do dna %.2f %s).",
            i, LotStr(lots), PxStr(price), PxStr(tp), LevelRiskMoney(price, lots),
            AccountInfoString(ACCOUNT_CURRENCY)));
      return true;
   }
   Print(SrvTs(), StringFormat("POZIOM %d: Buy Limit %s @ %s odrzucony — retcode %u (%s).",
         i, LotStr(lots), PxStr(price), trade.ResultRetcode(), trade.ResultRetcodeDescription()));
   g_lvlRetryAt[i] = TimeCurrent() + LEVEL_RETRY_SEC;
   return false;
}

bool BuyLevelMarket(int i, double lots)
{
   if(g_lastBuyLevel == i && TimeCurrent() - g_lastBuyAt < ENTRY_GUARD_SEC) return false;
   if(TimeCurrent() < g_lvlRetryAt[i]) return false;

   double tp = LevelTP(i);
   if(tp - ask < stopsDist) return false;

   bool   approx = false;
   double m = MarginFor(ORDER_TYPE_BUY, lots, ask, approx);
   if(m > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      Print(SrvTs(), StringFormat("POZIOM %d: brak wolnego depozytu na %s lota (wymagane %.2f, wolne %.2f).",
            i, LotStr(lots), m, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      g_lvlRetryAt[i] = TimeCurrent() + LEVEL_RETRY_SEC;
      return false;
   }

   g_lastBuyLevel = i;
   g_lastBuyAt    = TimeCurrent();
   if(trade.Buy(lots, MySymbol, 0.0, 0.0, tp, LevelComment(i)))
   {
      Print(SrvTs(), StringFormat("POZIOM %d (%s): KUPNO rynkowe %s lota @ %s, TP %s (ryzyko do dna %.2f %s).",
            i, PxStr(g_lvl[i]), LotStr(lots), PxStr(trade.ResultPrice()), PxStr(tp),
            LevelRiskMoney(ask, lots), AccountInfoString(ACCOUNT_CURRENCY)));
      g_statDirty = true;
      return true;
   }
   Print(SrvTs(), StringFormat("POZIOM %d: kupno %s lota odrzucone — retcode %u (%s).",
         i, LotStr(lots), trade.ResultRetcode(), trade.ResultRetcodeDescription()));
   g_lvlRetryAt[i] = TimeCurrent() + LEVEL_RETRY_SEC;
   return false;
}

//--------------------------------------------------------------------
// ManageGrid
// Cel: jedyne miejsce, w którym EA otwiera longi i stawia / zdejmuje zlecenia.
// Reguły:
//   - wyzwalacz to wyłącznie spadek ceny do poziomu: Buy Limit na wolnych
//     poziomach pod Ask albo (bez zleceń) kupno, gdy Ask stoi w przedziale
//     (poziom i+1, poziom i] przy wolnym poziomie i,
//   - poziom z pozycją nie dostaje drugiej — wraca do gry po TP,
//   - budżet ryzyka (Risk_UseTotalLimit): otwarte ryzyko + ryzyko kolejnych
//     poziomów od najbliższego w dół; poziom, który się nie mieści, i
//     wszystkie niżej czekają,
//   - filtry trendu i hedge blokują nowe wejścia (zlecenia wg Blocked_Orders),
//     czas i spread tylko wstrzymują nowe.
//--------------------------------------------------------------------
void ManageGrid()
{
   if(g_regrid && g_levelCount > 0)
   {
      g_regrid = false;
      g_lastZone = LT_NOZONE;
      g_mktOK    = true;
      int nDel = DeleteAllPending("przeliczenie siatki");
      Print(SrvTs(), StringFormat("SIATKA przeliczona (szczyt %s, %d x %s): usunięto %d starych zleceń, "
            "nowe zlecenia stawiane od razu.", PxStr(g_peak), g_levelCount, PxStr(g_step), nDel));
   }
   ScanLevels();
   if(g_levelCount <= 0) return;

   for(int k = 0; k < g_ordDelCnt; k++)
      if(!trade.OrderDelete(g_ordDel[k]))
         Print(SrvTs(), StringFormat("Nie udało się usunąć nieaktualnego zlecenia #%I64u — retcode %u.",
               g_ordDel[k], trade.ResultRetcode()));

   string why = "", soft = "";
   bool blocked = EntryBlocked(why);
   bool paused  = EntrySoftBlocked(soft);
   if(why != g_blockWhy)
   {
      if(why != "")           Print(SrvTs(), "WEJŚCIA ZABLOKOWANE: ", why, ".");
      else if(g_blockWhy != "") Print(SrvTs(), "WEJŚCIA ODBLOKOWANE (było: ", g_blockWhy, ").");
      g_blockWhy = why;
   }
   g_softWhy = soft;

   bool delOnBlock = (blocked && Blocked_Orders == BLOCKED_DELETE);
   double budget   = Risk_UseTotalLimit ? RiskLimitMoney() - TotalOpenRiskMoney() : DBL_MAX;
   g_riskWhy = "";

   // --- kupno rynkowe poziomu, pod którym stoi cena ---
   // Market_OnDropOnly: tylko gdy cena zeszła do strefy z góry (strefa głębsza niż
   // przy poprzednim sprawdzeniu), raz po starcie / przeliczeniu siatki i raz po
   // zdjęciu blokady; wzrost do wyższej strefy zamyka okno — przy wzroście przez
   // puste poziomy EA ich nie dokupuje (dostaną Buy Limit, gdy cena będzie nad nimi).
   bool marketWanted = (Entry_Mode == ENTRY_MARKET || Pending_FillCurrent);
   int  z = g_zone;
   bool stopNow = (blocked || paused);
   if(g_lastZone != LT_NOZONE)
   {
      if(z > g_lastZone)      g_mktOK = true;    // spadek do głębszej strefy
      else if(z < g_lastZone) g_mktOK = false;   // wzrost do wyższej strefy
   }
   if(g_wasBlocked && !stopNow) g_mktOK = true;  // zdjęta blokada — jedno wejście
   g_lastZone   = z;
   g_wasBlocked = stopNow;
   bool mktAllowed = (!Market_OnDropOnly || g_mktOK);
   if(marketWanted && mktAllowed && !blocked && !paused && z >= 1 && z <= g_levelCount &&
      g_posCnt[z] == 0 && g_ordTk[z] == 0)
   {
      double lots = g_lvlLots[z];
      double risk = LevelRiskMoney(ask, lots);
      if(lots <= 0.0)
         g_riskWhy = StringFormat("poziom %d: lot 0 (poniżej minimum lub brak poziomu ryzyka)", z);
      else if(risk > budget)
         g_riskWhy = StringFormat("poziom %d: ryzyko %.2f ponad limit (zostało %.2f)", z, risk, MathMax(0.0, budget));
      else if(BuyLevelMarket(z, lots))
      {
         budget -= risk;
         g_mktOK = false;
      }
   }

   // --- tryb rynkowy: zleceń nie trzymamy ---
   if(Entry_Mode == ENTRY_MARKET)
   {
      for(int i = 1; i <= g_levelCount; i++)
         if(g_ordTk[i] != 0) DeleteLevelOrder(i, "tryb kupna rynkowego");
      return;
   }

   // --- zlecenia Buy Limit od najbliższego poziomu pod ceną w dół ---
   int first = (z + 1 < 1) ? 1 : z + 1;
   int ahead = 0;
   bool budgetOut = false;
   for(int i = first; i <= g_levelCount; i++)
   {
      if(g_posCnt[i] > 0)
      {
         if(g_ordTk[i] != 0) DeleteLevelOrder(i, "poziom zajęty przez pozycję");
         continue;
      }

      double lots  = g_lvlLots[i];
      bool   inWin = (Pending_Ahead <= 0 || ahead < Pending_Ahead);
      double risk  = LevelRiskMoney(g_lvl[i], lots);
      if(lots > 0.0) ahead++;
      if(!budgetOut && lots > 0.0 && risk > budget)
      {
         budgetOut = true;
         if(g_riskWhy == "")
            g_riskWhy = StringFormat("limit ryzyka: poziomy od %d w dół czekają", i);
      }

      bool want = (lots > 0.0 && inWin && !budgetOut && !blocked);
      if(want) budget -= risk;

      if(g_ordTk[i] != 0)
      {
         bool drop = (delOnBlock || !inWin || budgetOut || lots <= 0.0);
         if(!drop && !blocked && MathAbs(g_ordLots[i] - lots) > lotStep * 0.5)
         {
            if(TimeCurrent() >= g_lvlRetryAt[i] && !paused)
               if(DeleteLevelOrder(i, StringFormat("nowy lot %s zamiast %s", LotStr(lots), LotStr(g_ordLots[i]))))
                  PlaceLevelOrder(i, lots);
            continue;
         }
         if(drop)
            DeleteLevelOrder(i, delOnBlock ? "blokada: " + why
                              : budgetOut ? "limit łącznego ryzyka"
                              : !inWin    ? "poza oknem Pending_Ahead" : "lot 0");
         continue;
      }

      if(!want || paused) continue;
      if(TimeCurrent() < g_lvlRetryAt[i]) continue;
      if(g_lvl[i] > ask - stopsDist) continue;   // za blisko ceny — przy kolejnym ticku
      PlaceLevelOrder(i, lots);
   }
}

//===========================================================================+
//| 9. FILTR TRENDU EMA — JEDEN REŻIM DLA WEJŚĆ I HEDGA (jak Grid Trader)    |
//|                                                                          |
//| Stan zmienia się na zamknięciu świecy EmaFilter_TF (indeks 1): spadkowy  |
//| po EmaFilter_EntryBars zamknięciach POD średnią, wzrostowy po            |
//| EmaFilter_ExitBars zamknięciach NAD progiem górnym (średnia + bufor).    |
//| Intrabar: Bid pod progiem awaryjnym przełącza na spadkowy od razu.       |
//===========================================================================+
string MAMethodName()
{
   return (EmaFilter_Method == MODE_EMA)  ? "EMA"
        : (EmaFilter_Method == MODE_SMA)  ? "SMA"
        : (EmaFilter_Method == MODE_SMMA) ? "SMMA" : "LWMA";
}

string PriceName(ENUM_APPLIED_PRICE p)
{
   switch(p)
   {
      case PRICE_CLOSE:    return "(CLOSE)";
      case PRICE_OPEN:     return "(OPEN)";
      case PRICE_HIGH:     return "(HIGH)";
      case PRICE_LOW:      return "(LOW)";
      case PRICE_MEDIAN:   return "(HL/2)";
      case PRICE_TYPICAL:  return "(HLC/3)";
      case PRICE_WEIGHTED: return "(HLCC/4)";
   }
   return "";
}

string EmaFilterName()
{
   return StringFormat("%s%d %s %s", MAMethodName(), EmaFilter_Period,
                       EnumToString(EmaFilter_TF), PriceName(EmaFilter_Price));
}

double TrendUpperLevel()
{
   if(g_trendMA <= 0.0) return 0.0;
   return g_trendMA * (1.0 + EmaFilter_BufferPct / 100.0);
}

double TrendLowerLevel() { return g_trendMA; }

double TrendEmergencyLevel()
{
   if(EmaFilter_EmergencyPct <= 0.0 || g_trendMA <= 0.0) return 0.0;
   return g_trendMA * (1.0 - EmaFilter_EmergencyPct / 100.0);
}

int TrendNeedUp()   { return (int)MathMax(1, EmaFilter_ExitBars);  }
int TrendNeedDown() { return (int)MathMax(1, EmaFilter_EntryBars); }

void TrendStepClose(double ma, double cl)
{
   double up = ma * (1.0 + EmaFilter_BufferPct / 100.0);
   if(cl > up) g_trendCntUp++;   else g_trendCntUp   = 0;
   if(cl < ma) g_trendCntDown++; else g_trendCntDown = 0;

   if(g_trendCntUp >= TrendNeedUp())          g_trendUp = true;
   else if(g_trendCntDown >= TrendNeedDown()) g_trendUp = false;
}

// Odtworzenie stanu reżimu z historii po starcie (liczniki potwierdzeń).
bool TrendWarmUp()
{
   int need = (int)MathMax(TrendNeedUp(), TrendNeedDown());
   int want = need + 120;

   double ma[], cl[];
   ArraySetAsSeries(ma, false);
   ArraySetAsSeries(cl, false);
   int got = CopyBuffer(g_hEmaFilter, 0, 1, want, ma);
   if(got <= 0) return false;
   if(CopyClose(MySymbol, EmaFilter_TF, 1, got, cl) != got) return false;

   int first = -1;
   for(int i = 0; i < got; i++)
      if(ma[i] > 0.0) { first = i; break; }
   if(first < 0) return false;

   g_trendCntUp   = 0;
   g_trendCntDown = 0;
   g_trendUp = (cl[first] > ma[first] * (1.0 + EmaFilter_BufferPct / 100.0));
   for(int i = first; i < got; i++)
   {
      if(ma[i] <= 0.0) continue;
      TrendStepClose(ma[i], cl[i]);
   }

   g_trendMA    = ma[got - 1];
   g_trendClose = cl[got - 1];
   g_trendReady = (g_trendMA > 0.0);
   if(g_trendReady)
      Print(SrvTs(), StringFormat("FILTR EMA: stan reżimu odtworzony z %d świec %s — %s "
            "(%d/%d nad progiem, %d/%d pod średnią).", got - first, EnumToString(EmaFilter_TF),
            g_trendUp ? "WZROSTOWY" : "SPADKOWY", g_trendCntUp, TrendNeedUp(),
            g_trendCntDown, TrendNeedDown()));
   return g_trendReady;
}

void UpdateTrendRegime()
{
   if(g_hEmaFilter == INVALID_HANDLE) return;

   datetime barTime = iTime(MySymbol, EmaFilter_TF, 0);
   if(barTime == 0)              return;
   if(barTime == g_trendBarTime) return;

   if(!g_trendReady)
   {
      if(TrendWarmUp()) g_trendBarTime = barTime;
      return;
   }

   double ma[1], cl[1];
   if(CopyBuffer(g_hEmaFilter, 0, 1, 1, ma) != 1)        return;
   if(CopyClose(MySymbol, EmaFilter_TF, 1, 1, cl) != 1)  return;
   if(ma[0] <= 0.0)                                      return;

   bool was = g_trendUp;
   g_trendBarTime = barTime;
   g_trendMA      = ma[0];
   g_trendClose   = cl[0];
   TrendStepClose(ma[0], cl[0]);
   if(was != g_trendUp)
      Print(SrvTs(), StringFormat("FILTR EMA: reżim %s (zamknięcie %s, średnia %s, próg górny %s).",
            g_trendUp ? "WZROSTOWY" : "SPADKOWY", PxStr(g_trendClose), PxStr(g_trendMA),
            PxStr(TrendUpperLevel())));
}

// Luka intrabar pod progiem awaryjnym = przejście na spadkowy od razu.
void TrendCheckEmergency()
{
   if(!g_trendReady || !g_trendUp) return;
   double em = TrendEmergencyLevel();
   if(em <= 0.0 || bid <= 0.0 || bid >= em) return;

   g_trendUp    = false;
   g_trendCntUp = 0;
   Print(SrvTs(), StringFormat("FILTR EMA: luka intrabar — Bid %s poniżej progu awaryjnego %s "
         "(%s -%.2f%%). Reżim SPADKOWY bez czekania na zamknięcie świecy.",
         PxStr(bid), PxStr(em), EmaFilterName(), EmaFilter_EmergencyPct));
}

void UpdateTrendEMAFilter()
{
   UpdateTrendRegime();
   TrendCheckEmergency();
}

bool TrendIsDownNow()
{
   if(!g_trendReady) return false;   // brak danych nie blokuje handlu
   return !g_trendUp;
}

string TrendEMAPanelText()
{
   if(!g_trendReady) return "czekam na dane";
   if(g_trendUp) return StringFormat("WZROSTOWY, zmiana pod %s", PxStr(TrendLowerLevel()));
   return StringFormat("SPADKOWY, zmiana nad %s", PxStr(TrendUpperLevel()));
}

//===========================================================================+
//| 10. SUPERTREND FILTRA (port z Grid Trader)                               |
//===========================================================================+
void CalcSuperTrend(string symbol, ENUM_TIMEFRAMES tf, int period, double multiplier,
                    int lookback, int shift, double &outLevel, int &outDir, int hATR)
{
   outLevel = 0.0;
   outDir   = 0;

   int totalBars = iBars(symbol, tf);
   if(totalBars < period + 20) return;
   if(shift + lookback >= totalBars) lookback = totalBars - shift - 2;
   if(lookback < 10) return;

   int needed = shift + lookback + 2;
   double highArr[], lowArr[], closeArr[], atrArr[];
   ArraySetAsSeries(highArr,  true);
   ArraySetAsSeries(lowArr,   true);
   ArraySetAsSeries(closeArr, true);
   ArraySetAsSeries(atrArr,   true);
   if(CopyHigh (symbol, tf, 0, needed, highArr)  < needed) return;
   if(CopyLow  (symbol, tf, 0, needed, lowArr)   < needed) return;
   if(CopyClose(symbol, tf, 0, needed, closeArr) < needed) return;
   if(hATR == INVALID_HANDLE) return;
   if(CopyBuffer(hATR, 0, 0, needed, atrArr) < needed) return;

   double prevFinalUpper = 0.0, prevFinalLower = 0.0, prevClose1 = 0.0;
   int    currentDir  = 1;
   bool   initialized = false;

   for(int i = shift + lookback; i >= shift; i--)
   {
      double high = highArr[i], low = lowArr[i], close = closeArr[i], atr = atrArr[i];
      if(atr <= 0.0) atr = high - low;
      if(atr <= 0.0) atr = pointSize;

      double median     = (high + low) / 2.0;
      double basicUpper = median + multiplier * atr;
      double basicLower = median - multiplier * atr;

      if(!initialized)
      {
         prevFinalUpper = basicUpper;
         prevFinalLower = basicLower;
         prevClose1     = close;
         initialized    = true;
         continue;
      }

      double finalUpper = (basicUpper < prevFinalUpper || prevClose1 > prevFinalUpper) ? basicUpper : prevFinalUpper;
      double finalLower = (basicLower > prevFinalLower || prevClose1 < prevFinalLower) ? basicLower : prevFinalLower;

      if(currentDir == 1) { if(close < finalLower) currentDir = -1; }
      else                { if(close > finalUpper) currentDir =  1; }

      prevFinalUpper = finalUpper;
      prevFinalLower = finalLower;
      prevClose1     = close;

      if(i == shift)
      {
         outDir   = currentDir;
         outLevel = (currentDir == 1) ? finalLower : finalUpper;
      }
   }
}

// Raz na świecę ST_Filter_TF, odczyt ze świecy zamkniętej (shift 1).
void UpdateSTFilter()
{
   if(!ST_Filter_Use) return;
   datetime barTime = iTime(MySymbol, ST_Filter_TF, 0);
   if(barTime == 0 || barTime == g_stFilterBarTime) return;
   if(g_stFilterRetryAt > 0 && TimeCurrent() < g_stFilterRetryAt) return;

   double lvl = 0.0;
   int    d   = 0;
   CalcSuperTrend(MySymbol, ST_Filter_TF, ST_Filter_Period, ST_Filter_Multiplier,
                  ST_Filter_Lookback, 1, lvl, d, g_hATR_Filter);
   if(d == 0)
   {
      g_stFilterRetryAt = TimeCurrent() + 60;
      return;
   }
   if(stFilter_Dir != 0 && d != stFilter_Dir)
      Print(SrvTs(), StringFormat("FILTR ST %s: zwrot linii %s (%s).", EnumToString(ST_Filter_TF),
            (d == 1) ? "W GÓRĘ" : "W DÓŁ", PxStr(lvl)));
   g_stFilterBarTime = barTime;
   g_stFilterRetryAt = 0;
   stFilter_Level    = lvl;
   stFilter_Dir      = d;
}

//===========================================================================+
//| 11. HEDGE NA REŻIMIE EMA (jak Grid Trader, tryb „tylko EMA”)             |
//|                                                                          |
//| Reżim spadkowy (albo luka pod progiem awaryjnym) zakłada SELL o wolumenie|
//| Hedge_Ratio × longi siatki; wolumen podąża za longami (rebalans). Hedge  |
//| schodzi po potwierdzonym powrocie nad próg górny albo intrabar po jego   |
//| przebiciu (Hedge_ExitIntrabar) — wtedy wraca po kolejnym zamknięciu pod  |
//| średnią albo na luce. Ręczne zamknięcie = blokada (LT<magic>_HLOCK).     |
//===========================================================================+
void HedgeRefreshState()
{
   double lots = 0.0, notional = 0.0, pl = 0.0;
   datetime oldest = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != MySymbol)           continue;
      if(PositionGetInteger(POSITION_MAGIC) != Hedge_Magic)        continue;
      if(PositionGetInteger(POSITION_TYPE)  != POSITION_TYPE_SELL) continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      lots     += v;
      notional += v * PositionGetDouble(POSITION_PRICE_OPEN);
      pl       += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      datetime ot = (datetime)PositionGetInteger(POSITION_TIME);
      if(oldest == 0 || ot < oldest) oldest = ot;
   }
   g_hedgeLots   = lots;
   g_hedgeAvg    = (lots > 0.0) ? notional / lots : 0.0;
   g_hedgeFloat  = pl;
   g_hedgeOpened = oldest;
}

string HedgeMAName() { return EmaFilterName(); }

bool HedgeBlocksLongs()
{
   if(Hedge_Mode == HEDGE_OFF)             return false;
   if(Hedge_BlockLongs == HEDGE_BLOCK_OFF) return false;
   if(Hedge_BlockLongs == HEDGE_BLOCK_OPEN) return (g_hedgeLots > 0.0);
   if(!g_trendReady)                       return (g_hedgeLots > 0.0);
   return (TrendIsDownNow() || g_hedgeLots > 0.0);
}

double NormalizeHedgeVolume(double vol)
{
   double vstep = (lotStep > 0.0) ? lotStep : 0.01;
   double v = MathFloor(vol / vstep + 1e-8) * vstep;
   int    d = (int)MathMax(0, MathCeil(-MathLog10(vstep)));
   v = NormalizeDouble(v, d);
   if(v < minLot) return 0.0;
   if(maxLot > 0.0 && v > maxLot) v = maxLot;
   return v;
}

bool OpenHedgeVolume(double vol, string reason)
{
   double v = NormalizeHedgeVolume(vol);
   if(v <= 0.0)
   {
      Print(SrvTs(), "HEDGE: wolumen " + LotStr(vol) + " po normalizacji poniżej minimum — pomijam.");
      return false;
   }

   bool   approx = false;
   double margin = MarginFor(ORDER_TYPE_SELL, v, bid, approx);
   double freeM  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(!approx && margin > freeM)
   {
      Print(SrvTs(), StringFormat("HEDGE: BRAK DEPOZYTU na %s lota (wymagane %.2f, wolne %.2f) — "
            "longi zostają bez osłony!", LotStr(v), margin, freeM));
      return false;
   }

   string cmt = StringFormat("LT Hedge EMA%d M%d", EmaFilter_Period, Hedge_Magic);
   if(hedgeTrade.Sell(v, MySymbol, 0.0, 0.0, 0.0, cmt))
   {
      Print(SrvTs(), StringFormat("HEDGE OTWARTY: %s lota @ %s — %s", LotStr(v), PxStr(bid), reason));
      HedgeRefreshState();
      g_hedgeExpected = g_hedgeLots;
      g_hedgeOpAt     = TimeCurrent();
      return true;
   }
   Print(SrvTs(), StringFormat("HEDGE: nie udało się otworzyć %s lota — retcode %u (%s).",
         LotStr(v), hedgeTrade.ResultRetcode(), hedgeTrade.ResultRetcodeDescription()));
   return false;
}

int ReduceHedgeVolume(double vol, string reason)
{
   double remaining = NormalizeHedgeVolume(vol);
   if(remaining <= 0.0) return 0;

   ulong tickets[];
   datetime times[];
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != MySymbol)           continue;
      if(PositionGetInteger(POSITION_MAGIC) != Hedge_Magic)        continue;
      if(PositionGetInteger(POSITION_TYPE)  != POSITION_TYPE_SELL) continue;
      ArrayResize(tickets, cnt + 1);
      ArrayResize(times,   cnt + 1);
      tickets[cnt] = tk;
      times[cnt]   = (datetime)PositionGetInteger(POSITION_TIME);
      cnt++;
   }
   // najstarsze najpierw (FIFO)
   for(int a = 0; a < cnt - 1; a++)
      for(int b = a + 1; b < cnt; b++)
         if(times[b] < times[a])
         {
            datetime tt = times[a];   times[a]   = times[b];   times[b]   = tt;
            ulong    uu = tickets[a]; tickets[a] = tickets[b]; tickets[b] = uu;
         }

   int closed = 0;
   for(int i = 0; i < cnt && remaining > 0.0; i++)
   {
      if(!PositionSelectByTicket(tickets[i])) continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      if(v <= remaining + 1e-8 || (v - remaining) < minLot - 1e-8)
      {
         if(hedgeTrade.PositionClose(tickets[i])) { remaining -= v; closed++; }
         else Print(SrvTs(), StringFormat("HEDGE: nie udało się zamknąć #%I64u — retcode %u.",
                    tickets[i], hedgeTrade.ResultRetcode()));
      }
      else
      {
         double part = NormalizeHedgeVolume(remaining);
         if(part <= 0.0) break;
         if(hedgeTrade.PositionClosePartial(tickets[i], part)) { remaining -= part; closed++; }
         else Print(SrvTs(), StringFormat("HEDGE: nie udało się zamknąć częściowo %s z #%I64u — retcode %u.",
                    LotStr(part), tickets[i], hedgeTrade.ResultRetcode()));
      }
   }

   if(closed > 0)
      Print(SrvTs(), StringFormat("HEDGE ZREDUKOWANY o %s lota — %s",
            LotStr(vol - MathMax(remaining, 0.0)), reason));
   HedgeRefreshState();
   g_hedgeExpected = g_hedgeLots;
   g_hedgeOpAt     = TimeCurrent();
   g_statDirty     = true;
   return closed;
}

void CloseHedgeAll(string reason)
{
   HedgeRefreshState();
   if(g_hedgeLots <= 0.0) return;
   double before = g_hedgeLots, pl = g_hedgeFloat;
   ReduceHedgeVolume(before, reason);
   if(g_hedgeLots <= 0.0)
      Print(SrvTs(), StringFormat("HEDGE ZDJĘTY w całości: %s lota, wynik %.2f %s — %s",
            LotStr(before), pl, AccountInfoString(ACCOUNT_CURRENCY), reason));
   else
      Print(SrvTs(), StringFormat("HEDGE: zdjęcie niepełne — zostało %s z %s lota.",
            LotStr(g_hedgeLots), LotStr(before)));
}

// Ręczne zamknięcie / zmniejszenie hedga z terminala = blokada wznowienia.
void HedgeDetectManual()
{
   if(g_hedgeOpAt > 0 && TimeCurrent() - g_hedgeOpAt < HEDGE_SYNC_SEC)
   {
      g_hedgeExpected = g_hedgeLots;
      return;
   }
   double tol = ((lotStep > 0.0) ? lotStep : 0.01) * 0.5;
   if(g_hedgeLots >= g_hedgeExpected - tol)
   {
      g_hedgeExpected = g_hedgeLots;
      return;
   }

   double gone = g_hedgeExpected - g_hedgeLots;
   g_hedgeExpected  = g_hedgeLots;
   g_hedgeManualOff = true;
   g_hedgeManualAt  = TimeCurrent();
   HedgeLockSave();
   g_statDirty = true;

   if(g_hedgeLots <= 0.0)
      Print(SrvTs(), StringFormat("HEDGE: wykryto RĘCZNE ZAMKNIĘCIE %s lota. Automatyczne wznowienie "
            "ZABLOKOWANE (%s).", LotStr(gone),
            Hedge_ManualLockPerm ? "do usunięcia EA z wykresu"
                                 : "do potwierdzonego powrotu reżimu na wzrostowy, także po restarcie"));
   else
      Print(SrvTs(), StringFormat("HEDGE: wykryto RĘCZNE ZMNIEJSZENIE o %s lota, zostało %s — "
            "rebalans nie odbuduje wolumenu.", LotStr(gone), LotStr(g_hedgeLots)));
}

bool HedgeIntrabarBreak()
{
   if(!Hedge_ExitIntrabar)        return false;
   if(!g_trendReady || g_trendUp) return false;
   double lvl = TrendUpperLevel();
   if(lvl <= 0.0 || bid <= 0.0)   return false;
   return (bid > lvl * (1.0 + Hedge_IntrabarBufferPct / 100.0));
}

void ManageHedge()
{
   HedgeRefreshState();
   if(Hedge_Mode == HEDGE_OFF) return;

   static datetime lastAttempt = 0;
   HedgeDetectManual();

   double longLots = GridLongLots();
   if(longLots <= 0.0)
   {
      if(g_hedgeLots > 0.0 && Hedge_AutoExit)
         CloseHedgeAll("brak longów do zabezpieczenia");
      g_hedgeIntraOff = false;
      g_hedgeIntraBar = 0;
      return;
   }
   if(!g_trendReady) return;

   bool exitConfirmed = g_trendUp;

   if(g_hedgeManualOff && !Hedge_ManualLockPerm && exitConfirmed)
   {
      g_hedgeManualOff = false;
      g_hedgeManualAt  = 0;
      HedgeLockClear();
      Print(SrvTs(), StringFormat("HEDGE: blokada ręczna ZDJĘTA — reżim wzrostowy (%d zamknięć nad %s + %.2f%%).",
            g_trendCntUp, HedgeMAName(), EmaFilter_BufferPct));
   }

   // Po zdjęciu intrabar: powrót dopiero po kolejnym zamknięciu pod średnią albo luce.
   if(g_hedgeIntraOff)
   {
      string rearm = "";
      if(exitConfirmed)
         rearm = "-";
      else if(g_trendBarTime != g_hedgeIntraBar && g_trendCntDown > 0)
         rearm = StringFormat("kolejne zamknięcie %s pod średnią %s", PxStr(g_trendClose), PxStr(g_trendMA));
      else if(TrendEmergencyLevel() > 0.0 && bid < TrendEmergencyLevel())
         rearm = StringFormat("luka intrabar: Bid %s pod progiem awaryjnym %s", PxStr(bid), PxStr(TrendEmergencyLevel()));

      if(rearm != "")
      {
         g_hedgeIntraOff = false;
         g_hedgeIntraBar = 0;
         if(rearm != "-") Print(SrvTs(), "HEDGE: po zdjęciu intrabar zabezpieczenie może wrócić — ", rearm, ".");
      }
      else if(g_hedgeLots > 0.0 && Hedge_AutoExit)
      {
         CloseHedgeAll("zdjęcie intrabar (ponowienie)");
         return;
      }
   }

   if(g_hedgeLots > 0.0 && !exitConfirmed && !g_hedgeIntraOff && HedgeIntrabarBreak())
   {
      if(Hedge_AutoExit)
      {
         g_hedgeIntraOff   = true;
         g_hedgeIntraBar   = g_trendBarTime;
         g_hedgeIntraNoted = false;
         CloseHedgeAll(StringFormat("intrabar: Bid %s nad progiem wyjścia %s (%s + %.2f%%)",
                       PxStr(bid), PxStr(TrendUpperLevel()), HedgeMAName(), EmaFilter_BufferPct));
         return;
      }
      if(!g_hedgeIntraNoted)
      {
         g_hedgeIntraNoted = true;
         Print(SrvTs(), StringFormat("HEDGE: warunek zdjęcia intrabar spełniony (Bid %s nad %s), "
               "ale Hedge_AutoExit = false — decyzja operatora. Wynik hedga %.2f.",
               PxStr(bid), PxStr(TrendUpperLevel()), g_hedgeFloat));
      }
   }
   else if(!HedgeIntrabarBreak())
      g_hedgeIntraNoted = false;

   if(g_hedgeLots > 0.0 && exitConfirmed)
   {
      if(Hedge_AutoExit)
      {
         CloseHedgeAll(StringFormat("%d kolejnych zamknięć nad %s + %.2f%%",
                       g_trendCntUp, HedgeMAName(), EmaFilter_BufferPct));
         return;
      }
      if(!g_hedgeExitNoted)
      {
         g_hedgeExitNoted = true;
         Print(SrvTs(), StringFormat("HEDGE: warunek zdjęcia SPEŁNIONY (reżim wzrostowy), ale "
               "Hedge_AutoExit = false — zabezpieczenie zostaje. Wynik hedga %.2f.", g_hedgeFloat));
      }
   }
   else
      g_hedgeExitNoted = false;

   if(g_hedgeLots <= 0.0)
   {
      if(g_hedgeManualOff || g_hedgeIntraOff || HedgeIntrabarBreak()) return;

      bool   trigRegime = TrendIsDownNow();
      double emLvl      = TrendEmergencyLevel();
      bool   trigGap    = (emLvl > 0.0 && bid > 0.0 && bid < emLvl);
      if(!trigRegime && !trigGap) return;

      if(TimeCurrent() - lastAttempt < HEDGE_RETRY_SEC) return;
      lastAttempt = TimeCurrent();

      string why = trigGap
                   ? StringFormat("luka intrabar %.2f%% pod %s", EmaFilter_EmergencyPct, HedgeMAName())
                   : StringFormat("%d zamknięć %s pod średnią %s (%s)", g_trendCntDown,
                                  PxStr(g_trendClose), PxStr(TrendLowerLevel()), HedgeMAName());
      OpenHedgeVolume(longLots * Hedge_Ratio, why);
      return;
   }

   // Rebalans: wolumen hedga podąża za longami siatki (TP zmniejsza ekspozycję).
   double target = NormalizeHedgeVolume(longLots * Hedge_Ratio);
   double diff   = target - g_hedgeLots;
   double dead   = MathMax(lotStep, Hedge_RebalanceMin);
   if(MathAbs(diff) + 1e-8 < dead) return;
   if(diff > 0.0 && diff < minLot - 1e-8) return;
   if(diff > 0.0 && g_hedgeManualOff) return;
   if(TimeCurrent() - lastAttempt < HEDGE_RETRY_SEC) return;
   lastAttempt = TimeCurrent();

   if(diff > 0.0)
      OpenHedgeVolume(diff, "rebalans do " + LotStr(target) + " lota (longi " + LotStr(longLots) + ")");
   else
      ReduceHedgeVolume(-diff, "rebalans do " + LotStr(target) + " lota (longi " + LotStr(longLots) + ")");
}

string HedgeBlockName()
{
   switch(Hedge_BlockLongs)
   {
      case HEDGE_BLOCK_OFF:    return "nie blokuj";
      case HEDGE_BLOCK_REGIME: return "cały reżim spadkowy";
      case HEDGE_BLOCK_OPEN:   return "dopóki hedge stoi";
   }
   return "?";
}

// Podpis inputów, od których zależą ceny poziomów i TP zleceń.
string GridSigGV() { return "LT" + IntegerToString(Magic) + "_GSIG"; }

double GridInputsSig()
{
   string k = StringFormat("%d|%d|%d|%.8f|%d|%d|%.8f|%.8f|%d|%d|%.8f",
                           (int)High_Mode, (int)High_TF, High_Bars, High_Manual, (int)High_FollowNewHigh,
                           (int)Level_StepMode, Level_StepPct, Level_StepPoints, Level_Count, TP_LevelsUp,
                           High_RegridPct);
   uint h = 2166136261;                          // FNV-1a 32 bit
   int  n = StringLen(k);
   for(int i = 0; i < n; i++)
   {
      h ^= (uint)StringGetCharacter(k, i);
      h *= 16777619;
   }
   return (double)h;
}

string HedgeLockGV() { return "LT" + IntegerToString(Magic) + "_HLOCK"; }

void HedgeLockSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   GlobalVariableSet(HedgeLockGV(), (double)g_hedgeManualAt);
}

void HedgeLockClear()
{
   if(GlobalVariableCheck(HedgeLockGV())) GlobalVariableDel(HedgeLockGV());
}

bool HedgeLockLoad()
{
   if(MQLInfoInteger(MQL_TESTER)) return false;
   double v = 0.0;
   if(!GlobalVariableGet(HedgeLockGV(), v)) return false;
   g_hedgeManualOff = true;
   g_hedgeManualAt  = (datetime)v;
   return true;
}

string HedgeLockText()
{
   if(!g_hedgeManualOff) return "";
   return StringFormat("ZABLOKOWANY ręcznie od %s (%s)", TimeToString(g_hedgeManualAt, TIME_DATE | TIME_MINUTES),
                       Hedge_ManualLockPerm ? "do usunięcia EA" : "do powrotu nad średnią");
}

string HedgeStateText()
{
   if(Hedge_Mode == HEDGE_OFF) return "wyłączony";
   if(!g_trendReady)           return "czekam na dane średniej";
   if(g_hedgeLots > 0.0)
   {
      if(!Hedge_AutoExit && g_trendUp)
         return StringFormat("AKTYWNY — CZAS ZDJĄĆ RĘCZNIE (%d/%d św.)", g_trendCntUp, TrendNeedUp());
      return "AKTYWNY od " + TimeToString(g_hedgeOpened, TIME_DATE | TIME_MINUTES);
   }
   if(g_hedgeManualOff) return HedgeLockText();
   if(g_hedgeIntraOff)  return "zdjęty intrabar — czekam na zamknięcie pod średnią albo lukę";
   if(TrendIsDownNow())
   {
      if(GridLongLots() <= 0.0) return "reżim spadkowy — brak longów";
      return StringFormat("reżim spadkowy (%d/%d zamkn.) — zakładam przy najbliższej próbie",
                          g_trendCntDown, TrendNeedDown());
   }
   return "brak (reżim wzrostowy)";
}

// Cena, przy której hedge zamrozi stratę longów (0 = hedge wyłączony / nieznany).
double HedgeLossLevel(bool live)
{
   if(Hedge_Mode == HEDGE_OFF) return 0.0;
   if(live && g_hedgeLots > 0.0 && g_hedgeAvg > 0.0) return g_hedgeAvg;
   if(!g_trendReady || g_trendMA <= 0.0) return 0.0;
   double em = TrendEmergencyLevel();
   return (em > 0.0) ? em : TrendLowerLevel();
}

// Strata longa przy hedgu: do linii hedga cały wolumen, niżej część niezabezpieczona
// (1 − Hedge_Ratio) dalej do poziomu obsunięcia.
double ExitLossMoney(double entry, double lots, double hedgeLvl)
{
   double floorLvl = RiskDropLevel(entry);
   if(floorLvl <= 0.0) return 0.0;
   if(hedgeLvl <= 0.0 || floorLvl >= hedgeLvl)
      return MathMax(0.0, entry - floorLvl) * MoneyPerPrice(lots);

   double h     = MathMin(entry, hedgeLvl);
   double ratio = MathMax(0.0, MathMin(1.0, Hedge_Ratio));
   return MathMax(0.0, entry - h) * MoneyPerPrice(lots)
        + MathMax(0.0, h - floorLvl) * MoneyPerPrice(lots * (1.0 - ratio));
}

string HedgeExitLevelText()
{
   double ema = TrendUpperLevel();
   if(ema > 0.0 && Hedge_ExitIntrabar) ema *= (1.0 + Hedge_IntrabarBufferPct / 100.0);
   string txt = (ema > 0.0) ? "wyjście EMA " + PxStr(ema) + (Hedge_ExitIntrabar ? " intrabar" : " close")
                            : "wyjście EMA —";
   if(!Hedge_AutoExit) txt += " (ręcznie)";
   return txt;
}

//===========================================================================+
//| 12. STATYSTYKI Z HISTORII TRANSAKCJI                                     |
//===========================================================================+
//--------------------------------------------------------------------
// EaPositionIds
// Cel: identyfikatory pozycji otwartych przez EA — transakcja wejścia
//      (DEAL_ENTRY_IN) z Magic (longi siatki) albo Hedge_Magic (hedge).
// Uwagi: wołać po HistorySelect. Zamknięcie takiej pozycji liczy się do
//        wyniku EA niezależnie od magic transakcji zamykającej (ręcznie
//        z terminala, TP, SL, stop out, inny program).
//--------------------------------------------------------------------
void EaPositionIds(ulong &longIds[], ulong &hedgeIds[])
{
   ArrayResize(longIds, 0);
   ArrayResize(hedgeIds, 0);
   int total = HistoryDealsTotal();
   int nl = 0, nh = 0;
   for(int i = 0; i < total; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN)  continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != MySymbol)       continue;
      ulong pid = (ulong)HistoryDealGetInteger(d, DEAL_POSITION_ID);
      if(pid == 0) continue;
      long mg = HistoryDealGetInteger(d, DEAL_MAGIC);
      if(Hedge_Magic > 0 && mg == Hedge_Magic)
      { ArrayResize(hedgeIds, nh + 1, 64); hedgeIds[nh++] = pid; }
      else if(mg == Magic)
      { ArrayResize(longIds, nl + 1, 256); longIds[nl++] = pid; }
   }
   if(nl > 1) ArraySort(longIds);
   if(nh > 1) ArraySort(hedgeIds);
}

// Czy v jest w posortowanej tablicy a (wyszukiwanie binarne).
bool IdInSorted(const ulong &a[], ulong v)
{
   int lo = 0, hi = ArraySize(a) - 1;
   while(lo <= hi)
   {
      int mid = (lo + hi) / 2;
      if(a[mid] == v) return true;
      if(a[mid] < v) lo = mid + 1; else hi = mid - 1;
   }
   return false;
}

//--------------------------------------------------------------------
// DealOwner
// Cel: do kogo należy transakcja z historii: 1 = longi siatki EA,
//      2 = hedge EA, 0 = nie EA. Rozstrzyga pozycja (otwarta przez EA),
//      a dopiero potem magic samej transakcji.
//--------------------------------------------------------------------
int DealOwner(ulong d, const ulong &longIds[], const ulong &hedgeIds[])
{
   ulong pid = (ulong)HistoryDealGetInteger(d, DEAL_POSITION_ID);
   if(pid != 0)
   {
      if(IdInSorted(hedgeIds, pid)) return 2;
      if(IdInSorted(longIds,  pid)) return 1;
   }
   long mg = HistoryDealGetInteger(d, DEAL_MAGIC);
   if(Hedge_Magic > 0 && mg == Hedge_Magic) return 2;
   if(mg == Magic) return 1;
   return 0;
}

void UpdateHistoryStats(bool force)
{
   if(!force && !g_statDirty && TimeCurrent() - g_statAt < 300) return;
   g_statDirty = false;
   g_statAt    = TimeCurrent();

   g_statRealized = 0.0;  g_statTPCnt = 0;  g_statTPProfit = 0.0;
   g_statOtherCnt = 0;    g_statOtherProfit = 0.0;  g_hedgeRealized = 0.0;

   if(!HistorySelect(0, TimeCurrent() + 86400)) return;
   ulong longIds[], hedgeIds[];
   EaPositionIds(longIds, hedgeIds);
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != MySymbol) continue;
      int own = DealOwner(d, longIds, hedgeIds);
      if(own == 0) continue;

      double v = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP)
               + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);

      if(own == 2) { g_hedgeRealized += v; continue; }

      g_statRealized += v;
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         if(HistoryDealGetInteger(d, DEAL_REASON) == DEAL_REASON_TP)
         { g_statTPCnt++;    g_statTPProfit    += v; }
         else
         { g_statOtherCnt++; g_statOtherProfit += v; }
      }
   }
}

//===========================================================================+
//| 13. LINIE POZIOMÓW NA WYKRESIE                                           |
//===========================================================================+
string LinePrefix() { return "LT" + IntegerToString(Magic) + "_LN_"; }

void LineSet(string name, double price, color clr, ENUM_LINE_STYLE style, int width, string text)
{
   if(price <= 0.0) { ObjectDelete(0, name); return; }
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, name, OBJPROP_BACK,       true);
   }
   ObjectSetDouble (0, name, OBJPROP_PRICE, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetString (0, name, OBJPROP_TEXT,  text);
   ObjectSetString (0, name, OBJPROP_TOOLTIP, text);
}

void DrawLines(bool force)
{
   if(!Lines_Show || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))) return;
   string pre = LinePrefix();
   string key = PxStr(g_peak) + "|" + IntegerToString(g_levelCount) + "|" + PxStr(g_step);
   if(key != g_gridKey || force)
   {
      ObjectsDeleteAll(0, pre);
      g_gridKey = key;
   }
   if(g_levelCount <= 0) return;

   LineSet(pre + "PEAK", g_peak, Lines_PeakColor, STYLE_SOLID, 2, "LT szczyt " + PxStr(g_peak));
   for(int i = 1; i <= g_levelCount; i++)
   {
      bool pos = (ArraySize(g_posCnt) > i && g_posCnt[i] > 0);
      bool ord = (ArraySize(g_ordTk)  > i && g_ordTk[i]  != 0);
      color c = pos ? Lines_PosColor : ord ? Lines_OrderColor : Lines_FreeColor;
      string t = StringFormat("LT L%d %s  TP %s  %s", i, PxStr(g_lvl[i]), PxStr(LevelTP(i)),
                              pos ? "pozycja" : ord ? "zlecenie" : "wolny");
      LineSet(pre + "L" + IntegerToString(i), g_lvl[i], c, pos ? STYLE_SOLID : STYLE_DOT, 1, t);
   }
   double dd = RiskDropPct();
   if(dd > 0.0)
      LineSet(pre + "DD", RiskPeak() * (1.0 - dd / 100.0), Lines_DDColor, STYLE_DASHDOT, 1,
              StringFormat("LT poziom ryzyka -%.1f%%", dd));
   ChartRedraw();
}

//===========================================================================+
//| 14. PANELE — SILNIK (port z Grid Trader: bufor wierszy, auto-szerokość,  |
//|     przewijanie, zwijanie, przeciąganie, zapamiętana pozycja)            |
//===========================================================================+
void RowsClear()
{
   g_rowCount = 0;
   ArrayResize(g_rowLabel, 0);
   ArrayResize(g_rowValue, 0);
   ArrayResize(g_rowColor, 0);
   ArrayResize(g_rowType,  0);
   ArrayResize(g_rowBtn,   0);
   g_eqRow0 = -1;   // bufor bez wykresu, dopóki BuildEquityRows go nie doda
   g_eqRows = 0;
}

void RowAdd(int type, string label, string value, color clr)
{
   if(g_rowCount >= PNL_MAXROWS) return;
   ArrayResize(g_rowLabel, g_rowCount + 1);
   ArrayResize(g_rowValue, g_rowCount + 1);
   ArrayResize(g_rowColor, g_rowCount + 1);
   ArrayResize(g_rowType,  g_rowCount + 1);
   ArrayResize(g_rowBtn,   g_rowCount + 1);
   g_rowBtn  [g_rowCount] = "";
   g_rowLabel[g_rowCount] = label;
   g_rowValue[g_rowCount] = value;
   g_rowColor[g_rowCount] = clr;
   g_rowType [g_rowCount] = type;
   g_rowCount++;
}

void RowKV(string label, string value, color clr = clrNONE)
{
   RowAdd(PROW_KV, label, value, (clr == clrNONE) ? PanelValueColor : clr);
}

void RowSection(string text) { RowAdd(PROW_SECTION, text, "", PanelSectionColor); }

void RowSectionBtn(string text, string btnId)
{
   RowSection(text);
   if(g_rowCount > 0) g_rowBtn[g_rowCount - 1] = btnId;
}

void RowFull(string text, color clr = clrNONE)
{
   RowAdd(PROW_FULL, text, "", (clr == clrNONE) ? PanelLabelColor : clr);
}

void RowSpacer() { RowAdd(PROW_SPACER, "", "", PanelLabelColor); }

color ProfitColor(double v)
{
   if(v > 0.0) return C'90,220,120';
   if(v < 0.0) return C'255,110,110';
   return PanelValueColor;
}

int PanelRowH() { return PanelFontSize + 7; }

void PanelObjRect(string name, int x, int y, int w, int h, color bg, bool back, ENUM_BORDER_TYPE border)
{
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER,      CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE,   x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE,   y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE,       w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE,       h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR,     bg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, border);
   ObjectSetInteger(0, name, OBJPROP_COLOR,       clrDimGray);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,       1);
   ObjectSetInteger(0, name, OBJPROP_BACK,        back);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED,    false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,      true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,      0);
}

void PanelObjChunksClear(string name, int from)
{
   for(int k = from; ; k++)
   {
      string nm = name + "#" + IntegerToString(k);
      if(ObjectFind(0, nm) < 0) break;
      ObjectDelete(0, nm);
   }
}

void PanelObjLabelClear(string name)
{
   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   PanelObjChunksClear(name, 1);
}

void PanelObjLabelOne(string name, int x, int y, string text, color clr, int fontSize, string font)
{
   if(StringLen(text) == 0 || text == " ") { PanelObjLabelClear(name); return; }
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTED,   false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, name, OBJPROP_BACK,       false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  fontSize);
   ObjectSetString (0, name, OBJPROP_FONT,      font);
   ObjectSetString (0, name, OBJPROP_TEXT,      text);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,    10);
}

// Dłuższy tekst w kawałkach po PNL_LBL_CHUNK znaków (OBJ_LABEL ucina po 63).
// Kawałek k stoi na x + k × PNL_LBL_CHUNK × szerokość znaku. Szerokość znaku
// (czcionka paneli o stałej szerokości) bierzemy z OBJPROP_XSIZE narysowanego
// pełnego kawałka — TextGetSize z korektą DPI z tytułu (Arial Bold) potrafi
// się rozjechać o kilka pikseli i rozciąć kolumnę tabeli. Do pierwszego
// pomiaru: TextGetSize × g_panelTextK.
void PanelObjLabel(string name, int x, int y, string text, color clr, int fontSize, string font)
{
   int tlen = StringLen(text);
   if(tlen <= PNL_LBL_CHUNK)
   {
      PanelObjLabelOne(name, x, y, text, clr, fontSize, font);
      PanelObjChunksClear(name, 1);
      return;
   }
   if(font != PanelFontName)   // czcionka proporcjonalna (Arial Bold) — pomiar każdego kawałka
   {
      bool bold = (StringFind(font, "Bold") >= 0);
      TextSetFont(font, -fontSize * 10, bold ? FW_BOLD : FW_NORMAL);
      int cxp = x, kp = 0;
      for(int pos = 0; pos < tlen; pos += PNL_LBL_CHUNK, kp++)
      {
         string part = StringSubstr(text, pos, PNL_LBL_CHUNK);
         string nm   = (kp == 0) ? name : name + "#" + IntegerToString(kp);
         PanelObjLabelOne(nm, cxp, y, part, clr, fontSize, font);
         uint tw = 0, th = 0;
         if(TextGetSize(part, tw, th)) cxp += (int)MathRound(tw * g_panelTextK);
      }
      PanelObjChunksClear(name, kp);
      return;
   }
   string key = font + "|" + IntegerToString(fontSize);
   if(key != g_lblCharKey) { g_lblCharKey = key; g_lblCharW = 0.0; }

   // pomiar z poprzedniego rysowania: pierwszy kawałek ma zawsze PNL_LBL_CHUNK znaków
   if(g_lblCharW <= 0.0 && ObjectFind(0, name) >= 0)
   {
      string drawn = ObjectGetString(0, name, OBJPROP_TEXT);
      long   xs    = ObjectGetInteger(0, name, OBJPROP_XSIZE);
      if(StringLen(drawn) == PNL_LBL_CHUNK && StringGetCharacter(drawn, PNL_LBL_CHUNK - 1) != ' ' && xs > 0)
         g_lblCharW = (double)xs / PNL_LBL_CHUNK;
   }
   double cw = g_lblCharW;
   if(cw <= 0.0)
   {
      TextSetFont(font, -fontSize * 10, FW_NORMAL);
      uint tw = 0, th = 0;
      string probe = "";
      StringInit(probe, PNL_LBL_CHUNK, '0');
      if(TextGetSize(probe, tw, th) && tw > 0) cw = tw * g_panelTextK / PNL_LBL_CHUNK;
   }

   int k = 0;
   for(int pos = 0; pos < tlen; pos += PNL_LBL_CHUNK, k++)
   {
      string part = StringSubstr(text, pos, PNL_LBL_CHUNK);
      string nm   = (k == 0) ? name : name + "#" + IntegerToString(k);
      int    cx   = x + (int)MathRound(pos * cw);
      string trimmed = part;
      StringTrimRight(trimmed);
      if(StringLen(trimmed) == 0) { if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm); }
      else PanelObjLabelOne(nm, cx, y, part, clr, fontSize, font);
   }
   PanelObjChunksClear(name, k);
}

void PanelObjButton(string name, int x, int y, int w, int h, string text)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER,       CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE,   false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,       true);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE,  BORDER_RAISED);
      ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, clrGray);
      ObjectSetInteger(0, name, OBJPROP_BACK,         false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE,     w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE,     h);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clrBlack);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR,   clrGainsboro);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  PanelFontSize + 1);
   ObjectSetString (0, name, OBJPROP_FONT,      "Arial Bold");
   ObjectSetString (0, name, OBJPROP_TEXT,      text);
   ObjectSetInteger(0, name, OBJPROP_STATE,     false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,    20);
}

int PanelBtnX(LTPanel &p, int slot)
{
   return p.x + p.width - 3 - (slot + 1) * PNL_BTN_W - slot * PNL_BTN_GAP;
}

int PanelMaxRows(LTPanel &p)
{
   int rowH = PanelRowH();
   if(rowH <= 0) return PNL_MIN_ROWS;
   int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   int rows   = (chartH - p.y - PNL_HDR_H - PNL_PAD * 2 - PNL_BOTTOM_MARGIN) / rowH;
   return MathMax(rows, PNL_MIN_ROWS);
}

int PanelClampScroll(LTPanel &p, int maxRows)
{
   int maxScroll = MathMax(0, g_rowCount - maxRows);
   if(p.scroll > maxScroll) p.scroll = maxScroll;
   if(p.scroll < 0)         p.scroll = 0;
   return maxScroll;
}

string PanelTitleText(LTPanel &p, int visible, bool scroll)
{
   if(!p.expanded || !scroll) return p.title;
   return p.title + StringFormat("   [%d-%d/%d]", p.scroll + 1, p.scroll + visible, g_rowCount);
}

void PanelAutoFit(LTPanel &p)
{
   if(g_rowCount <= 0) { if(!p.autoW) p.width = p.fixedW; return; }

   uint tw = 0, th = 0;
   int  lw = 0, vw = 0, fw = 0;
   TextSetFont(PanelFontName, -PanelFontSize * 10, FW_NORMAL);
   for(int i = 0; i < g_rowCount; i++)
   {
      if(g_rowType[i] == PROW_SPACER || g_rowType[i] == PROW_SECTION) continue;
      if(g_rowType[i] == PROW_FULL)
      {
         if(StringLen(g_rowLabel[i]) > 0 && TextGetSize(g_rowLabel[i], tw, th)) fw = MathMax(fw, (int)tw);
         continue;
      }
      if(StringLen(g_rowLabel[i]) > 0 && TextGetSize(g_rowLabel[i], tw, th)) lw = MathMax(lw, (int)tw);
      if(StringLen(g_rowValue[i]) > 0 && TextGetSize(g_rowValue[i], tw, th)) vw = MathMax(vw, (int)tw);
   }
   TextSetFont("Arial Bold", -PanelFontSize * 10, FW_BOLD);
   for(int i = 0; i < g_rowCount; i++)
      if(g_rowType[i] == PROW_SECTION && StringLen(g_rowLabel[i]) > 0 && TextGetSize(g_rowLabel[i], tw, th))
         fw = MathMax(fw, (int)tw);

   bool   needScroll = p.expanded && (g_rowCount > PanelMaxRows(p));
   string ttlMax     = p.title;
   if(needScroll) ttlMax += StringFormat("   [%d-%d/%d]", g_rowCount, g_rowCount, g_rowCount);
   int nBtn = needScroll ? 3 : 1;
   int hdrW = 0;
   TextSetFont("Arial Bold", -(PanelFontSize + 1) * 10, FW_BOLD);
   if(TextGetSize(ttlMax, tw, th))
      hdrW = PNL_PAD + (int)(tw * g_panelTextK) + nBtn * (PNL_BTN_W + PNL_BTN_GAP) + 12;

   lw = (int)(lw * g_panelTextK);
   vw = (int)(vw * g_panelTextK);
   fw = (int)(fw * g_panelTextK);
   p.labelW = PNL_PAD + lw + PanelColGap;

   if(!p.autoW) { p.width = MathMax(p.fixedW, PNL_MINW); return; }

   int need = p.labelW + vw + PNL_PAD;
   need = MathMax(need, PNL_PAD * 2 + fw);
   need = MathMax(need, hdrW);
   need = MathMax(need, PNL_MINW);
   if(g_eqRow0 >= 0) need = MathMax(need, EQ_MINW);   // miejsce na wykres i jego przyciski
   p.width = need + PNL_TEXT_SAFETY;
}

// Współczynnik rysowany / mierzony tekst (skalowanie DPI) z paska tytułu.
void PanelCalibrate(LTPanel &p)
{
   string nm = p.prefix + "TTL";
   long xs = ObjectGetInteger(0, nm, OBJPROP_XSIZE);
   if(xs <= 0) return;
   string ttl = ObjectGetString(0, nm, OBJPROP_TEXT);
   if(ttl != p.calibTtl) { p.calibTtl = ttl; return; }
   uint tw = 0, th = 0;
   TextSetFont("Arial Bold", -(PanelFontSize + 1) * 10, FW_BOLD);
   if(!TextGetSize(ttl, tw, th) || tw == 0) return;
   double k = (double)xs / (double)tw;
   if(k >= 1.0 && k <= 3.0) g_panelTextK = k;
}

void PanelRender(LTPanel &p)
{
   PanelAutoFit(p);
   int rowH       = PanelRowH();
   int maxRows    = PanelMaxRows(p);
   int maxScroll  = PanelClampScroll(p, maxRows);
   bool needScroll = (maxScroll > 0);

   int visible = g_rowCount - p.scroll;
   if(visible > maxRows) visible = maxRows;
   if(visible < 0)       visible = 0;
   int bodyH = PNL_PAD * 2 + MathMax(visible, 1) * rowH;

   PanelObjRect(p.prefix + "HDR", p.x, p.y, p.width, PNL_HDR_H, PanelHeaderColor, false, BORDER_RAISED);
   PanelObjLabel(p.prefix + "TTL", p.x + PNL_PAD, p.y + 3, PanelTitleText(p, visible, needScroll),
                 clrWhite, PanelFontSize + 1, "Arial Bold");
   PanelObjButton(p.prefix + "BTN", PanelBtnX(p, 0), p.y + 2, PNL_BTN_W, PNL_HDR_H - 4, p.expanded ? "-" : "+");
   ObjectsDeleteAll(0, p.prefix + "RB_");   // przyciski w nagłówkach sekcji — rysowane od nowa

   if(p.expanded && needScroll)
   {
      PanelObjButton(p.prefix + "DN", PanelBtnX(p, 1), p.y + 2, PNL_BTN_W, PNL_HDR_H - 4, "▼");
      PanelObjButton(p.prefix + "UP", PanelBtnX(p, 2), p.y + 2, PNL_BTN_W, PNL_HDR_H - 4, "▲");
   }
   else
   {
      ObjectDelete(0, p.prefix + "DN");
      ObjectDelete(0, p.prefix + "UP");
   }

   if(!p.expanded)
   {
      ObjectDelete(0, p.prefix + "BG");
      ObjectDelete(0, p.prefix + "EQ");
      for(int v = 0; v < p.rowsDrawn; v++)
      {
         PanelObjLabelClear(p.prefix + "L" + IntegerToString(v));
         PanelObjLabelClear(p.prefix + "V" + IntegerToString(v));
      }
      p.rowsDrawn = 0;
      return;
   }

   if(ObjectFind(0, p.prefix + "BG") < 0) ObjectDelete(0, p.prefix + "EQ");   // obraz musi powstać nad tłem
   PanelObjRect(p.prefix + "BG", p.x, p.y + PNL_HDR_H, p.width, bodyH, PanelBgColor, PanelTransparent, BORDER_FLAT);
   int yTop = p.y + PNL_HDR_H + PNL_PAD;
   for(int v = 0; v < visible; v++)
   {
      int    i  = p.scroll + v;
      string nL = p.prefix + "L" + IntegerToString(v);
      string nV = p.prefix + "V" + IntegerToString(v);
      int    ry = yTop + v * rowH;
      switch(g_rowType[i])
      {
         case PROW_SPACER:
         case PROW_CHART:   // miejsce wykresu kapitału — obraz kładzie PanelEqPlace
            PanelObjLabelClear(nL);
            PanelObjLabelClear(nV);
            break;
         case PROW_SECTION:
            PanelObjLabel(nL, p.x + PNL_PAD, ry, g_rowLabel[i], g_rowColor[i], PanelFontSize, "Arial Bold");
            PanelObjLabelClear(nV);
            if(g_rowBtn[i] == "EQ") PanelEqButtons(p, ry);
            break;
         case PROW_FULL:
            PanelObjLabel(nL, p.x + PNL_PAD, ry, g_rowLabel[i], g_rowColor[i], PanelFontSize, PanelFontName);
            PanelObjLabelClear(nV);
            break;
         default:
            PanelObjLabel(nL, p.x + PNL_PAD, ry, g_rowLabel[i], PanelLabelColor, PanelFontSize, PanelFontName);
            PanelObjLabel(nV, p.x + p.labelW, ry, g_rowValue[i], g_rowColor[i], PanelFontSize, PanelFontName);
            break;
      }
   }
   for(int v = visible; v < p.rowsDrawn; v++)
   {
      PanelObjLabelClear(p.prefix + "L" + IntegerToString(v));
      PanelObjLabelClear(p.prefix + "V" + IntegerToString(v));
   }
   p.rowsDrawn = visible;
   if(p.prefix == g_panel[1].prefix) PanelEqPlace(p, yTop, visible, rowH);
   PanelCalibrate(p);
}

void PanelScroll(LTPanel &p, int idx, int step)
{
   if(!p.expanded) return;
   PanelBuild(idx);
   p.scroll += step;
   PanelRender(p);
   ChartRedraw();
}

void PanelReposition(LTPanel &p, int dx, int dy)
{
   if(StringLen(p.prefix) == 0 || (dx == 0 && dy == 0)) return;
   for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
   {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, p.prefix) != 0) continue;
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, ObjectGetInteger(0, nm, OBJPROP_XDISTANCE) + dx);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, ObjectGetInteger(0, nm, OBJPROP_YDISTANCE) + dy);
   }
   ChartRedraw();
}

void PanelDelete(LTPanel &p)
{
   if(StringLen(p.prefix) == 0) return;
   ObjectsDeleteAll(0, p.prefix);
   p.rowsDrawn = 0;
}

void PanelsDeleteAll()
{
   for(int i = 0; i < PNL_COUNT; i++) PanelDelete(g_panel[i]);
   ChartRedraw();
}

string PanelGVName(LTPanel &p, string suffix)
{
   return "LT" + IntegerToString(Magic) + "_" + p.prefix + suffix;
}

void PanelSaveState(LTPanel &p)
{
   if(!PanelRememberPos) return;
   GlobalVariableSet(PanelGVName(p, "X"), (double)p.x);
   GlobalVariableSet(PanelGVName(p, "Y"), (double)p.y);
   GlobalVariableSet(PanelGVName(p, "E"), p.expanded ? 1.0 : 0.0);
}

void PanelLoadState(LTPanel &p)
{
   if(!PanelRememberPos) return;
   double v = 0.0;
   if(GlobalVariableGet(PanelGVName(p, "X"), v)) p.x        = (int)v;
   if(GlobalVariableGet(PanelGVName(p, "Y"), v)) p.y        = (int)v;
   if(GlobalVariableGet(PanelGVName(p, "E"), v)) p.expanded = (v > 0.5);
}

void PanelSetup(int i, string prefix, string title, int x, int y, int w, bool autoW, bool expanded)
{
   g_panel[i].prefix    = prefix;
   g_panel[i].title     = title;
   g_panel[i].x         = x;
   g_panel[i].y         = y;
   g_panel[i].width     = w;
   g_panel[i].labelW    = (int)(w * 0.5);
   g_panel[i].autoW     = autoW;
   g_panel[i].fixedW    = w;
   g_panel[i].expanded  = expanded;
   g_panel[i].dragDX    = 0;
   g_panel[i].dragDY    = 0;
   g_panel[i].rowsDrawn = 0;
   g_panel[i].scroll    = 0;
   g_panel[i].calibTtl  = "";
   PanelLoadState(g_panel[i]);
}

void PanelsInit()
{
   PanelSetup(0, "LT1_", "LEVEL TRADER  •  USTAWIENIA",    Panel1_X, Panel1_Y, Panel1_Width, Panel1_AutoWidth, Panel1_Expanded);
   PanelSetup(1, "LT2_", "LEVEL TRADER  •  POZYCJE",       Panel2_X, Panel2_Y, Panel2_Width, Panel2_AutoWidth, Panel2_Expanded);
   PanelSetup(2, "LT3_", "LEVEL TRADER  •  RYNEK / HEDGE", Panel3_X, Panel3_Y, Panel3_Width, Panel3_AutoWidth, Panel3_Expanded);
   double eqV = 0.0;
   if(PanelRememberPos && GlobalVariableGet(PanelGVName(g_panel[1], "R"), eqV))
      g_eqRange = (int)MathMax(0, MathMin(EQ_RANGES - 1, eqV));
   if(PanelRememberPos && GlobalVariableGet(PanelGVName(g_panel[1], "H"), eqV))
      g_eqHidden = (eqV > 0.5);
   g_panelDrag = -1;
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
}

void PanelsRefresh()
{
   if(!g_ui) return;
   for(int i = 0; i < PNL_COUNT; i++)
   {
      if(g_panel[i].expanded) PanelBuild(i); else RowsClear();
      PanelRender(g_panel[i]);
   }
   ChartRedraw();
}

void PanelBuild(int idx)
{
   if(idx == 0)      BuildPanelSettings();
   else if(idx == 1) BuildPanelPositions();
   else              BuildPanelMarket();
}

void PanelHandleDrag(LTPanel &p, int idx, int x, int y, int mouseState)
{
   bool lmb     = ((mouseState & 1) == 1);
   bool over    = (x >= p.x && x <= p.x + p.width && y >= p.y && y <= p.y + PNL_HDR_H);
   bool overBtn = (x >= PanelBtnX(p, 2) - 4);

   if(g_panelDrag == -1 && over && !overBtn && lmb)
   {
      g_panelDrag = idx;
      p.dragDX    = x - p.x;
      p.dragDY    = y - p.y;
      ChartSetInteger(0, CHART_DRAG_TRADE_LEVELS, false);
      ChartSetInteger(0, CHART_MOUSE_SCROLL,      false);
   }
   if(g_panelDrag != idx) return;

   if(lmb)
   {
      int chartW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
      int chartH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      int oldX = p.x, oldY = p.y;
      p.x = x - p.dragDX;
      p.y = y - p.dragDY;
      if(p.x < 0) p.x = 0;
      if(p.y < 0) p.y = 0;
      if(p.x > chartW - p.width)   p.x = chartW - p.width;
      if(p.y > chartH - PNL_HDR_H) p.y = chartH - PNL_HDR_H;
      PanelReposition(p, p.x - oldX, p.y - oldY);
   }
   else
   {
      g_panelDrag = -1;
      ChartSetInteger(0, CHART_DRAG_TRADE_LEVELS, true);
      ChartSetInteger(0, CHART_MOUSE_SCROLL,      true);
      PanelSaveState(p);
      if(p.expanded) PanelScroll(p, idx, 0);
      else           ChartRedraw();
   }
}

//===========================================================================+
//| 15. PANELE — TREŚĆ                                                       |
//===========================================================================+
string DropSourceText()
{
   if(Risk_DropMode == RDROP_SET) return "zadane";
   return StringFormat("hist. x 1,1, %s, %d św.", EnumToString(g_histDDTF), g_histDDBars);
}

// W tekstach z dwoma scenariuszami podmienia etykietę „DDx1.1” na „zadane”.
string HoLbl(string s)
{
   if(Risk_DropMode == RDROP_SET) StringReplace(s, "DDx1.1", "zadane");
   return s;
}

string HighSourceText()
{
   switch(High_Mode)
   {
      case HIGH_ALLTIME: return "cała historia " + EnumToString(g_histHighTF);
      case HIGH_BARS:    return StringFormat("%d św. %s", High_Bars, EnumToString(High_TF));
      case HIGH_MANUAL:  return "ręcznie";
   }
   return "?";
}

string EntryStateText(color &clr)
{
   if(g_blockWhy != "") { clr = C'255,150,150'; return "ZABLOKOWANE: " + g_blockWhy; }
   if(g_softWhy  != "") { clr = CLR_WARN;       return "wstrzymane: " + g_softWhy; }
   if(g_riskWhy  != "") { clr = CLR_WARN;       return "dozwolone, " + g_riskWhy; }
   clr = CLR_GOOD;
   return "dozwolone";
}

//--------------------------------------------------------------------
// Panel 1: USTAWIENIA
//--------------------------------------------------------------------
void BuildPanelSettings()
{
   RowsClear();
   string cur = AccountInfoString(ACCOUNT_CURRENCY);

   RowSection("INSTRUMENT");
   RowKV("Symbol",             MySymbol);
   RowKV("Czas serwera",       TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES));
   RowKV("Bid / Ask",          PxStr(bid) + " / " + PxStr(ask));
   RowKV("Spread",             IntegerToString(spreadPts) + " pkt");
   RowKV("Tick size / value",  DoubleToString(tickSize, digi) + " / " + DoubleToString(tickValue, 4) + " " + cur);
   RowKV("Contract size",      DoubleToString(contractSize, 2));
   RowKV("Lot min / krok / max", LotStr(minLot) + " / " + LotStr(lotStep) + " / " + LotStr(maxLot));
   RowKV("Magic / hedge",      IntegerToString(Magic) + " / " + IntegerToString(Hedge_Magic));
   RowSpacer();

   RowSection("SIATKA POZIOMÓW");
   RowKV("Szczyt", (g_peak > 0.0) ? PxStr(g_peak) + "  (" + HighSourceText() + ")" : "brak danych",
         (g_peak > 0.0) ? clrNONE : CLR_BAD);
   if(High_Mode != HIGH_MANUAL && g_peak > 0.0)
      RowKV("Przeliczenie siatki", (High_RegridPct > 0.0)
            ? StringFormat("szczyt o %.2f%% wyżej: %s", High_RegridPct, PxStr(g_peak * (1.0 + High_RegridPct / 100.0)))
            : "przy każdym nowym szczycie");
   RowKV("Odstęp poziomów", StepText());
   if(g_levelCount > 0)
   {
      RowKV("Liczba poziomów", IntegerToString(g_levelCount) +
            ((g_levelCount < Level_Count) ? StringFormat(" (z %d — reszta poniżej zera)", Level_Count) : ""));
      RowKV("Poziom 1 / ostatni", PxStr(g_lvl[1]) + " / " + PxStr(g_lvl[g_levelCount]));
      RowKV("Głębokość siatki", StringFormat("-%.2f%% od szczytu",
            (g_peak > 0.0) ? (g_peak - g_lvl[g_levelCount]) / g_peak * 100.0 : 0.0));
   }
   RowKV("Wejście", (Entry_Mode == ENTRY_PENDING)
         ? "zlecenia Buy Limit" + (Pending_FillCurrent ? (Market_OnDropOnly ? " + kupno rynkowe poziomu nad ceną (po spadku)"
                                                                            : " + kupno rynkowe poziomu nad ceną") : "")
         : "kupno rynkowe przy dojściu ceny (bez zleceń)");
   if(Entry_Mode == ENTRY_PENDING)
      RowKV("Zlecenia wyprzedzające", (Pending_Ahead > 0) ? IntegerToString(Pending_Ahead) + " poz. pod ceną"
                                                         : "wszystkie wolne poziomy pod ceną");
   RowKV("Take Profit", (TPUp() == 1) ? "poziom wyżej (poziom 1: szczyt)"
         : StringFormat("%d poziomy wyżej (górne: szczyt)", TP_LevelsUp));
   RowKV("Przy blokadzie filtra", (Blocked_Orders == BLOCKED_DELETE) ? "usuń zlecenia" : "zostaw zlecenia");
   RowKV("Nowy szczyt", High_FollowNewHigh ? "przesuwa siatkę w górę" : "siatka stoi");
   RowSpacer();

   RowSection("WIELKOŚĆ POZYCJI");
   RowKV("Tryb", (Lot_Mode == LOT_FIXED) ? "stały lot x mnożnik"
         : StringFormat("z ryzyka %.2f%% kapitału EA x mnożnik", Risk_PercentPerLevel));
   if(Lot_Mode == LOT_FIXED) RowKV("Lot standardowy", LotStr(StartLots));
   string ml = "";
   int nm = ArraySize(g_mult);
   for(int k = 0; k < nm && k < 12; k++) ml += ((k > 0) ? ", " : "") + DoubleToString(g_mult[k], 2);
   if(nm > 12) ml += ", ...";
   RowKV("Mnożniki poziomów", ml + "  (ostatni powtarzany)");
   if(Lot_GrowthPct != 0.0) RowKV("Wzrost mnożnika", StringFormat("%+.2f%% na poziom", Lot_GrowthPct));
   if(g_levelCount > 0)
   {
      double sum = 0.0;
      int zero = 0;
      for(int i = 1; i <= g_levelCount; i++) { sum += g_lvlLots[i]; if(g_lvlLots[i] <= 0.0) zero++; }
      RowKV("Lot poziomu 1 / ostatniego", LotStr(g_lvlLots[1]) + " / " + LotStr(g_lvlLots[g_levelCount]));
      RowKV("Pełna siatka", LotStr(sum) + " lota" + ((zero > 0) ? StringFormat(", %d poz. z lotem 0", zero) : ""),
            (zero > 0) ? CLR_WARN : clrNONE);
   }
   if(Risk_MaxLots > 0.0) RowKV("Max. lot pozycji", LotStr(Risk_MaxLots));
   RowSpacer();

   RowSection("RYZYKO");
   double cap = RiskCapital();
   RowKV("Kapitał EA", StringFormat("%.2f %s (%s x %.0f%%)", cap, cur,
         (Risk_Base == RISK_BASE_EQUITY) ? "equity" : "balans", CapPct()));
   double ddp = RiskDropPct();
   RowKV("Ryzyko liczone do", (ddp > 0.0)
         ? StringFormat("-%.2f%% (%s) -> %s", ddp, DropSourceText(), PxStr(RiskPeak() * (1.0 - ddp / 100.0)))
         : "brak historii do obsunięcia", (ddp > 0.0) ? clrNONE : CLR_BAD);
   RowKV("Limit łącznego ryzyka", Risk_UseTotalLimit
         ? StringFormat("%.2f%% = %.2f %s", Risk_MaxTotalPct, RiskLimitMoney(), cur) : "wyłączony");
   RowSpacer();

   RowSection("FILTRY WEJŚCIA");
   RowKV("Filtr EMA", EmaFilter_Use ? EmaFilterName() + "  " + TrendEMAPanelText()
                                    : "wyłączony", !EmaFilter_Use ? CLR_MUTED
                                    : !g_trendReady ? CLR_WARN : g_trendUp ? CLR_GOOD : CLR_BAD);
   RowKV("Filtr SuperTrend", ST_Filter_Use
         ? StringFormat("%s %d x %.2f  %s", EnumToString(ST_Filter_TF), ST_Filter_Period, ST_Filter_Multiplier,
                        (stFilter_Dir == 1) ? "W GÓRĘ " + PxStr(stFilter_Level)
                      : (stFilter_Dir == -1) ? "W DÓŁ " + PxStr(stFilter_Level) : "czekam na dane")
         : "wyłączony", !ST_Filter_Use ? CLR_MUTED : (stFilter_Dir == 1) ? CLR_GOOD
                        : (stFilter_Dir == -1) ? CLR_BAD : CLR_WARN);
   RowKV("Hedge", (Hedge_Mode == HEDGE_OFF) ? "wyłączony"
         : StringFormat("EMA, %.0f%% longów, blokada: %s", Hedge_Ratio * 100.0, HedgeBlockName()),
         (Hedge_Mode == HEDGE_OFF) ? CLR_MUTED : clrNONE);
   RowKV("Filtr czasu", UseTimeLimit ? StringFormat("%02d:%02d - %02d:%02d", StartTradingHour, StartTradingMinute,
                                                    EndTradingHour, EndTradingMinute) : "wyłączony");
   RowKV("Filtr spreadu", UseSpreadFilter ? "max " + IntegerToString(MaxSpread) + " pkt" : "wyłączony");
   color ec = clrNONE;
   string et = EntryStateText(ec);
   RowKV("Nowe wejścia", et, ec);
}

//--------------------------------------------------------------------
// Panel 2: POZYCJE — wynik, tabela poziomów z ryzykiem, ryzyko portfela
//--------------------------------------------------------------------
void BuildPanelPositions()
{
   RowsClear();
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double cap = RiskCapital();

   RowSection("WYNIK");
   double fl = GridLongFloating();
   RowKV("Zrealizowany (longi)", StringFormat("%.2f %s", g_statRealized, cur), ProfitColor(g_statRealized));
   RowKV("  zamknięte na TP", StringFormat("%d poz.  |  %.2f %s", g_statTPCnt, g_statTPProfit, cur),
         ProfitColor(g_statTPProfit));
   if(g_statOtherCnt > 0)
      RowKV("  zamknięte inaczej", StringFormat("%d poz.  |  %.2f %s", g_statOtherCnt, g_statOtherProfit, cur),
            ProfitColor(g_statOtherProfit));
   RowKV("Pozycje otwarte", StringFormat("%.2f %s", fl, cur), ProfitColor(fl));
   double hAll = 0.0;
   if(Hedge_Mode != HEDGE_OFF || MathAbs(g_hedgeRealized) > 0.0001 || g_hedgeLots > 0.0)
   {
      hAll = g_hedgeRealized + g_hedgeFloat;
      RowKV("Hedge zreal. / otwarty", StringFormat("%.2f / %.2f %s", g_hedgeRealized, g_hedgeFloat, cur), ProfitColor(hAll));
   }
   double tot = g_statRealized + fl + hAll;
   RowKV("Razem", StringFormat("%.2f %s", tot, cur), ProfitColor(tot));
   RowSpacer();

   if(EqChart_Show) BuildEquityRows();

   double ddp  = RiskDropPct();
   double peak = RiskPeak();
   double ddPx = (ddp > 0.0) ? peak * (1.0 - ddp / 100.0) : 0.0;
   bool   hcol = (Hedge_Mode != HEDGE_OFF);
   double hPlan = HedgeLossLevel(false);
   double hLive = HedgeLossLevel(true);

   RowSection(HoLbl(StringFormat("POZIOMY (ryzyko do -%.1f%% DDx1.1 = %s)", ddp, (ddPx > 0.0) ? PxStr(ddPx) : "—")));
   if(g_levelCount <= 0)
      RowFull("Siatka niepoliczona — brak szczytu.", CLR_BAD);
   else
   {
      string hdr = StringFormat("%-5s %10s %10s %8s %-6s %9s %9s %10s %6s",
                                "Lv", "Cena", "TP", "Lot", "Stan", "Wynik", "Ryzyko", "Narast.", "%kap");
      if(hcol) hdr += StringFormat(" %9s", "Do hdg");
      RowFull(hdr, CLR_HDR);

      double cum = 0.0, cumH = 0.0, openR = 0.0, openH = 0.0, sumLots = 0.0, sumPnl = 0.0, ordR = 0.0;
      int    nPos = 0, nOrd = 0;
      bool   askMarked = false, ddMarked = false;
      for(int i = 1; i <= g_levelCount; i++)
      {
         double price = g_lvl[i];
         if(!askMarked && ask > price)
         {
            RowFull(StringFormat("      ---- Ask %s ----", PxStr(ask)), CLR_WARN);
            askMarked = true;
         }
         if(!ddMarked && ddPx > 0.0 && ddPx > price)
         {
            RowFull(HoLbl(StringFormat("      ---- poziom ryzyka %s (-%.1f%% DDx1.1) ----", PxStr(ddPx), ddp)), C'255,150,150');
            ddMarked = true;
         }

         bool   pos  = (g_posCnt[i] > 0);
         bool   ord  = (g_ordTk[i] != 0);
         double lots = pos ? g_posLots[i] : g_lvlLots[i];
         double ent  = pos ? g_posEntry[i] : price;
         double risk = LevelRiskMoney(ent, lots);
         double rH   = hcol ? ExitLossMoney(ent, lots, pos ? hLive : hPlan) : 0.0;
         cum  += risk;
         cumH += rH;
         if(pos) { openR += risk; openH += rH; sumLots += lots; sumPnl += g_posPnl[i]; nPos++; }
         if(ord) { ordR += risk; nOrd++; }

         string st  = pos ? ((g_posCnt[i] > 1) ? StringFormat("POZx%d", g_posCnt[i]) : "POZ")
                    : ord ? "ZLEC" : (lots <= 0.0) ? "lot0" : "-";
         string lv  = IntegerToString(i) + ((i == g_zone) ? "<" : "");
         string row = StringFormat("%-5s %10s %10s %8s %-6s %9s %9s %10s %6s",
                                   lv, PxStr(price), PxStr(LevelTP(i)), LotStr(lots), st,
                                   pos ? DoubleToString(g_posPnl[i], 2) : "",
                                   DoubleToString(risk, 2), DoubleToString(cum, 2),
                                   (cap > 0.0) ? DoubleToString(cum / cap * 100.0, 1) : "-");
         if(hcol) row += StringFormat(" %9s", DoubleToString(rH, 2));
         color rc = pos ? C'160,210,255' : ord ? CLR_GOOD : CLR_MUTED;
         if(i == g_zone) rc = C'255,220,120';
         RowFull(row, rc);
      }
      if(!askMarked) RowFull(StringFormat("      ---- Ask %s ----", PxStr(ask)), CLR_WARN);

      string sum = StringFormat("%-5s %10s %10s %8s %-6s %9s %9s %10s %6s", "RAZEM", "", "",
                                LotStr(sumLots), StringFormat("%dP%dZ", nPos, nOrd), DoubleToString(sumPnl, 2),
                                DoubleToString(openR, 2), DoubleToString(cum, 2),
                                (cap > 0.0) ? DoubleToString(cum / cap * 100.0, 1) : "-");
      if(hcol) sum += StringFormat(" %9s", DoubleToString(cumH, 2));
      RowFull(sum, CLR_SUM);
      RowFull("Ryzyko = strata od wejścia (poziomu) do poziomu ryzyka; Narast. = suma od poziomu 1 w dół.", CLR_MUTED);
      if(g_offCnt > 0)
         RowFull(StringFormat("Poza siatką: %d poz., %s lota, wynik %.2f %s", g_offCnt, LotStr(g_offLots), g_offPnl, cur),
                 CLR_WARN);
      RowSpacer();

      // --- ryzyko portfela ---
      RowSection("RYZYKO PORTFELA");
      double histPx = (g_histDDPct > 0.0) ? peak * (1.0 - g_histDDPct / 100.0) : 0.0;
      double openHist = 0.0, fullHist = 0.0, fullR = 0.0, fullLots = 0.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(!IsGridLong()) continue;
         double e = PositionGetDouble(POSITION_PRICE_OPEN), v = PositionGetDouble(POSITION_VOLUME);
         double hl = DropLevelFor(e, g_histDDPct, peak);
         if(hl > 0.0) openHist += MathMax(0.0, e - hl) * MoneyPerPrice(v);
      }
      for(int i = 1; i <= g_levelCount; i++)
      {
         bool   pos  = (g_posCnt[i] > 0);
         double lots = pos ? g_posLots[i] : g_lvlLots[i];
         double ent  = pos ? g_posEntry[i] : g_lvl[i];
         fullR    += LevelRiskMoney(ent, lots);
         fullLots += lots;
         double hl = DropLevelFor(ent, g_histDDPct, peak);
         if(hl > 0.0) fullHist += MathMax(0.0, ent - hl) * MoneyPerPrice(lots);
      }
      double offR = 0.0;   // pozycje poza siatką
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(!IsGridLong()) continue;
         double e = PositionGetDouble(POSITION_PRICE_OPEN);
         int lv = CommentLevel(PositionGetString(POSITION_COMMENT));
         if(lv < 1 || lv > g_levelCount) lv = LevelOfPrice(e);
         if(lv < 1 || lv > g_levelCount) offR += LevelRiskMoney(e, PositionGetDouble(POSITION_VOLUME));
      }
      openR += offR;
      fullR += offR;

      RowKV("Hist. obsunięcie", (g_histDDPct > 0.0)
            ? StringFormat("-%.2f%% -> %s  (%s, %d św.)", g_histDDPct, PxStr(histPx), EnumToString(g_histDDTF), g_histDDBars)
            : "brak historii", (g_histDDPct > 0.0) ? clrNONE : CLR_WARN);
      RowKV("Poziom ryzyka", (ddp > 0.0) ? StringFormat("-%.2f%% -> %s  (%s)", ddp, PxStr(ddPx), DropSourceText())
            : "brak", (ddp > 0.0) ? CLR_WARN : CLR_BAD);
      RowKV("  od szczytu", PxStr(peak), CLR_HDR);
      RowKV("Ryzyko otwarte", HoLbl(StringFormat("%.2f %s (%.2f%%)  |  do hist. DD %.2f", openR, cur,
            (cap > 0.0) ? openR / cap * 100.0 : 0.0, openHist)));
      if(nOrd > 0)
         RowKV("  + zlecenia oczekujące", StringFormat("%.2f %s (%d zleceń)", ordR, cur, nOrd), CLR_HDR);
      RowKV("Ryzyko pełnej siatki", StringFormat("%.2f %s (%.2f%%)  |  do hist. DD %.2f", fullR, cur,
            (cap > 0.0) ? fullR / cap * 100.0 : 0.0, fullHist),
            (cap > 0.0 && fullR > cap) ? CLR_BAD : CLR_WARN);
      if(hcol)
         RowKV("Z hedgem: otwarte / pełna", StringFormat("%.2f / %.2f %s  (hedge %s)", openH, cumH, cur,
               (hLive > 0.0) ? PxStr(hLive) : "—"));
      if(Risk_UseTotalLimit)
      {
         double lim = RiskLimitMoney();
         RowKV("Limit łącznego ryzyka", StringFormat("%.2f %s (%.2f%%), wolne %.2f", lim, cur, Risk_MaxTotalPct,
               MathMax(0.0, lim - openR)), (openR >= lim) ? CLR_BAD : (openR >= 0.8 * lim) ? CLR_WARN : CLR_GOOD);
      }

      bool ap = false;
      double mFull = MarginFor(ORDER_TYPE_BUY, fullLots, (ddPx > 0.0) ? ddPx : g_lvl[g_levelCount], ap);
      double need  = fullR + mFull;
      double eq    = AccountInfoDouble(ACCOUNT_EQUITY) * CapPct() / 100.0;
      RowKV("Depozyt pełnej siatki na dnie", StringFormat("%s%.2f %s (%s lota)", ap ? "~" : "", mFull, cur, LotStr(fullLots)));
      RowKV("Potrzebna gotówka", StringFormat("%.2f %s  (ryzyko + depozyt)", need, cur));
      RowKV("Equity EA", StringFormat("%.2f %s", eq, cur));
      RowKV("Zapas", (eq - need >= 0.0) ? StringFormat("ZAPAS %.2f %s", eq - need, cur)
                                        : StringFormat("BRAKUJE %.2f %s", need - eq, cur),
            (eq - need >= 0.0) ? CLR_GOOD : CLR_BAD);
   }
   RowSpacer();

   if(g_hedgeLots > 0.0)
   {
      RowSection("HEDGE");
      RowFull(StringFormat("%-6s %8s %9s %12s  %s", "poz.", "lota", "float", "@ średnia", ""), CLR_HDR);
      RowFull(StringFormat("%-6s %8s %9.2f %12s  %s", "HDG", LotStr(g_hedgeLots), g_hedgeFloat,
                           "@" + PxStr(g_hedgeAvg), HedgeExitLevelText()), ProfitColor(g_hedgeFloat));
      RowFull(StringFormat("%-6s %8s %9.2f", "+HDG", LotStr(GridLongLots()), fl + g_hedgeFloat),
              ProfitColor(fl + g_hedgeFloat));
      RowSpacer();
      BuildHedgeOffSection(cur);
   }
}

// Sekcja PO ZDJĘCIU HEDGA — ryzyko longów do hist. dna i do poziomu z Risk_DropMode.
void BuildHedgeOffSection(string cur)
{
   if(g_hedgeLots <= 0.0) return;
   RowSection("PO ZDJĘCIU HEDGA (do hist. dna)");
   double dd1 = g_histDDPct;
   double dd2 = RiskDropPct();
   if(dd1 <= 0.0 || dd2 <= 0.0 || dd2 >= 100.0 || bid <= 0.0)
   {
      RowFull("Historyczne obsunięcie jeszcze nieznane - brak historii cen.", CLR_MUTED);
      RowSpacer();
      return;
   }

   double peak = RiskPeak();
   double lots = 0.0, sumE = 0.0, full1 = 0.0, full2 = 0.0;
   double b1 = peak * (1.0 - dd1 / 100.0);
   double b2 = peak * (1.0 - dd2 / 100.0);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(!IsGridLong()) continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      double e = PositionGetDouble(POSITION_PRICE_OPEN);
      lots  += v;
      sumE  += e * v;
      full1 += MathMax(0.0, e - b1) * MoneyPerPrice(v);
      full2 += MathMax(0.0, e - b2) * MoneyPerPrice(v);
   }
   if(lots <= 0.0)
   {
      RowFull("Brak otwartych longów - po zdjęciu hedga nie ma czego stracić.", CLR_MUTED);
      RowSpacer();
      return;
   }

   double avg   = sumE / lots;
   double mpp   = MoneyPerPrice(lots);
   double used  = (avg - bid) * mpp;
   double left1 = MathMax(0.0, bid - b1) * mpp;
   double left2 = MathMax(0.0, bid - b2) * mpp;
   bool   ap1 = false, ap2 = false;
   double m1 = MarginFor(ORDER_TYPE_BUY, lots, b1, ap1);
   double m2 = MarginFor(ORDER_TYPE_BUY, lots, b2, ap2);
   double need1 = left1 + m1, need2 = left2 + m2;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY) * CapPct() / 100.0;
   double r1 = eq - need1, r2 = eq - need2;

   RowKV("Hist. dno", StringFormat(HoLbl("%s (-%.1f%%)  |  DDx1.1 %s (-%.1f%%)"), PxStr(b1), dd1, PxStr(b2), dd2), CLR_WARN);
   RowKV("  od szczytu", StringFormat("%s  (%s, %d św.)", PxStr(peak), EnumToString(g_histDDTF), g_histDDBars), CLR_HDR);
   RowKV("Longi", StringFormat("%s lota, śr. %s  |  hedge %s lota", LotStr(lots), PxStr(avg), LotStr(g_hedgeLots)));
   RowKV("Ryzyko do dna", StringFormat(HoLbl("%.2f  |  DDx1.1 %.2f %s  (wejścia -> dno)"), full1, full2, cur));
   RowKV("  zużyte", StringFormat("%.2f %s  (wejścia -> cena teraz)", used, cur), CLR_HDR);
   RowKV("  zostało", StringFormat(HoLbl("%.2f  |  DDx1.1 %.2f %s  (cena teraz -> dno)"), left1, left2, cur), CLR_WARN);
   RowKV("Depozyt na dnie", StringFormat(HoLbl("%s%.2f  |  DDx1.1 %.2f %s"), (ap1 || ap2) ? "~" : "", m1, m2, cur));
   RowKV("Potrzebna gotówka", StringFormat(HoLbl("%.2f  |  DDx1.1 %.2f %s  (zostało + depozyt)"), need1, need2, cur));
   RowKV("Equity EA", StringFormat("%.2f %s  (%.0f%% equity, z wynikiem hedga)", eq, cur, CapPct()));
   string z1 = (r1 >= 0.0) ? StringFormat("ZAPAS %.2f", r1) : StringFormat("BRAKUJE %.2f", -r1);
   string z2 = (r2 >= 0.0) ? StringFormat("ZAPAS %.2f", r2) : StringFormat("BRAKUJE %.2f", -r2);
   RowKV("Zapas", z1 + HoLbl("  |  DDx1.1 ") + z2 + " " + cur,
         (r1 >= 0.0 && r2 >= 0.0) ? CLR_GOOD : (r1 >= 0.0 || r2 >= 0.0) ? CLR_WARN : CLR_BAD);
   RowSpacer();
}

//--------------------------------------------------------------------
// Panel 3: RYNEK / HEDGE — cena wobec siatki, filtry trendu, hedge
//--------------------------------------------------------------------
void BuildPanelMarket()
{
   RowsClear();
   string cur = AccountInfoString(ACCOUNT_CURRENCY);

   RowSection("CENA WOBEC SIATKI");
   if(g_levelCount > 0 && g_peak > 0.0)
   {
      RowKV("Od szczytu", StringFormat("%+.2f%%  (%s)", (bid - g_peak) / g_peak * 100.0, PxStr(g_peak)));
      string zt = (g_zone <= 0) ? "nad poziomem 1"
                : (g_zone > g_levelCount) ? "pod ostatnim poziomem"
                : StringFormat("pod poziomem %d (%s)", g_zone, PxStr(g_lvl[g_zone]));
      RowKV("Cena", zt, (g_zone > g_levelCount) ? CLR_BAD : clrNONE);
      int nx = (g_zone + 1 < 1) ? 1 : g_zone + 1;
      if(nx <= g_levelCount)
         RowKV("Następny poziom", StringFormat("%d @ %s  (%.2f%% niżej)", nx, PxStr(g_lvl[nx]),
               (ask > 0.0) ? (ask - g_lvl[nx]) / ask * 100.0 : 0.0));
      int nPos = 0, nOrd = 0;
      for(int i = 1; i <= g_levelCount; i++) { if(g_posCnt[i] > 0) nPos++; if(g_ordTk[i] != 0) nOrd++; }
      RowKV("Poziomy z pozycją / zleceniem", StringFormat("%d / %d z %d", nPos, nOrd, g_levelCount));
   }
   else
      RowKV("Siatka", "czekam na dane", CLR_WARN);
   color ec = clrNONE;
   string et = EntryStateText(ec);
   RowKV("Nowe wejścia", et, ec);
   RowSpacer();

   RowSection("REŻIM EMA" + (EmaFilter_Use ? " (filtr wejść)" : " (informacyjnie / hedge)"));
   if(g_trendReady && g_trendMA > 0.0)
   {
      RowKV("Średnia", EmaFilterName() + " = " + PxStr(g_trendMA));
      RowKV("Odległość ceny", StringFormat("%+.2f%%", (bid - g_trendMA) / g_trendMA * 100.0));
      RowKV("Stan", TrendEMAPanelText(), g_trendUp ? CLR_GOOD : CLR_BAD);
      RowKV("Próg wejścia (średnia)", PxStr(TrendLowerLevel()) + StringFormat("  (%d/%d św.)", g_trendCntDown, TrendNeedDown()));
      RowKV(StringFormat("Próg górny (+%.2f%%)", EmaFilter_BufferPct),
            PxStr(TrendUpperLevel()) + StringFormat("  (%d/%d św.)", g_trendCntUp, TrendNeedUp()));
      if(EmaFilter_EmergencyPct > 0.0)
         RowKV(StringFormat("Próg awaryjny (-%.2f%%)", EmaFilter_EmergencyPct), PxStr(TrendEmergencyLevel()));
   }
   else
      RowKV("Średnia", "czekam na dane", CLR_WARN);
   RowSpacer();

   RowSection("SUPERTREND" + (ST_Filter_Use ? " (filtr wejść)" : ""));
   if(!ST_Filter_Use)
      RowKV("Stan", "wyłączony", CLR_MUTED);
   else if(stFilter_Dir == 0)
      RowKV("Stan", "czekam na dane", CLR_WARN);
   else
   {
      RowKV(StringFormat("ST %s %d x %.2f", EnumToString(ST_Filter_TF), ST_Filter_Period, ST_Filter_Multiplier),
            (stFilter_Dir == 1) ? "W GÓRĘ" : "W DÓŁ", (stFilter_Dir == 1) ? CLR_GOOD : CLR_BAD);
      RowKV("Linia", PxStr(stFilter_Level) + StringFormat("  (%+.2f%% od ceny)",
            (bid > 0.0) ? (stFilter_Level - bid) / bid * 100.0 : 0.0));
   }
   RowSpacer();

   RowSection("HEDGE");
   if(Hedge_Mode == HEDGE_OFF)
      RowKV("Stan", "wyłączony", CLR_MUTED);
   else
   {
      RowKV("Stan", HedgeStateText(), (g_hedgeLots > 0.0) ? C'255,150,150' : TrendIsDownNow() ? CLR_WARN : CLR_GOOD);
      RowKV("Ekspozycja long", LotStr(GridLongLots()) + " lota");
      RowKV("Wolumen hedga", LotStr(g_hedgeLots) + " lota" + ((g_hedgeLots > 0.0) ? "  @ " + PxStr(g_hedgeAvg) : ""));
      if(g_hedgeLots > 0.0)
         RowKV("Wynik hedga", StringFormat("%.2f %s", g_hedgeFloat, cur), ProfitColor(g_hedgeFloat));
      RowKV("Zdejmowanie", HedgeExitLevelText(), Hedge_AutoExit ? clrNONE : CLR_WARN);
      if(g_hedgeManualOff) RowKV("Blokada ręczna", HedgeLockText(), C'255,150,150');
      RowKV("Nowe longi", (HedgeBlocksLongs() ? "ZABLOKOWANE" : "dozwolone") + "  (" + HedgeBlockName() + ")",
            HedgeBlocksLongs() ? C'255,150,150' : CLR_GOOD);
   }
   RowSpacer();
}
//+------------------------------------------------------------------+

//===========================================================================+
//| 16. WYKRES KRZYWEJ KAPITAŁU (panel POZYCJE, port z Grid Trader)          |
//|                                                                          |
//| Kapitał EA (balans bez wyniku EA + skumulowany wynik transakcji longów   |
//| i hedga, ostatni punkt z otwartymi pozycjami) i cena instrumentu, oba    |
//| w % od początku zakresu (Całość / 2 lata / 1 rok / Od 1.01 / 6 mies.).   |
//===========================================================================+

// Wynik otwartych pozycji (kurs + swap) danego magic na symbolu EA.
double MagicFloating(long magic)
{
   double pl = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != MySymbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic)    continue;
      pl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return pl;
}

void PanelObjBitmap(string name, int x, int y, string res, int w, int h, bool back)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_BITMAP_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTED,   false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
   }
   ObjectSetString (0, name, OBJPROP_BMPFILE, 0, res);
   ObjectSetString (0, name, OBJPROP_BMPFILE, 1, res);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE,     w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE,     h);
   ObjectSetInteger(0, name, OBJPROP_XOFFSET,   0);
   ObjectSetInteger(0, name, OBJPROP_YOFFSET,   0);
   ObjectSetInteger(0, name, OBJPROP_BACK,      back);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,    8);
}

void EqDiag(string msg)
{
   if(msg == g_eqDiag) return;
   g_eqDiag = msg;
   Print(SrvTs(), "KRZYWA KAPITAŁU: ", msg);
}

//--------------------------------------------------------------------
// EqRangeName
// Cel: napis przycisku zakresu wykresu.
//--------------------------------------------------------------------
string EqRangeName(int k)
{
   switch(k)
   {
      case 1: return "2 lata";
      case 2: return "1 rok";
      case 3: return "Od 1.01";
      case 4: return "6 mies.";
   }
   return "Całość";
}

//--------------------------------------------------------------------
// EqHistoryScan
// Cel: wczytuje transakcje EA z historii konta (czas i skumulowany wynik).
// Uwagi: skan tylko wtedy, gdy zmieniła się liczba transakcji w historii
//        albo minęło 5 minut — przy częstym odświeżaniu panelu (np.
//        PanelRefreshSec = 0 w testerze) nie przeglądamy całej historii
//        za każdym razem.
//--------------------------------------------------------------------
void EqHistoryScan()
{
   if(!HistorySelect(0, TimeCurrent() + 86400)) return;
   int total = HistoryDealsTotal();
   if(total == g_eqDealsSeen && TimeCurrent() - g_eqScanAt < 300) return;
   g_eqDealsSeen = total;
   g_eqScanAt    = TimeCurrent();

   ArrayResize(g_eqDealT, 0);
   ArrayResize(g_eqDealCum, 0);
   g_eqFirst = 0;

   ulong longIds[], hedgeIds[];
   EaPositionIds(longIds, hedgeIds);

   double cum = 0.0;
   int    n   = 0;
   for(int i = 0; i < total; i++)
   {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != MySymbol)      continue;
      if(DealOwner(tk, longIds, hedgeIds) == 0)                  continue;
      long tp = HistoryDealGetInteger(tk, DEAL_TYPE);
      if(tp != DEAL_TYPE_BUY && tp != DEAL_TYPE_SELL)             continue;

      datetime t = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
      if(g_eqFirst == 0 || t < g_eqFirst) g_eqFirst = t;
      cum += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP)
           + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE);

      ArrayResize(g_eqDealT,   n + 1, 256);
      ArrayResize(g_eqDealCum, n + 1, 256);
      g_eqDealT[n]   = t;
      g_eqDealCum[n] = cum;
      n++;
   }
}

//--------------------------------------------------------------------
// EqCumAt
// Cel: wynik zrealizowany EA do chwili t włącznie (wyszukiwanie binarne).
//--------------------------------------------------------------------
double EqCumAt(datetime t)
{
   int n = ArraySize(g_eqDealT);
   if(n == 0 || t < g_eqDealT[0]) return 0.0;
   int lo = 0, hi = n - 1;
   while(lo < hi)
   {
      int mid = (lo + hi + 1) / 2;
      if(g_eqDealT[mid] <= t) lo = mid; else hi = mid - 1;
   }
   return g_eqDealCum[lo];
}

//--------------------------------------------------------------------
// EqRangeStart
// Cel: początek wybranego zakresu, nie wcześniej niż pierwsza transakcja.
//--------------------------------------------------------------------
datetime EqRangeStart()
{
   datetime now = TimeCurrent();
   datetime s   = g_eqFirst;
   switch(g_eqRange)
   {
      case 1: s = now - 730 * 86400; break;
      case 2: s = now - 365 * 86400; break;
      case 3:
      {
         MqlDateTime d;
         TimeToStruct(now, d);
         d.mon = 1; d.day = 1; d.hour = 0; d.min = 0; d.sec = 0;
         s = StructToTime(d);
         break;
      }
      case 4: s = now - 182 * 86400; break;
   }
   if(s < g_eqFirst) s = g_eqFirst;
   return s;
}

//--------------------------------------------------------------------
// EqBuildSeries
// Cel: punkty wykresu: czas, kapitał EA (waluta konta) i cena instrumentu.
// Zwraca: liczbę punktów (0 = brak danych cenowych).
// Uwagi: timeframe dobierany do długości zakresu (H1 / H4 / D1 / W1), żeby
//        punktów było najwyżej ~1500. Punkt 0 = otwarcie pierwszej świecy
//        (baza 0 %), kolejne = zamknięcia świec; ostatni punkt to chwila
//        bieżąca z wynikiem otwartych pozycji EA (siatka i hedge).
//--------------------------------------------------------------------
int EqBuildSeries(datetime &t[], double &cap[], double &px[])
{
   datetime from = EqRangeStart();
   datetime now  = TimeCurrent();
   if(from <= 0 || from >= now) return 0;

   ENUM_TIMEFRAMES tfs[4] = {PERIOD_H1, PERIOD_H4, PERIOD_D1, PERIOD_W1};
   MqlRates r[];
   int      got = 0;
   ENUM_TIMEFRAMES tf = PERIOD_D1;
   for(int k = 0; k < 4 && got <= 0; k++)
   {
      if(k < 3 && (now - from) / PeriodSeconds(tfs[k]) > 1500) continue;
      tf  = tfs[k];
      got = CopyRates(MySymbol, tf, from, now, r);
   }
   if(got <= 0) return 0;

   double bal = AccountInfoDouble(ACCOUNT_BALANCE) * CapPct() / 100.0;   // kapitał EA
   int    nd  = ArraySize(g_eqDealCum);
   double c0  = bal - ((nd > 0) ? g_eqDealCum[nd - 1] : 0.0);
   if(c0 <= 0.0) c0 = bal;   // baza ujemna (wypłaty) — skala od salda dziś
   double flt = MagicFloating(Magic) + MagicFloating(Hedge_Magic);

   int n = got + 1;
   ArrayResize(t, n);
   ArrayResize(cap, n);
   ArrayResize(px, n);

   t[0]   = r[0].time;
   cap[0] = c0 + EqCumAt(r[0].time);
   px[0]  = r[0].open;
   int ps = PeriodSeconds(tf);
   for(int k = 0; k < got; k++)
   {
      datetime tc = r[k].time + ps;
      if(tc > now || k == got - 1) tc = now;
      t[k + 1]   = tc;
      cap[k + 1] = c0 + EqCumAt(tc);
      px[k + 1]  = r[k].close;
   }
   cap[n - 1] += flt;
   return n;
}

//--------------------------------------------------------------------
// EqNiceStep
// Cel: „okrągły” krok siatki (1, 2, 2.5, 5 × 10^n) nie mniejszy niż raw.
//--------------------------------------------------------------------
double EqNiceStep(double raw)
{
   if(raw <= 0.0) return 1.0;
   double mag = MathPow(10.0, MathFloor(MathLog10(raw)));
   double f   = raw / mag;
   double nf  = (f <= 1.0) ? 1.0 : (f <= 2.0) ? 2.0 : (f <= 2.5) ? 2.5 : (f <= 5.0) ? 5.0 : 10.0;
   return nf * mag;
}

//--------------------------------------------------------------------
// EqPctStr
// Cel: opis procentowy osi i legendy (+12.5%, -3.0%, +140%).
//--------------------------------------------------------------------
string EqPctStr(double v)
{
   return StringFormat("%s%.*f%%", (v > 0.0) ? "+" : "", (MathAbs(v) < 10.0) ? 1 : 0, v);
}

//--------------------------------------------------------------------
// EqRender
// Cel: rysuje obraz wykresu w CCanvas (w × h px) i odświeża zasób.
// Zwraca: false, gdy zasobu nie da się utworzyć (panel bez wykresu).
// Uwagi: ramka obszaru wykresu to prostokąt (x0, y0)-(x1, y1); krzywe,
//        siatka i daty leżą w obszarze wewnętrznym pomniejszonym o
//        EQ_PLOT_PAD z każdej strony, więc pierwszy i ostatni punkt oraz
//        skrajne wartości nie leżą na ramce.
//--------------------------------------------------------------------
bool EqRender(int w, int h)
{
   if(w < 160 || h < 60)
   {
      EqDiag(StringFormat("panel za mały na wykres (%d x %d px).", w, h));
      return false;
   }

   if(!g_eqCanvasOK)
   {
      ResetLastError();
      g_eqCanvasOK = g_eqCanvas.Create("LTEQ" + IntegerToString(Magic), w, h, COLOR_FORMAT_XRGB_NOALPHA);
      if(!g_eqCanvasOK)
      {
         EqDiag(StringFormat("nie można utworzyć obrazu wykresu (błąd %d).", GetLastError()));
         return false;
      }
      g_eqCanvasW = w;
      g_eqCanvasH = h;
   }
   else if(w != g_eqCanvasW || h != g_eqCanvasH)
   {
      // Nowy rozmiar = nowy zasób. CCanvas::Resize zwraca true tylko dla kanwy
      // z obiektem wykresu (m_objname, CreateBitmap/CreateBitmapLabel); tu jest
      // sam zasób (Create), więc zawsze zwracał false bez kodu błędu i wykres
      // znikał do restartu EA.
      g_eqCanvas.Destroy();
      ResetLastError();
      g_eqCanvasOK = g_eqCanvas.Create("LTEQ" + IntegerToString(Magic), w, h, COLOR_FORMAT_XRGB_NOALPHA);
      if(!g_eqCanvasOK)
      {
         EqDiag(StringFormat("nie można utworzyć obrazu wykresu %d x %d px (błąd %d).", w, h, GetLastError()));
         return false;
      }
      g_eqCanvasW = w;
      g_eqCanvasH = h;
   }

   uint cBg    = ColorToARGB(PanelBgColor, 255);
   uint cLbl   = ColorToARGB(PanelLabelColor, 255);
   uint cDim   = ColorToARGB(CLR_MUTED, 255);
   uint cGrid  = ColorToARGB(C'52,61,76', 255);
   uint cZero  = ColorToARGB(C'95,105,122', 255);
   uint cFrame = ColorToARGB(C'80,90,106', 255);
   uint cCap   = ColorToARGB(EqChart_CapColor, 255);
   uint cIdx   = ColorToARGB(EqChart_IdxColor, 255);

   g_eqCanvas.Erase(cBg);
   g_eqCanvas.FontSet(PanelFontName, -PanelFontSize * 10);
   int th = g_eqCanvas.TextHeight("0");

   datetime t[];
   double   cap[], px[];
   int n = EqBuildSeries(t, cap, px);
   if(n < 2 || cap[0] <= 0.0 || px[0] <= 0.0 || t[n - 1] <= t[0])
   {
      g_eqCanvas.TextOut(w / 2, h / 2, "Brak historii cen " + MySymbol + " dla tego zakresu.",
                         cDim, TA_CENTER | TA_VCENTER);
      g_eqCanvas.Update(false);
      EqDiag(StringFormat("brak historii cen %s dla zakresu %s (punkty: %d).", MySymbol, EqRangeName(g_eqRange), n));
      return true;
   }

   //--- Zmiana % od początku zakresu i zakres osi ---------------------------
   double capB = cap[0], pxB = px[0];
   double cp[], ip[];
   ArrayResize(cp, n);
   ArrayResize(ip, n);
   double lo = 0.0, hi = 0.0;
   for(int i = 0; i < n; i++)
   {
      cp[i] = (cap[i] / capB - 1.0) * 100.0;
      ip[i] = (px[i]  / pxB  - 1.0) * 100.0;
      lo = MathMin(lo, MathMin(cp[i], ip[i]));
      hi = MathMax(hi, MathMax(cp[i], ip[i]));
   }
   if(hi - lo < 2.0) { hi += 1.0; lo -= 1.0; }
   double step = EqNiceStep((hi - lo) / 4.0);
   double gLo  = MathFloor(lo / step) * step;
   double gHi  = MathCeil(hi / step) * step;
   int    nGrid = (int)MathRound((gHi - gLo) / step);

   //--- Marginesy: szerokość opisów osi -------------------------------------
   int wPct = 0, wCap = 0, wPx = 0;
   for(int g = 0; g <= nGrid; g++)
   {
      double v = gLo + g * step;
      wPct = (int)MathMax(wPct, g_eqCanvas.TextWidth(EqPctStr(v)));
      wCap = (int)MathMax(wCap, g_eqCanvas.TextWidth(DoubleToString(capB * (1.0 + v / 100.0), 0)));
      wPx  = (int)MathMax(wPx,  g_eqCanvas.TextWidth(DoubleToString(pxB  * (1.0 + v / 100.0), digi)));
   }
   // Ramka obszaru wykresu (x0, y0)-(x1, y1) i obszar krzywych (ix0, iy0)-(ix1, iy1).
   int x0  = wPct + 8;
   int x1  = w - (wCap + wPx + 18);
   int y0  = th + 8;
   int y1  = h - th - 6;
   int ix0 = x0 + EQ_PLOT_PAD;
   int ix1 = x1 - EQ_PLOT_PAD;
   int iy0 = y0 + EQ_PLOT_PAD;
   int iy1 = y1 - EQ_PLOT_PAD;
   if(ix1 - ix0 < 60 || iy1 - iy0 < 30)
   {
      g_eqCanvas.TextOut(w / 2, h / 2, "Za mało miejsca na wykres - poszerz panel.", cDim, TA_CENTER | TA_VCENTER);
      g_eqCanvas.Update(false);
      EqDiag(StringFormat("za mało miejsca na obszar wykresu (%d x %d px).", ix1 - ix0, iy1 - iy0));
      return true;
   }

   //--- Siatka, opisy osi i ramka --------------------------------------------
   for(int g = 0; g <= nGrid; g++)
   {
      double v  = gLo + g * step;
      int    yy = (int)MathRound(iy1 - (v - gLo) / (gHi - gLo) * (iy1 - iy0));
      g_eqCanvas.LineHorizontal(x0 + 1, x1 - 1, yy, (MathAbs(v) < step * 0.01) ? cZero : cGrid);
      g_eqCanvas.TextOut(x0 - 4, yy, EqPctStr(v), cLbl, TA_RIGHT | TA_VCENTER);
      g_eqCanvas.TextOut(x1 + 6, yy, DoubleToString(capB * (1.0 + v / 100.0), 0), cCap, TA_LEFT | TA_VCENTER);
      g_eqCanvas.TextOut(x1 + 12 + wCap, yy, DoubleToString(pxB * (1.0 + v / 100.0), digi), cIdx,
                         TA_LEFT | TA_VCENTER);
   }
   g_eqCanvas.Rectangle(x0, y0, x1, y1, cFrame);

   //--- Daty na osi czasu (pod ramką, w osi krzywych) ------------------------
   double span  = (double)(t[n - 1] - t[0]);
   int    nLbl  = (int)MathMax(1, MathMin(6, (ix1 - ix0) / 95));
   for(int j = 0; j <= nLbl; j++)
   {
      datetime tt = t[0] + (datetime)(span * j / nLbl);
      int      xx = ix0 + (int)MathRound((double)(ix1 - ix0) * j / nLbl);
      uint     al = (j == 0) ? TA_LEFT : (j == nLbl) ? TA_RIGHT : TA_CENTER;
      g_eqCanvas.TextOut(xx, y1 + 3, TimeToString(tt, TIME_DATE), cDim, al | TA_TOP);
   }

   //--- Linie: najpierw instrument, kapitał EA na wierzchu ---------------------
   int px0 = 0, pyI = 0, pyC = 0;
   for(int i = 0; i < n; i++)
   {
      int xx = ix0 + (int)MathRound((double)(t[i] - t[0]) / span * (ix1 - ix0));
      int yI = (int)MathRound(iy1 - (ip[i] - gLo) / (gHi - gLo) * (iy1 - iy0));
      int yC = (int)MathRound(iy1 - (cp[i] - gLo) / (gHi - gLo) * (iy1 - iy0));
      if(i > 0)
      {
         g_eqCanvas.LineAA(px0, pyI, xx, yI, cIdx);
         g_eqCanvas.LineAA(px0, pyC, xx, yC, cCap);
         g_eqCanvas.LineAA(px0, pyC - 1, xx, yC - 1, cCap);   // kapitał grubszy (2 px)
      }
      px0 = xx; pyI = yI; pyC = yC;
   }

   //--- Legenda nad wykresem -------------------------------------------------
   string sCap = "Kapitał EA " + EqPctStr(cp[n - 1]);
   string sIdx = MySymbol + " " + EqPctStr(ip[n - 1]);
   g_eqCanvas.TextOut(x0, 2, sCap, cCap, TA_LEFT | TA_TOP);
   g_eqCanvas.TextOut(x0 + g_eqCanvas.TextWidth(sCap) + 18, 2, sIdx, cIdx, TA_LEFT | TA_TOP);
   g_eqCanvas.TextOut(w - 2, 2, "od " + TimeToString(t[0], TIME_DATE), cDim, TA_RIGHT | TA_TOP);

   g_eqCanvas.Update(false);
   EqDiag(StringFormat("narysowany, zakres %s, %d punktów, obraz %d x %d px.", EqRangeName(g_eqRange), n, w, h));
   return true;
}

//--------------------------------------------------------------------
// BuildEquityRows
// Cel: sekcja wykresu w buforze panelu POZYCJE: nagłówek z przyciskami
//      zakresu i wiersze PROW_CHART zarezerwowane na obraz.
// Uwagi: w testerze bez wizualizacji wykresu nie ma (nikt go nie zobaczy,
//        a skan historii i CopyRates spowalniałyby test).
//--------------------------------------------------------------------
void BuildEquityRows()
{
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;

   RowSectionBtn("KRZYWA KAPITAŁU", "EQ");
   if(g_eqHidden)   // ukryty przyciskiem „Ukryj”: sam nagłówek z przyciskiem „Pokaż”
   {
      RowSpacer();
      return;
   }
   EqHistoryScan();
   if(g_eqFirst == 0)
   {
      RowFull("Brak transakcji tego EA - krzywa zaczyna się od pierwszej transakcji.", CLR_MUTED);
      RowSpacer();
      return;
   }

   int rowH = PanelRowH();
   int rows = (int)MathCeil((double)MathMax(80, EqChart_HeightPx) / rowH);
   g_eqRow0 = g_rowCount;
   for(int k = 0; k < rows; k++)
      RowAdd(PROW_CHART, "", "", PanelLabelColor);
   g_eqRows = g_rowCount - g_eqRow0;   // RowAdd zatrzymuje się na PNL_MAXROWS
   if(g_eqRows <= 0) g_eqRow0 = -1;
   RowFull("Transakcje zamknięte + koszty; ostatni punkt z otwartymi pozycjami.", CLR_MUTED);
   RowSpacer();
}

//--------------------------------------------------------------------
// PanelEqButtons
// Cel: przyciski zakresu (Całość / 2 lata / 1 rok / Od 1.01 / 6 mies.) przy
//      prawej krawędzi nagłówka sekcji KRZYWA KAPITAŁU, wybrany zakres
//      podświetlony; po lewej od nich „Ukryj” / „Pokaż”.
// Uwagi: nazwy <prefiks>RB_EQ<k> i <prefiks>RB_EQH — PanelRender kasuje
//        i rysuje je od nowa (ObjectsDeleteAll(... "RB_")).
//--------------------------------------------------------------------
void PanelEqButtons(LTPanel &p, int ry)
{
   int  fs = (int)MathMax(6, PanelFontSize - 1);
   int  bh = PanelRowH();
   int  x  = p.x + p.width - PNL_PAD;
   uint tw = 0, th = 0;
   TextSetFont("Arial", -fs * 10, FW_NORMAL);
   // Przyciski zakresu tylko przy widocznym wykresie; „Ukryj” / „Pokaż” zawsze.
   for(int k = g_eqHidden ? -1 : EQ_RANGES - 1; k >= 0; k--)
   {
      string txt = EqRangeName(k);
      TextGetSize(txt, tw, th);
      int bw = (int)(tw * g_panelTextK) + 12;
      x -= bw;
      string name = p.prefix + "RB_EQ" + IntegerToString(k);
      PanelObjButton(name, x, ry - 1, bw, bh, txt);
      bool sel = (k == g_eqRange);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fs);
      ObjectSetString (0, name, OBJPROP_FONT,     "Arial");
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR,  sel ? C'70,130,180' : C'45,55,70');
      ObjectSetInteger(0, name, OBJPROP_COLOR,    sel ? clrWhite : PanelLabelColor);
      x -= 2;
   }

   string tgl = g_eqHidden ? "Pokaż" : "Ukryj";
   TextGetSize(tgl, tw, th);
   int    tbw   = (int)(tw * g_panelTextK) + 12;
   string tname = p.prefix + "RB_EQH";
   x -= g_eqHidden ? tbw : tbw + 6;
   PanelObjButton(tname, x, ry - 1, tbw, bh, tgl);
   ObjectSetInteger(0, tname, OBJPROP_FONTSIZE, fs);
   ObjectSetString (0, tname, OBJPROP_FONT,     "Arial");
   ObjectSetInteger(0, tname, OBJPROP_BGCOLOR,  C'70,130,180');
   ObjectSetInteger(0, tname, OBJPROP_COLOR,    clrWhite);
}

//--------------------------------------------------------------------
// PanelEqPlace
// Cel: kładzie obraz wykresu na wierszach PROW_CHART widocznych w oknie
//      panelu. Przy przewinięciu obraz jest przycinany (OBJPROP_YOFFSET).
// Uwagi: przy przeciąganiu panelu obraz przesuwa PanelReposition (wszystkie
//        obiekty z prefiksem panelu).
//--------------------------------------------------------------------
void PanelEqPlace(LTPanel &p, int yTop, int visible, int rowH)
{
   string nm = p.prefix + "EQ";
   int first = (int)MathMax(g_eqRow0, p.scroll);
   int last  = (int)MathMin(g_eqRow0 + g_eqRows - 1, p.scroll + visible - 1);
   int w     = p.width - 2 * PNL_PAD;
   int h     = g_eqRows * rowH;

   if(g_eqRow0 < 0 || g_eqRows <= 0 || first > last || !EqRender(w, h))
   {
      ObjectDelete(0, nm);
      return;
   }

   // Obiekt tworzony od nowa przy każdym renderze: MT5 rysuje obiekty
   // w kolejności tworzenia, więc nowy obraz zawsze leży NAD tłem panelu
   // i nad obiektami utworzonymi wcześniej (inaczej wykres mógł zostać pod
   // tłem i panel pokazywał puste miejsce). Koszt: jeden obiekt na render.
   ObjectDelete(0, nm);
   int y = yTop + (first - p.scroll) * rowH;
   PanelObjBitmap(nm, p.x + PNL_PAD, y, g_eqCanvas.ResourceName(), w, (last - first + 1) * rowH,
                  PanelTransparent);
   ObjectSetInteger(0, nm, OBJPROP_YOFFSET, (first - g_eqRow0) * rowH);
   if(ObjectFind(0, nm) < 0)
      EqDiag(StringFormat("nie można utworzyć obiektu wykresu (błąd %d).", GetLastError()));
}
