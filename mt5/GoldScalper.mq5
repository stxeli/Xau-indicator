//+------------------------------------------------------------------+
//| GoldScalper.mq5                                                  |
//| Kurzer Long-Scalp auf XAUUSD direkt nach der Wiedereroeffnung    |
//| um 18:00 New York (Mo-Do). Ziel und Stop je 1 x ATR(H1),         |
//| Ausstieg spaetestens nach 3 Stunden. ca. 3-4 Trades pro Woche.   |
//| NUR FUER DEMOKONTO / TESTS GEDACHT.                              |
//| v1.20: Einstieg nur bis 30 Min. nach 18:00 NY. Bei Brokern, die  |
//|  spaeter oeffnen (GDM im Sommer 19:05 NY), waren die spaeten     |
//|  Einstiege ueber 16 Jahre klar im Verlust (PF 0,81).             |
//| v1.10: Bestaetigung standardmaessig aus (mehr Trades, im Test    |
//|  nicht schlechter), Einstiegsfenster 3 h (Broker, die im Sommer  |
//|  spaeter oeffnen), Spread-Grenze 1,00 $.                         |
//|                                                                  |
//| Test 2011-2026 (M1-Daten, Spread + 0,10 $ Kosten), Standard v1.10:|
//|  ca. 3,7 Trades/Woche. Broker mit NY-Serverzeit: Profitfaktor    |
//|  1,05, 7 von 16 Jahren im Plus, 2023-2025 klar im Plus.          |
//|  GDM (Oeffnung 23:05 UTC, Swap): Profitfaktor 0,88 ueber 16      |
//|  Jahre, aber Feb-Nov 2026 ca. +380 $ bei 0,01 Lot. Kein Money-   |
//|  Glitch: langfristig hoechstens leicht positiv.                  |
//|                                                                  |
//| Lizenz: Die optionalen SMC- und Sweep-Filter sind eine Adaption  |
//| von Skripten von LuxAlgo (https://www.luxalgo.com), lizenziert   |
//| unter CC BY-NC-SA 4.0 (creativecommons.org/licenses/by-nc-sa/4.0)|
//| Diese Datei steht deshalb ebenfalls unter CC BY-NC-SA 4.0:       |
//| nur nicht-kommerzielle Nutzung, Namensnennung, Weitergabe unter  |
//| gleichen Bedingungen.                                            |
//+------------------------------------------------------------------+
#property copyright "Elias Stollberg; SMC-/Sweep-Logik (c) LuxAlgo, CC BY-NC-SA 4.0"
#property version   "1.20"

#include <Trade\Trade.mqh>

enum ENUM_SERVER_DST
  {
   DST_NONE = 0, // Keine Sommerzeit (z.B. GDM, UTC+0)
   DST_US   = 1, // Wechselt mit US-Sommerzeit
   DST_EU   = 2  // Wechselt mit EU-Sommerzeit
  };

input group "Zeit"
input int             InpEntryHourNY = 18;       // Einstieg: Stunde in New-York-Zeit (Wiedereroeffnung)
input int             InpMaxDelayMin = 30;       // Einstieg nur bis x Min. nach 18:00 NY (spaetere Oeffnung war im Test Verlust)
input int             InpHoldMin     = 180;      // Max. Haltedauer in Minuten
input bool            InpTradeMon    = true;     // Montag
input bool            InpTradeTue    = true;     // Dienstag
input bool            InpTradeWed    = true;     // Mittwoch
input bool            InpTradeThu    = true;     // Donnerstag
input bool            InpTradeFri    = false;    // Freitag (Wochenende -> aus)
input bool            InpTradeSun    = false;    // Sonntagabend (Wochenoeffnung, im Test schlecht)
input int             InpGMTOffset   = 0;        // Server: UTC-Offset im Winter (GDM = 0)
input ENUM_SERVER_DST InpDSTRule     = DST_NONE; // Server: Sommerzeit-Regel (GDM = keine)

input group "Bestaetigung"
input bool   InpConfirm    = false; // Bestaetigung: nur wenn der US-Tag nicht stark gefallen ist (im Test ohne besser)
input int    InpDayStartNY = 3;    // Tagesbeginn (Stunde NY)
input double InpDayMinATR  = -0.3; // Mindest-Tagesbewegung in x ATR(D1) (-0.3 = weich, 0 = muss gestiegen sein)

input group "Smart Money Concepts (LuxAlgo-Logik)"
input bool            InpSMCFilter   = false;     // Nur wenn Marktstruktur bullisch (BOS/CHoCH)
input ENUM_TIMEFRAMES InpSMCTF       = PERIOD_H1; // Zeitrahmen fuer Struktur und Sweeps
input int             InpSMCSize     = 5;         // Interne Struktur-Laenge (LuxAlgo: 5)
input bool            InpSweepFilter = false;     // Nur nach bullischem Liquidity Sweep seit Tagesbeginn
input int             InpSweepLen    = 5;         // Swing-Laenge fuer Sweeps (LuxAlgo: 5)
input int             InpSMCBars     = 500;       // Anzahl Kerzen fuer die Berechnung

input group "Ziel und Stop"
input double InpSLxATRH1  = 1.0; // Stop-Loss in x ATR(H1)
input double InpTPxATRH1  = 1.0; // Take-Profit in x ATR(H1)
input int    InpATRPeriod = 14;  // ATR-Periode

input group "Break-Even"
input bool   InpUseBE      = false; // SL automatisch auf Break-Even ziehen (im Test nicht verwendet)
input double InpBETriggerR = 0.5;   // Ausloesen bei Gewinn >= x * SL-Abstand
input double InpBEOffset   = 0.3;   // Neuer SL = Einstieg + x $

input group "Risiko / Position"
input double InpRiskPercent  = 1.0;  // Risiko pro Trade in % (0 = fixe Lots)
input double InpMaxRiskPct   = 2.0;  // Notbremse: kein Trade ueber x % Risiko (0 = aus)
input double InpLots         = 0.01; // Fixe Lotgroesse (nur wenn Risiko = 0)
input double InpLotsPer10k   = 0.0;  // >0: Lots je 10.000 Equity (nur wenn Risiko = 0)
input double InpSpreadLimit  = 1.00; // Max. Spread in $ beim Einstieg (0 = aus)
input long   InpMagic        = 260002; // Magic-Nummer (anders als GoldOvernight)

CTrade   trade;
int      hATRH1 = INVALID_HANDLE;
int      hATRD1 = INVALID_HANDLE;
long     g_lastEntryDay  = -1;
long     g_missedDay     = -1;
long     g_spreadDay     = -1;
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

int NthSunday(int y, int m, int n)
  {
   int dow   = DayOfWeek(MakeDate(y, m, 1, 0));
   int first = 1 + (7 - dow) % 7;
   return first + 7 * (n - 1);
  }

int LastSunday31(int y, int m)
  {
   int dow = DayOfWeek(MakeDate(y, m, 31, 0));
   return 31 - dow;
  }

bool IsUSDST(datetime utc)
  {
   MqlDateTime s;
   TimeToStruct(utc, s);
   datetime start = MakeDate(s.year, 3, NthSunday(s.year, 3, 2), 7);
   datetime end   = MakeDate(s.year, 11, NthSunday(s.year, 11, 1), 6);
   return (utc >= start && utc < end);
  }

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

double MinStopDistance()
  {
   return (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point + TickSize();
  }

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

//--- Smart Money Concepts (Adaption LuxAlgo, CC BY-NC-SA 4.0) -------
// Interne Marktstruktur nach der Leg-Logik aus "Smart Money Concepts [LuxAlgo]".
// Rueckgabe: +1 bullisch, -1 baerisch, 0 unbekannt.
int StructureBias(ENUM_TIMEFRAMES tf, int size, int count)
  {
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 1, count, r);
   if(got <= size + 1)
      return 0;

   int    leg = 0, bias = 0;
   double hiLvl = 0.0, loLvl = 0.0;
   bool   hiX = true, loX = true;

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
            leg = 0;
         else if(r[t - size].low < lMin)
            leg = 1;
         if(leg != prev)
           {
            if(leg == 1) { loLvl = r[t - size].low;  loX = false; }
            else         { hiLvl = r[t - size].high; hiX = false; }
           }
        }
      if(t > 0 && !hiX && r[t].close > hiLvl && r[t - 1].close <= hiLvl)
        {
         bias = 1;
         hiX  = true;
        }
      if(t > 0 && !loX && r[t].close < loLvl && r[t - 1].close >= loLvl)
        {
         bias = -1;
         loX  = true;
        }
     }
   return bias;
  }

// Liquidity Sweep nach "Liquidity Sweeps [LuxAlgo]", Modus "Only Wicks".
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
            pAlive[i] = false;
            continue;
           }
         if(!pWick[i] && r[t].low < pPrice[i] && r[t].close > pPrice[i])
           {
            pWick[i] = true;
            if(r[t].time >= since)
               found = true;
           }
        }
     }
   return found;
  }

//--- Break-Even ------------------------------------------------------
void ManageBreakEven(ulong ticket)
  {
   if(!InpUseBE || !PositionSelectByTicket(ticket))
      return;

   double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL  = PositionGetDouble(POSITION_SL);
   double curTP  = PositionGetDouble(POSITION_TP);
   if(curSL <= 0.0 || curSL >= openPx - TickSize() / 2.0)
      return; // kein SL oder schon auf Break-Even

   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double r     = openPx - curSL;
   double gain  = bid - openPx;
   if(gain < InpBETriggerR * r)
      return;

   double newSL = NormPrice(openPx + MathMax(0.0, InpBEOffset));
   double freeze = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   if(bid - newSL < MinStopDistance() || bid - curSL <= freeze)
      return;
   if(TimeCurrent() - g_lastModifyTry < 5)
      return;
   g_lastModifyTry = TimeCurrent();

   if(trade.PositionModify(ticket, newSL, curTP))
      PrintFormat("Break-Even: SL %s -> %s", DoubleToString(curSL, _Digits), DoubleToString(newSL, _Digits));
  }

//--- Events ----------------------------------------------------------
int OnInit()
  {
   if(InpSLxATRH1 <= 0.0 || InpTPxATRH1 <= 0.0 || InpHoldMin <= 0)
     {
      Print("Fehler: Stop, Ziel und Haltedauer muessen groesser 0 sein.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if((InpConfirm || InpSweepFilter) && (InpDayStartNY < 0 || InpDayStartNY >= InpEntryHourNY))
     {
      Print("Fehler: InpDayStartNY muss zwischen 0 und der Einstiegsstunde liegen.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if((InpSMCFilter || InpSweepFilter) && (InpSMCSize < 1 || InpSweepLen < 1 || InpSMCBars < 50))
     {
      Print("Fehler: SMC-Einstellungen ungueltig (Laengen >= 1, Kerzen >= 50).");
      return INIT_PARAMETERS_INCORRECT;
     }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);

   hATRH1 = iATR(_Symbol, PERIOD_H1, InpATRPeriod);
   hATRD1 = iATR(_Symbol, PERIOD_D1, InpATRPeriod);
   if(hATRH1 == INVALID_HANDLE || hATRD1 == INVALID_HANDLE)
      return INIT_FAILED;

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
   if(hATRH1 != INVALID_HANDLE) IndicatorRelease(hATRH1);
   if(hATRD1 != INVALID_HANDLE) IndicatorRelease(hATRD1);
  }

void OnTick()
  {
   datetime srv = TimeCurrent();

   //--- 1) Offene Position: nach max. Haltedauer schliessen, sonst Break-Even
   ulong ticket = FindPosition();
   if(ticket != 0)
     {
      datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
      if(srv - opened >= (long)InpHoldMin * 60)
         trade.PositionClose(ticket);
      else
         ManageBreakEven(ticket);
      return;
     }

   //--- 2) Einstiegszeit (New York)
   datetime ny = UTCToNY(ServerToUTC(srv));
   MqlDateTime n;
   TimeToStruct(ny, n);

   int  minsAfter = (n.hour - InpEntryHourNY) * 60 + n.min;
   long nyDay     = (long)(ny / 86400);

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
   if(InpSpreadLimit > 0.0 && ask - bid > InpSpreadLimit)
     {
      g_spreadDay = nyDay;
      return;
     }

   double atrH1[1];
   double atrD1[1];
   if(CopyBuffer(hATRH1, 0, 1, 1, atrH1) != 1 || atrH1[0] <= 0.0 ||
      CopyBuffer(hATRD1, 0, 1, 1, atrD1) != 1 || atrD1[0] <= 0.0)
      return; // ATR noch nicht bereit

   //--- 3) Bestaetigung: US-Tag nicht stark gefallen
   datetime srvStart = srv - ((n.hour - InpDayStartNY) * 3600 + n.min * 60 + n.sec);
   if(InpConfirm)
     {
      int sh = iBarShift(_Symbol, PERIOD_M1, srvStart, false);
      if(sh < 0)
         return;
      double dayMove = bid - iOpen(_Symbol, PERIOD_M1, sh);
      if(dayMove <= InpDayMinATR * atrD1[0])
        {
         PrintFormat("Kein Trade heute: Gold seit %02d:00 NY %+.2f $ (Bestaetigung verlangt mehr als %+.2f $).",
                     InpDayStartNY, dayMove, InpDayMinATR * atrD1[0]);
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

   //--- 5) Stop-Loss und Take-Profit (ATR H1)
   double sl = ask - InpSLxATRH1 * atrH1[0];
   double tp = ask + InpTPxATRH1 * atrH1[0];
   if(bid - sl < MinStopDistance())
      sl = bid - MinStopDistance();
   if(tp - bid < MinStopDistance())
      tp = bid + MinStopDistance();
   sl = NormPrice(sl);
   tp = NormPrice(tp);

   //--- 6) Lots, Risiko, Margin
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
      PrintFormat("Kein Trade: %.2f Lot riskiert %.2f %s = %.1f %% vom Konto (Notbremse %.1f %%).",
                  lots, risk, ccy, riskPc, InpMaxRiskPct);
      g_lastEntryDay = nyDay;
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

   //--- 7) Kaufen
   if(trade.Buy(lots, _Symbol, 0.0, sl, tp, "GoldScalper"))
     {
      g_lastEntryDay = nyDay;
      PrintFormat("Scalp-Kauf %.2f Lot @ %s (NY %s) | SL %s | TP %s | Risiko %.2f %s (%.1f %%)",
                  lots, DoubleToString(ask, _Digits), TimeToString(ny, TIME_MINUTES),
                  DoubleToString(sl, _Digits), DoubleToString(tp, _Digits), risk, ccy, riskPc);
     }
  }

double OnTester()
  {
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 50)
      return 0.0;
   return TesterStatistics(STAT_PROFIT_FACTOR);
  }
//+------------------------------------------------------------------+
