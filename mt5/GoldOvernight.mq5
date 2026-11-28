//+------------------------------------------------------------------+
//| GoldOvernight.mq5                                                |
//| Kauft XAUUSD zur Einstiegszeit (New York) und schliesst          |
//| nach N Stunden. Standard: 18:00 NY, 9 h halten, Mo-Do.           |
//| Nur fuer Backtests / Demokonto gedacht.                          |
//+------------------------------------------------------------------+
#property copyright "Elias Stollberg"
#property version   "1.00"

#include <Trade\Trade.mqh>

enum ENUM_SERVER_DST
  {
   DST_NONE = 0, // Server ohne Sommerzeit
   DST_US   = 1, // Server wechselt mit US-Sommerzeit (haeufigster Fall)
   DST_EU   = 2  // Server wechselt mit EU-Sommerzeit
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

input group "Position"
input double InpLots         = 0.01;  // Fixe Lotgroesse
input double InpLotsPer10k   = 0.0;   // >0: Lots je 10.000 Equity (ueberschreibt fix)
input double InpStopATR      = 0.0;   // Stop-Loss in x ATR(D1), 0 = kein Stop
input int    InpATRPeriod    = 14;    // ATR-Periode (D1)
input int    InpMaxSpreadPts = 0;     // Max. Spread in Punkten, 0 = aus

input group "Filter"
input bool   InpUseTrendFilter = false; // Nur kaufen, wenn H4-Close > EMA
input int    InpEMAPeriod      = 200;   // EMA-Periode (H4)
input long   InpMagic          = 260001;

CTrade   trade;
int      hATR = INVALID_HANDLE;
int      hEMA = INVALID_HANDLE;
long     g_lastEntryDay = -1;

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

//--- Position / Lots -------------------------------------------------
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

double CalcLots()
  {
   double lots = InpLots;
   if(InpLotsPer10k > 0.0)
      lots = AccountInfoDouble(ACCOUNT_EQUITY) / 10000.0 * InpLotsPer10k;

   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step > 0.0)
      lots = MathFloor(lots / step) * step;
   lots = MathMax(vmin, MathMin(vmax, lots));
   return NormalizeDouble(lots, 2);
  }

//--- Events ----------------------------------------------------------
int OnInit()
  {
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);

   if(InpStopATR > 0.0)
     {
      hATR = iATR(_Symbol, PERIOD_D1, InpATRPeriod);
      if(hATR == INVALID_HANDLE)
         return INIT_FAILED;
     }
   if(InpUseTrendFilter)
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

   //--- 1) Ausstieg nach Haltedauer
   ulong ticket = FindPosition();
   if(ticket != 0)
     {
      datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
      if(srv - opened >= (long)InpHoldHours * 3600)
         trade.PositionClose(ticket);
      return;
     }

   //--- 2) Einstieg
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

   if(InpUseTrendFilter)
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

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl  = 0.0;
   if(InpStopATR > 0.0)
     {
      double atr[1];
      if(CopyBuffer(hATR, 0, 1, 1, atr) != 1)
         return;
      sl = NormalizeDouble(ask - InpStopATR * atr[0], _Digits);
     }

   if(trade.Buy(CalcLots(), _Symbol, 0.0, sl, 0.0, "GoldOvernight"))
      g_lastEntryDay = nyDay;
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
