//+------------------------------------------------------------------+
//| GoldOvernight.mq5                                                |
//| Kauft XAUUSD zur Einstiegszeit (New York) und schliesst          |
//| nach N Stunden. Standard: 18:00 NY, 9 h halten, Mo-Do.           |
//| Nur fuer Backtests / Demokonto gedacht.                          |
//|                                                                  |
//| v1.10 - Aenderungen nach dem Backtest 2026:                      |
//|  - Stop-Loss ist Pflicht (x ATR(D1) oder fester Abstand)         |
//|  - SL wird automatisch auf Break-Even gezogen                    |
//|  - Lotgroesse nach Risiko in % vom Konto                         |
//|  - Notbremse: kein Trade, wenn das Risiko zu gross ist           |
//|  - Margin-Pruefung vor jeder Order                               |
//|  - Trendfilter (H4-EMA) standardmaessig an                       |
//+------------------------------------------------------------------+
#property copyright "Elias Stollberg"
#property version   "1.10"

#include <Trade\Trade.mqh>

enum ENUM_SERVER_DST
  {
   DST_NONE = 0, // Server ohne Sommerzeit
   DST_US   = 1, // Server wechselt mit US-Sommerzeit (haeufigster Fall)
   DST_EU   = 2  // Server wechselt mit EU-Sommerzeit
  };

enum ENUM_SL_MODE
  {
   SL_MODE_ATR   = 0, // Abstand = x * ATR(D1)
   SL_MODE_FIXED = 1  // Fester Abstand im Preis (30 = 30 $)
  };

input group "Zeit"
input int             InpEntryHourNY     = 18;     // Einstieg: Stunde in New-York-Zeit
input int             InpEntryWindowMin  = 15;     // Einstieg nur in den ersten X Minuten
input int             InpHoldHours       = 9;      // Haltedauer in Stunden
input bool            InpTradeMon        = true;   // Montag
input bool            InpTradeTue        = true;   // Dienstag
input bool            InpTradeWed        = true;   // Mittwoch
input bool            InpTradeThu        = true;   // Donnerstag
input bool            InpTradeFri        = false;  // Freitag (Wochenende -> aus)
input bool            InpTradeSun        = false;  // Sonntagabend
input int             InpServerUTCOffset = 2;      // Server-Offset zu UTC im WINTER
input ENUM_SERVER_DST InpServerDST       = DST_US; // Sommerzeit-Regel des Servers

input group "Stop-Loss"
input ENUM_SL_MODE InpSLMode    = SL_MODE_ATR; // Art des Stop-Loss
input double       InpSLATR     = 0.5;         // SL-Abstand in x ATR(D1) (Art ATR)
input int          InpATRPeriod = 14;          // ATR-Periode (D1)
input double       InpSLFixed   = 30.0;        // SL-Abstand im Preis, 30 = 30 $ (Art fest)

input group "Break-Even"
input bool   InpUseBE      = true; // SL automatisch auf Break-Even ziehen
input double InpBETriggerR = 0.5;  // Ausloesen bei Gewinn >= x * SL-Abstand
input double InpBEOffset   = 0.5;  // Neuer SL = Einstieg + x $ (deckt Kosten)

input group "Risiko / Position"
input double InpRiskPercent    = 1.0;  // Risiko pro Trade in % (0 = fixe Lots)
input double InpMaxRiskPercent = 5.0;  // Notbremse: kein Trade ueber x % Risiko (0 = aus)
input double InpLots           = 0.01; // Fixe Lotgroesse (nur wenn Risiko = 0)
input double InpLotsPer10k     = 0.0;  // >0: Lots je 10.000 Equity (nur wenn Risiko = 0)
input int    InpMaxSpreadPts   = 0;    // Max. Spread in Punkten, 0 = aus

input group "Filter"
input bool   InpTrendFilter = true;   // Nur kaufen, wenn H4-Close > EMA
input int    InpEMAPeriod   = 200;    // EMA-Periode (H4)
input long   InpMagic       = 260001;

CTrade   trade;
int      hATR = INVALID_HANDLE;
int      hEMA = INVALID_HANDLE;
long     g_lastEntryDay  = -1;
datetime g_lastModifyTry = 0;

//--- Hilfsfunktionen Datum ------------------------------------------
datetime MakeDate(int y, int m, int d, int h)
  {
   MqlDateTime t;
   ZeroMemory(t);
   t.year = y; t.mon = m; t.day = d; t.hour = h;
   return StructToTime(t);
  }

int DayOfWeek(datetime t)
  {
   MqlDateTime s;
   TimeToStruct(t, s);
   return s.day_of_week; // 0 = Sonntag
  }

// n-ter Sonntag eines Monats (n >= 1)
int NthSunday(int y, int m, int n)
  {
   int dow   = DayOfWeek(MakeDate(y, m, 1, 0));
   int first = 1 + (7 - dow) % 7;
   return first + 7 * (n - 1);
  }

// letzter Sonntag eines Monats mit 31 Tagen (Maerz, Oktober)
int LastSunday31(int y, int m)
  {
   int dow = DayOfWeek(MakeDate(y, m, 31, 0));
   return 31 - dow;
  }

// US-Sommerzeit: 2. So im Maerz 07:00 UTC bis 1. So im Nov 06:00 UTC
bool IsUSDST(datetime utc)
  {
   MqlDateTime s;
   TimeToStruct(utc, s);
   datetime start = MakeDate(s.year, 3, NthSunday(s.year, 3, 2), 7);
   datetime end   = MakeDate(s.year, 11, NthSunday(s.year, 11, 1), 6);
   return (utc >= start && utc < end);
  }

// EU-Sommerzeit: letzter So im Maerz 01:00 UTC bis letzter So im Okt 01:00 UTC
bool IsEUDST(datetime utc)
  {
   MqlDateTime s;
   TimeToStruct(utc, s);
   datetime start = MakeDate(s.year, 3, LastSunday31(s.year, 3), 1);
   datetime end   = MakeDate(s.year, 10, LastSunday31(s.year, 10), 1);
   return (utc >= start && utc < end);
  }

datetime ServerToUTC(datetime srv)
  {
   datetime u = srv - InpServerUTCOffset * 3600;
   bool dst = (InpServerDST == DST_US && IsUSDST(u)) ||
              (InpServerDST == DST_EU && IsEUDST(u));
   if(dst)
      u -= 3600;
   return u;
  }

datetime UTCToNY(datetime utc)
  {
   return utc - (IsUSDST(utc) ? 4 : 5) * 3600;
  }

bool DayAllowed(int dow)
  {
   switch(dow)
     {
      case 0: return InpTradeSun;
      case 1: return InpTradeMon;
      case 2: return InpTradeTue;
      case 3: return InpTradeWed;
      case 4: return InpTradeThu;
      case 5: return InpTradeFri;
     }
   return false;
  }

//--- Hilfsfunktionen Preis / Lots ------------------------------------
double TickSize()
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   return (tick > 0.0) ? tick : _Point;
  }

double NormPrice(double price)
  {
   double tick = TickSize();
   return NormalizeDouble(MathRound(price / tick) * tick, _Digits);
  }

// Mindestabstand SL <-> Kurs: Stops-Level des Brokers + 1 Tick Puffer
double MinStopDistance()
  {
   return (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point + TickSize();
  }

// Verlust in Kontowaehrung fuer 1,0 Lot, falls der SL getroffen wird
double LossPerLot(double entry, double sl)
  {
   double profit = 0.0;
   if(OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, entry, sl, profit) && profit < 0.0)
      return -profit;
   return (entry - sl) / TickSize() * SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
  }

double NormalizeLots(double lots)
  {
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   int    digits = 2;
   if(step > 0.0)
     {
      lots   = MathFloor(lots / step + 1e-9) * step;
      digits = (int)MathMax(0.0, MathCeil(-MathLog10(step) - 1e-9));
     }
   lots = MathMax(vmin, MathMin(vmax, lots));
   return NormalizeDouble(lots, digits);
  }

// Lots nach Risiko in % (Standard) oder wie bisher fix / je 10.000 Equity
double CalcLots(double lossPerLot)
  {
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double lots   = InpLots;
   if(InpRiskPercent > 0.0)
      lots = equity * InpRiskPercent / 100.0 / lossPerLot;
   else if(InpLotsPer10k > 0.0)
      lots = equity / 10000.0 * InpLotsPer10k;
   return NormalizeLots(lots);
  }

//--- Position --------------------------------------------------------
ulong FindPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return ticket;
     }
   return 0;
  }

//--- Break-Even ------------------------------------------------------
// Sobald der Gewinn >= InpBETriggerR * Anfangs-SL-Abstand ist, wird der
// SL auf Einstieg + InpBEOffset gezogen. Danach kann der Trade nicht
// mehr ins Minus laufen (ausser bei Kursluecken).
void ManageBreakEven(ulong ticket)
  {
   if(!InpUseBE || !PositionSelectByTicket(ticket))
      return;

   bool   isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);
   double half  = TickSize() / 2.0;

   if(curSL <= 0.0)
      return; // ohne SL kein Bezugswert
   if(isBuy ? (curSL >= openPx - half) : (curSL <= openPx + half))
      return; // steht schon auf Break-Even

   double price = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                        : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double r     = MathAbs(openPx - curSL);            // Anfangs-SL-Abstand = 1 R
   double gain  = isBuy ? price - openPx : openPx - price;
   if(gain < InpBETriggerR * r)
      return;

   double offset = MathMax(0.0, InpBEOffset);
   double newSL  = NormPrice(isBuy ? openPx + offset : openPx - offset);
   double newGap = isBuy ? price - newSL : newSL - price;
   double curGap = isBuy ? price - curSL : curSL - price;
   double freeze = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   if(newGap < MinStopDistance() || curGap <= freeze)
      return; // zu nah am Kurs -> beim naechsten Tick erneut pruefen

   if(TimeCurrent() - g_lastModifyTry < 5)
      return; // nach einem Fehlversuch kurz warten
   g_lastModifyTry = TimeCurrent();

   if(trade.PositionModify(ticket, newSL, curTP))
      PrintFormat("Break-Even: SL %s -> %s (Kurs %.2f im Plus)",
                  DoubleToString(curSL, _Digits), DoubleToString(newSL, _Digits), gain);
  }

//--- Events ----------------------------------------------------------
int OnInit()
  {
   if((InpSLMode == SL_MODE_ATR && InpSLATR <= 0.0) ||
      (InpSLMode == SL_MODE_FIXED && InpSLFixed <= 0.0))
     {
      Print("Fehler: Der Stop-Loss-Abstand muss groesser 0 sein.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseBE && InpBETriggerR <= 0.0)
     {
      Print("Fehler: InpBETriggerR muss groesser 0 sein.");
      return INIT_PARAMETERS_INCORRECT;
     }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);

   if(InpSLMode == SL_MODE_ATR)
     {
      hATR = iATR(_Symbol, PERIOD_D1, InpATRPeriod);
      if(hATR == INVALID_HANDLE)
         return INIT_FAILED;
     }
   if(InpTrendFilter)
     {
      hEMA = iMA(_Symbol, PERIOD_H4, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(hEMA == INVALID_HANDLE)
         return INIT_FAILED;
     }
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(hATR != INVALID_HANDLE) IndicatorRelease(hATR);
   if(hEMA != INVALID_HANDLE) IndicatorRelease(hEMA);
  }

void OnTick()
  {
   datetime srv = TimeCurrent();

   //--- 1) Offene Position: nach Haltedauer schliessen, sonst Break-Even
   ulong ticket = FindPosition();
   if(ticket != 0)
     {
      datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
      if(srv - opened >= (long)InpHoldHours * 3600)
         trade.PositionClose(ticket);
      else
         ManageBreakEven(ticket);
      return;
     }

   //--- 2) Einstiegszeit und Filter
   datetime ny = UTCToNY(ServerToUTC(srv));
   MqlDateTime n;
   TimeToStruct(ny, n);

   if(n.hour != InpEntryHourNY || n.min >= InpEntryWindowMin)
      return;
   if(!DayAllowed(n.day_of_week))
      return;

   long nyDay = (long)(ny / 86400);
   if(nyDay == g_lastEntryDay)
      return;

   if(InpMaxSpreadPts > 0 &&
      SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPts)
      return; // innerhalb des Fensters erneut versuchen

   if(InpTrendFilter)
     {
      double ema[1];
      if(CopyBuffer(hEMA, 0, 1, 1, ema) != 1)
         return;
      if(iClose(_Symbol, PERIOD_H4, 1) <= ema[0])
        {
         g_lastEntryDay = nyDay; // heute kein Trade
         return;
        }
     }

   //--- 3) Stop-Loss
   double ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double slDist = InpSLFixed;
   if(InpSLMode == SL_MODE_ATR)
     {
      double atr[1];
      if(CopyBuffer(hATR, 0, 1, 1, atr) != 1)
         return; // ATR noch nicht bereit -> naechster Tick
      slDist = InpSLATR * atr[0];
     }
   double sl = ask - slDist;
   if(bid - sl < MinStopDistance())
      sl = bid - MinStopDistance(); // Mindestabstand des Brokers
   sl = NormPrice(sl);

   //--- 4) Lots, Risiko, Margin
   double lossPerLot = LossPerLot(ask, sl);
   if(lossPerLot <= 0.0)
      return;
   double lots   = CalcLots(lossPerLot);
   double risk   = lots * lossPerLot;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskPc = (equity > 0.0) ? risk / equity * 100.0 : 100.0;
   string ccy    = AccountInfoString(ACCOUNT_CURRENCY);

   if(InpMaxRiskPercent > 0.0 && riskPc > InpMaxRiskPercent)
     {
      PrintFormat("Kein Trade: %.2f Lot mit SL %.2f entfernt riskiert %.2f %s = %.1f %% vom Konto (Notbremse %.1f %%).",
                  lots, ask - sl, risk, ccy, riskPc, InpMaxRiskPercent);
      g_lastEntryDay = nyDay; // heute nicht erneut versuchen
      return;
     }

   double margin = 0.0;
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, ask, margin) && margin > freeMargin)
     {
      PrintFormat("Kein Trade: benoetigte Margin %.2f %s, frei nur %.2f %s.", margin, ccy, freeMargin, ccy);
      g_lastEntryDay = nyDay;
      return;
     }

   //--- 5) Kaufen
   if(trade.Buy(lots, _Symbol, 0.0, sl, 0.0, "GoldOvernight"))
     {
      g_lastEntryDay = nyDay;
      string be = InpUseBE ? " | BE ab " + DoubleToString(ask + InpBETriggerR * (ask - sl), _Digits) : "";
      PrintFormat("Kauf %.2f Lot @ %s | SL %s | Risiko %.2f %s (%.1f %%)%s",
                  lots, DoubleToString(ask, _Digits), DoubleToString(sl, _Digits),
                  risk, ccy, riskPc, be);
     }
  }

//--- Optimierungskriterium: Profit-Faktor (bei < 50 Trades = 0)
double OnTester()
  {
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 50)
      return 0.0;
   return TesterStatistics(STAT_PROFIT_FACTOR);
  }
//+------------------------------------------------------------------+
