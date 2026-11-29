//+------------------------------------------------------------------+
//| GoldOvernight.mq5                                                |
//| Kauft XAUUSD um 18:00 New York (Wiedereroeffnung nach der        |
//| Tagespause) und schliesst nach 9 Stunden (03:00 NY), Mo-Do.      |
//| Nur fuer Backtests / Demokonto gedacht.                          |
//|                                                                  |
//| v2.00 - Ergebnis der Datenanalyse 2011-2026 (M1-Daten):          |
//|  - Server-Zeit: GDM laeuft auf UTC+0 ohne Sommerzeit. Mit der    |
//|    alten Einstellung (UTC+2, US) kaufte der EA erst um 20/21 Uhr |
//|    NY und verpasste die besten Stunden.                          |
//|  - Tages-Filter: nur kaufen, wenn Gold seit 03:00 NY gestiegen   |
//|    ist (positiver US-Handelstag).                                |
//|  - Trendfilter standardmaessig aus (hat im Test geschadet).      |
//|  - Stop-Loss 1 x ATR(D1) als Notbremse, Break-Even optional.     |
//|  - Spread-Grenze in $, Zeit-Pruefung im Live-Betrieb.            |
//|                                                                  |
//| v3.00 - Smart Money Concepts als zuschaltbare Filter:            |
//|  - Marktstruktur (BOS/CHoCH) nach der Leg-Logik aus              |
//|    "Smart Money Concepts [LuxAlgo]"                              |
//|  - Liquidity Sweeps nach "Liquidity Sweeps [LuxAlgo]"            |
//|    (Modus "Only Wicks")                                          |
//|  Test 2011-2026: SMC als Einstiegssignal hat keinen Vorteil,     |
//|  die Struktur als Zusatzfilter senkt den Drawdown.               |
//|                                                                  |
//| v3.20 - Einstieg nur bis 30 Min. nach 18:00 NY. Bei GDM (Oeffnung |
//|  23:05 UTC = Sommer 19:05 NY) waren die spaeten Sommer-Einstiege |
//|  ueber 16 Jahre im Minus (PF 0,92), Winter im Plus (PF 1,32).    |
//|                                                                  |
//| v3.10 - Einstiegsfenster 75 Minuten: kauft beim ersten Kurs nach |
//|  der Wiedereroeffnung, auch wenn der Broker spaeter oeffnet      |
//|  (GDM: 23:05 UTC = im Sommer 19:05 NY). Journal meldet, warum    |
//|  an einem Tag kein Trade kam.                                    |
//|                                                                  |
//| Lizenz: Die SMC- und Sweep-Logik ist eine Adaption von Skripten  |
//| von LuxAlgo (https://www.luxalgo.com), lizenziert unter          |
//| CC BY-NC-SA 4.0 (creativecommons.org/licenses/by-nc-sa/4.0/).    |
//| Diese Datei steht deshalb ebenfalls unter CC BY-NC-SA 4.0:       |
//| nur nicht-kommerzielle Nutzung, Namensnennung, Weitergabe unter  |
//| gleichen Bedingungen.                                            |
//+------------------------------------------------------------------+
#property copyright "Elias Stollberg; SMC-/Sweep-Logik (c) LuxAlgo, CC BY-NC-SA 4.0"
#property version   "3.20"

#include <Trade\Trade.mqh>

enum ENUM_SERVER_DST
  {
   DST_NONE = 0, // Keine Sommerzeit (z.B. GDM, UTC+0)
   DST_US   = 1, // Wechselt mit US-Sommerzeit
   DST_EU   = 2  // Wechselt mit EU-Sommerzeit
  };

enum ENUM_SL_MODE
  {
   SL_MODE_ATR   = 0, // Abstand = x * ATR(D1)
   SL_MODE_FIXED = 1  // Fester Abstand im Preis (30 = 30 $)
  };

input group "Zeit"
input int             InpEntryHourNY    = 18;       // Einstieg: Stunde in New-York-Zeit
input int             InpMaxDelayMin    = 30;       // Einstieg nur bis x Min. nach 18:00 NY (spaetere Oeffnung war im Test Verlust)
input int             InpHoldHours      = 9;        // Haltedauer in Stunden
input bool            InpTradeMon       = true;     // Montag
input bool            InpTradeTue       = true;     // Dienstag
input bool            InpTradeWed       = true;     // Mittwoch
input bool            InpTradeThu       = true;     // Donnerstag
input bool            InpTradeFri       = false;    // Freitag (Wochenende -> aus)
input bool            InpTradeSun       = false;    // Sonntagabend (Wochenoeffnung, im Test schlecht)
input int             InpGMTOffset      = 0;        // Server: UTC-Offset im Winter (GDM = 0)
input ENUM_SERVER_DST InpDSTRule        = DST_NONE; // Server: Sommerzeit-Regel (GDM = keine)

input group "Tages-Filter"
input bool   InpDayFilter  = true; // Nur kaufen, wenn Gold seit Tagesbeginn gestiegen ist
input int    InpDayStartNY = 3;    // Tagesbeginn (Stunde NY), 3 = London-Eroeffnung
input double InpDayMinATR  = 0.0;  // Mindest-Anstieg in x ATR(D1), 0 = jeder Anstieg

input group "Smart Money Concepts (LuxAlgo-Logik)"
input bool            InpSMCFilter   = false;     // Nur kaufen, wenn Marktstruktur bullisch (BOS/CHoCH) - sicherer, etwas weniger Gewinn
input ENUM_TIMEFRAMES InpSMCTF       = PERIOD_H1; // Zeitrahmen fuer Struktur und Sweeps
input int             InpSMCSize     = 5;         // Interne Struktur-Laenge (LuxAlgo: 5)
input bool            InpSweepFilter = false;     // Nur kaufen nach bullischem Liquidity Sweep seit Tagesbeginn (im Test schlechter)
input int             InpSweepLen    = 5;         // Swing-Laenge fuer Sweeps (LuxAlgo: 5)
input int             InpSMCBars     = 500;       // Anzahl Kerzen fuer die Berechnung

input group "Stop-Loss"
input ENUM_SL_MODE InpSLMode    = SL_MODE_ATR; // Art des Stop-Loss
input double       InpSLxATR    = 1.0;         // SL-Abstand in x ATR(D1) (Art ATR)
input int          InpATRPeriod = 14;          // ATR-Periode (D1)
input double       InpSLFixed   = 30.0;        // SL-Abstand im Preis, 30 = 30 $ (Art fest)

input group "Break-Even"
input bool   InpUseBE      = true; // SL automatisch auf Break-Even ziehen
input double InpBETriggerR = 0.5;  // Ausloesen bei Gewinn >= x * SL-Abstand
input double InpBEOffset   = 0.5;  // Neuer SL = Einstieg + x $ (deckt Kosten)

input group "Risiko / Position"
input double InpRiskPercent  = 1.0;  // Risiko pro Trade in % (0 = fixe Lots)
input double InpMaxRiskPct   = 2.0;  // Notbremse: kein Trade ueber x % Risiko (0 = aus)
input double InpLots         = 0.01; // Fixe Lotgroesse (nur wenn Risiko = 0)
input double InpLotsPer10k   = 0.0;  // >0: Lots je 10.000 Equity (nur wenn Risiko = 0)
input double InpMaxSpreadUSD = 0.60; // Max. Spread in $ beim Einstieg (0 = aus)

input group "Filter"
input bool   InpTrendH4   = false;  // Nur kaufen, wenn H4-Close > EMA (im Test schaedlich)
input int    InpEMAPeriod = 200;    // EMA-Periode (H4)
input long   InpMagic     = 260001;

CTrade   trade;
int      hATR = INVALID_HANDLE;
int      hEMA = INVALID_HANDLE;
long     g_lastEntryDay  = -1;
long     g_missedDay     = -1;   // Tag, fuer den "Fenster verpasst" schon gemeldet wurde
long     g_spreadDay     = -1;   // Tag, an dem der Spread im Fenster zu hoch war
long     g_tickDay       = -1;   // Tag, an dem im Einstiegsfenster ein Kurs kam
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
   datetime u = srv - InpGMTOffset * 3600;
   bool dst = (InpDSTRule == DST_US && IsUSDST(u)) ||
              (InpDSTRule == DST_EU && IsEUDST(u));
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

// Lots nach Risiko in % (Standard) oder fix / je 10.000 Equity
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

//--- Smart Money Concepts --------------------------------------------
// Interne Marktstruktur nach der Leg-Logik aus "Smart Money Concepts [LuxAlgo]":
// Ein Pivot-Hoch (-Tief) entsteht, wenn die Kerze vor 'size' Bars hoeher (tiefer)
// ist als alle 'size' Kerzen danach. BOS/CHoCH, sobald der Schlusskurs das letzte
// Pivot-Level kreuzt. Rueckgabe: +1 bullisch, -1 baerisch, 0 unbekannt.
int StructureBias(ENUM_TIMEFRAMES tf, int size, int count)
  {
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 1, count, r);   // nur geschlossene Kerzen, aelteste zuerst
   if(got <= size + 1)
      return 0;

   int    leg = 0, bias = 0;
   double hiLvl = 0.0, loLvl = 0.0;
   bool   hiX = true, loX = true;                    // true = Level schon gekreuzt/ungueltig

   for(int t = 0; t < got; t++)
     {
      if(t >= size)
        {
         double hMax = r[t - size + 1].high;
         double lMin = r[t - size + 1].low;
         for(int k = t - size + 2; k <= t; k++)
           {
            hMax = MathMax(hMax, r[k].high);
            lMin = MathMin(lMin, r[k].low);
           }
         int prev = leg;
         if(r[t - size].high > hMax)
            leg = 0;                                 // neues baerisches Leg -> Pivot-Hoch
         else if(r[t - size].low < lMin)
            leg = 1;                                 // neues bullisches Leg -> Pivot-Tief
         if(leg != prev)
           {
            if(leg == 1) { loLvl = r[t - size].low;  loX = false; }
            else         { hiLvl = r[t - size].high; hiX = false; }
           }
        }
      if(t > 0 && !hiX && r[t].close > hiLvl && r[t - 1].close <= hiLvl)
        {
         bias = 1;                                   // bullischer BOS / CHoCH
         hiX  = true;
        }
      if(t > 0 && !loX && r[t].close < loLvl && r[t - 1].close >= loLvl)
        {
         bias = -1;                                  // baerischer BOS / CHoCH
         loX  = true;
        }
     }
   return bias;
  }

// Liquidity Sweep nach "Liquidity Sweeps [LuxAlgo]", Modus "Only Wicks":
// Docht unter ein noch unberuehrtes Pivot-Tief, Schlusskurs wieder darueber.
// true, wenn seit 'since' (Serverzeit) mindestens ein bullischer Sweep stattfand.
bool BullishSweepSince(ENUM_TIMEFRAMES tf, int len, datetime since, int count)
  {
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 1, count, r);
   if(got <= 2 * len + 1)
      return false;

   double pPrice[];
   bool   pWick[];
   bool   pAlive[];
   ArrayResize(pPrice, got);
   ArrayResize(pWick, got);
   ArrayResize(pAlive, got);
   int  np    = 0;
   bool found = false;

   for(int t = 0; t < got; t++)
     {
      // Pivot-Tief bestaetigen (len Kerzen links und rechts hoeher)
      int p = t - len;
      if(p - len >= 0)
        {
         bool isPivot = true;
         for(int k = p - len; k <= t; k++)
            if(k != p && r[k].low <= r[p].low)
              {
               isPivot = false;
               break;
              }
         if(isPivot)
           {
            pPrice[np] = r[p].low;
            pWick[np]  = false;
            pAlive[np] = true;
            np++;
           }
        }
      for(int i = 0; i < np; i++)
        {
         if(!pAlive[i])
            continue;
         if(r[t].close < pPrice[i])
           {
            pAlive[i] = false;                       // Level gebrochen -> keine Liquiditaet mehr
            continue;
           }
         if(!pWick[i] && r[t].low < pPrice[i] && r[t].close > pPrice[i])
           {
            pWick[i] = true;                         // Sweep: nur Docht, Schluss darueber
            if(r[t].time >= since)
               found = true;
           }
        }
     }
   return found;
  }

//--- Break-Even ------------------------------------------------------
// Sobald der Gewinn >= InpBETriggerR * Anfangs-SL-Abstand ist, wird der
// SL auf Einstieg + InpBEOffset gezogen.
void ManageBreakEven(ulong ticket)
  {
   if(!InpUseBE || !PositionSelectByTicket(ticket))
      return;

   bool   isBuy  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL  = PositionGetDouble(POSITION_SL);
   double curTP  = PositionGetDouble(POSITION_TP);
   double half   = TickSize() / 2.0;

   if(curSL <= 0.0)
      return; // ohne SL kein Bezugswert
   if(isBuy ? (curSL >= openPx - half) : (curSL <= openPx + half))
      return; // steht schon auf Break-Even

   double price = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                        : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double r     = MathAbs(openPx - curSL);          // Anfangs-SL-Abstand = 1 R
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
   if((InpSLMode == SL_MODE_ATR && InpSLxATR <= 0.0) ||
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
   if((InpDayFilter || InpSweepFilter) && (InpDayStartNY < 0 || InpDayStartNY >= InpEntryHourNY))
     {
      Print("Fehler: InpDayStartNY muss zwischen 0 und der Einstiegsstunde liegen.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if((InpSMCFilter || InpSweepFilter) &&
      (InpSMCSize < 1 || InpSweepLen < 1 || InpSMCBars < 50))
     {
      Print("Fehler: SMC-Einstellungen ungueltig (Laengen >= 1, Kerzen >= 50).");
      return INIT_PARAMETERS_INCORRECT;
     }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);

   hATR = iATR(_Symbol, PERIOD_D1, InpATRPeriod);
   if(hATR == INVALID_HANDLE)
      return INIT_FAILED;
   if(InpTrendH4)
     {
      hEMA = iMA(_Symbol, PERIOD_H4, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(hEMA == INVALID_HANDLE)
         return INIT_FAILED;
     }

   //--- Zeit-Pruefung: welche New-York-Zeit berechnet der EA?
   datetime now = MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeTradeServer();
   PrintFormat("Zeit-Check: Serverzeit %s = New York %s (Einstellung UTC%+d, %s)",
               TimeToString(now, TIME_DATE | TIME_MINUTES),
               TimeToString(UTCToNY(ServerToUTC(now)), TIME_DATE | TIME_MINUTES),
               InpGMTOffset, EnumToString(InpDSTRule));
   if(!MQLInfoInteger(MQL_TESTER))
     {
      double real = (double)(now - TimeGMT()) / 3600.0;
      double cfg  = (double)(now - ServerToUTC(now)) / 3600.0;
      if(MathAbs(real - cfg) > 0.5)
         PrintFormat("WARNUNG: Server-Zeit falsch eingestellt! Broker ist UTC%+.1f, eingestellt ist UTC%+.1f. Bitte InpGMTOffset / InpDSTRule anpassen.",
                     real, cfg);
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

   //--- 2) Einstiegszeit (New York)
   datetime ny = UTCToNY(ServerToUTC(srv));
   MqlDateTime n;
   TimeToStruct(ny, n);

   int  minsAfter = (n.hour - InpEntryHourNY) * 60 + n.min;   // Minuten seit Einstiegszeit
   long nyDay     = (long)(ny / 86400);

   // Fenster vorbei, ohne dass gekauft oder bewusst ausgelassen wurde -> einmal melden
   if(minsAfter >= InpMaxDelayMin && nyDay != g_lastEntryDay && nyDay != g_missedDay &&
      DayAllowed(n.day_of_week))
     {
      if(g_spreadDay == nyDay)
         PrintFormat("Kein Trade heute: in den ersten %d Min. nach %02d:00 NY war der Spread immer zu hoch.",
                     InpMaxDelayMin, InpEntryHourNY);
      else if(g_tickDay != nyDay)
         PrintFormat("Kein Trade heute: Broker hat in den ersten %d Min. nach %02d:00 NY keinen Kurs geliefert (oeffnet spaeter, z.B. GDM im Sommer um 19:05 NY). Spaete Einstiege waren im 16-Jahres-Test Verlust.",
                     InpMaxDelayMin, InpEntryHourNY);
      g_missedDay = nyDay;
     }

   if(minsAfter < 0 || minsAfter >= InpMaxDelayMin)
      return;
   if(!DayAllowed(n.day_of_week))
      return;
   if(nyDay == g_lastEntryDay)
      return;
   g_tickDay = nyDay;   // im Einstiegsfenster kam ein Kurs

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(InpMaxSpreadUSD > 0.0 && ask - bid > InpMaxSpreadUSD)
     {
      g_spreadDay = nyDay;
      return; // Spread zu hoch -> innerhalb des Fensters erneut versuchen
     }

   double atr[1];
   if(CopyBuffer(hATR, 0, 1, 1, atr) != 1 || atr[0] <= 0.0)
      return; // ATR noch nicht bereit -> naechster Tick

   //--- 3) Tages-Filter: Gold muss seit Tagesbeginn (03:00 NY) gestiegen sein
   datetime srvStart = srv - ((n.hour - InpDayStartNY) * 3600 + n.min * 60 + n.sec);
   if(InpDayFilter)
     {
      int sh = iBarShift(_Symbol, PERIOD_M1, srvStart, false);
      if(sh < 0)
         return; // M1-Historie noch nicht geladen
      double dayMove = bid - iOpen(_Symbol, PERIOD_M1, sh);
      if(dayMove <= InpDayMinATR * atr[0])
        {
         PrintFormat("Kein Trade heute: Gold seit %02d:00 NY %+.2f $ (Filter verlangt mehr als %+.2f $).",
                     InpDayStartNY, dayMove, InpDayMinATR * atr[0]);
         g_lastEntryDay = nyDay;
         return;
        }
     }

   //--- 4) Smart Money Concepts (optional)
   if(InpSMCFilter)
     {
      int bias = StructureBias(InpSMCTF, InpSMCSize, InpSMCBars);
      if(bias != 1)
        {
         PrintFormat("Kein Trade heute: Marktstruktur %s ist %s.", EnumToString(InpSMCTF),
                     bias == -1 ? "baerisch" : "unklar");
         g_lastEntryDay = nyDay;
         return;
        }
     }
   if(InpSweepFilter && !BullishSweepSince(InpSMCTF, InpSweepLen, srvStart, InpSMCBars))
     {
      PrintFormat("Kein Trade heute: kein bullischer Liquidity Sweep seit %02d:00 NY.", InpDayStartNY);
      g_lastEntryDay = nyDay;
      return;
     }

   //--- 5) Optionaler H4-Trendfilter
   if(InpTrendH4)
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

   //--- 6) Stop-Loss
   double slDist = (InpSLMode == SL_MODE_ATR) ? InpSLxATR * atr[0] : InpSLFixed;
   double sl     = ask - slDist;
   if(bid - sl < MinStopDistance())
      sl = bid - MinStopDistance(); // Mindestabstand des Brokers
   sl = NormPrice(sl);

   //--- 7) Lots, Risiko, Margin
   double lossPerLot = LossPerLot(ask, sl);
   if(lossPerLot <= 0.0)
      return;
   double lots   = CalcLots(lossPerLot);
   double risk   = lots * lossPerLot;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskPc = (equity > 0.0) ? risk / equity * 100.0 : 100.0;
   string ccy    = AccountInfoString(ACCOUNT_CURRENCY);

   if(InpMaxRiskPct > 0.0 && riskPc > InpMaxRiskPct)
     {
      PrintFormat("Kein Trade: %.2f Lot mit SL %.2f entfernt riskiert %.2f %s = %.1f %% vom Konto (Notbremse %.1f %%).",
                  lots, ask - sl, risk, ccy, riskPc, InpMaxRiskPct);
      g_lastEntryDay = nyDay; // heute nicht erneut versuchen
      return;
     }

   double margin     = 0.0;
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, ask, margin) && margin > freeMargin)
     {
      PrintFormat("Kein Trade: benoetigte Margin %.2f %s, frei nur %.2f %s.", margin, ccy, freeMargin, ccy);
      g_lastEntryDay = nyDay;
      return;
     }

   //--- 8) Kaufen
   if(trade.Buy(lots, _Symbol, 0.0, sl, 0.0, "GoldOvernight"))
     {
      g_lastEntryDay = nyDay;
      string be = InpUseBE ? " | BE ab " + DoubleToString(ask + InpBETriggerR * (ask - sl), _Digits) : "";
      PrintFormat("Kauf %.2f Lot @ %s (NY %s) | SL %s | Risiko %.2f %s (%.1f %%)%s",
                  lots, DoubleToString(ask, _Digits), TimeToString(ny, TIME_MINUTES),
                  DoubleToString(sl, _Digits), risk, ccy, riskPc, be);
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
