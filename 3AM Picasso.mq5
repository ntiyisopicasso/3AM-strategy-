//+------------------------------------------------------------------+
//|                                              3AM_Picasso.mq5     |
//|                         3AM London Open Strategy Indicator        |
//|                              by Picasso (Ntiyiso Manganyi)        |
//|                          ntiyisopicasso@icloud.com                |
//+------------------------------------------------------------------+
#property copyright   "Picasso - Ntiyiso Manganyi"
#property link        "ntiyisopicasso@icloud.com"
#property version     "1.00"
#property description "3AM London Open Strategy - XAU/USD"
#property description "Asian Range + Sweep Detection + BOS + EMA Confluence"
#property indicator_chart_window
#property indicator_buffers 4
#property indicator_plots   4

//-- Buy Arrow
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrDodgerBlue
#property indicator_width1  3
#property indicator_label1  "Buy Signal"

//-- Sell Arrow
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrCrimson
#property indicator_width2  3
#property indicator_label2  "Sell Signal"

//-- BOS Up line buffer (hidden, used for logic)
#property indicator_type3   DRAW_NONE
#property indicator_label3  "BOS Up"

//-- BOS Down line buffer (hidden, used for logic)
#property indicator_type4   DRAW_NONE
#property indicator_label4  "BOS Down"

//+------------------------------------------------------------------+
//| Input Parameters                                                  |
//+------------------------------------------------------------------+
input group "=== Session Settings ==="
input int    AsianStartHour   = 23;   // Asian session start (SAST = UTC+2, so 23:00 SAST = 21:00 UTC)
input int    AsianEndHour     = 2;    // Asian session end hour
input int    LondonStartHour  = 3;    // London open hour (SAST)
input int    LondonEndHour    = 5;    // London close hour (SAST)
input int    ServerOffsetHours = -2;  // SAST to server time offset (adjust to your broker)

input group "=== EMA Settings ==="
input int    EMA_Fast         = 20;   // Fast EMA period (M5)
input int    EMA_Slow         = 50;   // Slow EMA period (M15)
input color  EMA_FastColor    = clrMediumOrchid;
input color  EMA_SlowColor    = clrDarkOrchid;
input int    EMA_Width        = 2;

input group "=== Visual Settings ==="
input color  AsianBoxColor    = clrMediumSeaGreen;    // Asian range box color
input color  SweepColor       = clrOrangeRed;         // Sweep zone color
input color  BOSColor         = clrRoyalBlue;         // BOS line color
input color  BuyArrowColor    = clrDodgerBlue;        // Buy arrow color
input color  SellArrowColor   = clrCrimson;           // Sell arrow color
input bool   ShowAsianBox     = true;
input bool   ShowSweepZone    = true;
input bool   ShowBOSLine      = true;
input bool   ShowEMALines     = true;
input int    BoxesBack        = 5;    // How many days of Asian boxes to draw

input group "=== Alert Settings ==="
input bool   AlertPopup       = true;
input bool   AlertSound       = true;
input bool   AlertPush        = true;
input string SoundFile        = "alert.wav";

input group "=== Strategy Settings ==="
input double SweepPips        = 3.0;  // Minimum sweep distance beyond Asian range (pips)
input int    BOSLookback      = 5;    // Candles to look back for BOS confirmation
input bool   RequireEMA       = true; // Require EMA confluence for signal

//+------------------------------------------------------------------+
//| Buffers                                                           |
//+------------------------------------------------------------------+
double BuyBuffer[];
double SellBuffer[];
double BOSUpBuffer[];
double BOSDnBuffer[];

//+------------------------------------------------------------------+
//| Global Variables                                                  |
//+------------------------------------------------------------------+
int    ema_fast_handle;
int    ema_slow_handle;
double EmaFast[];
double EmaSlow[];

datetime LastAlertBuy  = 0;
datetime LastAlertSell = 0;

string ObjPrefix = "3AM_";

//+------------------------------------------------------------------+
//| Helper: Convert SAST hour to server hour                         |
//+------------------------------------------------------------------+
int ToServer(int sastHour)
{
   int h = sastHour + ServerOffsetHours;
   if(h < 0)  h += 24;
   if(h >= 24) h -= 24;
   return h;
}

//+------------------------------------------------------------------+
//| Initialization                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   // Validate timeframe
   if(Period() != PERIOD_M5 && Period() != PERIOD_M15)
   {
      Alert("3AM Picasso: Please attach to M5 or M15 chart only.");
      return INIT_FAILED;
   }

   // Set buffers
   SetIndexBuffer(0, BuyBuffer,   INDICATOR_DATA);
   SetIndexBuffer(1, SellBuffer,  INDICATOR_DATA);
   SetIndexBuffer(2, BOSUpBuffer, INDICATOR_CALCULATIONS);
   SetIndexBuffer(3, BOSDnBuffer, INDICATOR_CALCULATIONS);

   // Arrow codes
   PlotIndexSetInteger(0, PLOT_ARROW, 233); // Up arrow
   PlotIndexSetInteger(1, PLOT_ARROW, 234); // Down arrow
   PlotIndexSetInteger(0, PLOT_ARROW_SHIFT, -10);
   PlotIndexSetInteger(1, PLOT_ARROW_SHIFT,  10);
   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 1);
   PlotIndexSetInteger(1, PLOT_COLOR_INDEXES, 1);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, BuyArrowColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 0, SellArrowColor);

   ArraySetAsSeries(BuyBuffer,   true);
   ArraySetAsSeries(SellBuffer,  true);
   ArraySetAsSeries(BOSUpBuffer, true);
   ArraySetAsSeries(BOSDnBuffer, true);
   ArraySetAsSeries(EmaFast,     true);
   ArraySetAsSeries(EmaSlow,     true);

   ArrayInitialize(BuyBuffer,   EMPTY_VALUE);
   ArrayInitialize(SellBuffer,  EMPTY_VALUE);

   // EMA handles
   ema_fast_handle = iMA(_Symbol, PERIOD_CURRENT, EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   ema_slow_handle = iMA(_Symbol, PERIOD_CURRENT, EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);

   if(ema_fast_handle == INVALID_HANDLE || ema_slow_handle == INVALID_HANDLE)
   {
      Alert("3AM Picasso: Failed to create EMA handles.");
      return INIT_FAILED;
   }

   string tf = (Period() == PERIOD_M5) ? "M5" : "M15";
   Comment("3AM Picasso Strategy | " + tf + " | by Picasso");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Deinitialization                                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(ema_fast_handle);
   IndicatorRelease(ema_slow_handle);
   DeleteAllObjects();
   Comment("");
}

//+------------------------------------------------------------------+
//| Delete all drawn objects                                          |
//+------------------------------------------------------------------+
void DeleteAllObjects()
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, ObjPrefix) == 0)
         ObjectDelete(0, name);
   }
}

//+------------------------------------------------------------------+
//| Get Asian session range for a given day                          |
//+------------------------------------------------------------------+
bool GetAsianRange(datetime dayStart, double &asianHigh, double &asianLow, datetime &rangeStart, datetime &rangeEnd)
{
   int asianStartSrv = ToServer(AsianStartHour);
   int asianEndSrv   = ToServer(AsianEndHour);

   // Asian session spans midnight so we look back from dayStart
   MqlDateTime dt;
   TimeToStruct(dayStart, dt);

   // Build asian start time: previous day at asianStartHour
   dt.hour = asianStartSrv;
   dt.min  = 0;
   dt.sec  = 0;
   datetime asStart = StructToTime(dt) - 86400; // day before
   datetime asEnd   = asStart + (int)((asianEndSrv - asianStartSrv + 24) % 24) * 3600;

   // If end hour wraps past midnight
   if(asianEndSrv <= asianStartSrv)
      asEnd = asStart + (24 - asianStartSrv + asianEndSrv) * 3600;

   rangeStart = asStart;
   rangeEnd   = asEnd;

   // Find bars in this range
   int startBar = iBarShift(_Symbol, PERIOD_CURRENT, asStart,  false);
   int endBar   = iBarShift(_Symbol, PERIOD_CURRENT, asEnd,    false);

   if(startBar < 0 || endBar < 0) return false;
   if(startBar < endBar) { int tmp = startBar; startBar = endBar; endBar = tmp; }

   asianHigh = -DBL_MAX;
   asianLow  =  DBL_MAX;

   for(int i = endBar; i <= startBar; i++)
   {
      double h = iHigh(_Symbol, PERIOD_CURRENT, i);
      double l = iLow (_Symbol, PERIOD_CURRENT, i);
      if(h > asianHigh) asianHigh = h;
      if(l < asianLow)  asianLow  = l;
   }

   return (asianHigh > -DBL_MAX && asianLow < DBL_MAX);
}

//+------------------------------------------------------------------+
//| Draw Asian range box                                             |
//+------------------------------------------------------------------+
void DrawAsianBox(string name, datetime t1, datetime t2, double hi, double lo)
{
   if(!ShowAsianBox) return;

   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, hi, t2, lo);

   ObjectSetInteger(0, name, OBJPROP_COLOR,   AsianBoxColor);
   ObjectSetInteger(0, name, OBJPROP_FILL,    true);
   ObjectSetInteger(0, name, OBJPROP_BACK,    true);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,   1);
   ObjectSetDouble (0, name, OBJPROP_PRICE1,  hi);
   ObjectSetDouble (0, name, OBJPROP_PRICE2,  lo);
   ObjectSetInteger(0, name, OBJPROP_TIME1,   t1);
   ObjectSetInteger(0, name, OBJPROP_TIME2,   t2);
   ObjectSetInteger(0, name, OBJPROP_STYLE,   STYLE_SOLID);
   color fillCol = ColorToARGB(AsianBoxColor, 30);
}

//+------------------------------------------------------------------+
//| Draw horizontal level line                                       |
//+------------------------------------------------------------------+
void DrawHLine(string name, double price, color clr, ENUM_LINE_STYLE style, int width, string lbl)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);

   ObjectSetDouble (0, name, OBJPROP_PRICE,  price);
   ObjectSetInteger(0, name, OBJPROP_COLOR,  clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE,  style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,  width);
   ObjectSetString (0, name, OBJPROP_TEXT,   lbl);
}

//+------------------------------------------------------------------+
//| Draw sweep zone rectangle                                        |
//+------------------------------------------------------------------+
void DrawSweepZone(string name, datetime t1, datetime t2, double hi, double lo)
{
   if(!ShowSweepZone) return;
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, hi, t2, lo);

   ObjectSetInteger(0, name, OBJPROP_COLOR,  SweepColor);
   ObjectSetInteger(0, name, OBJPROP_FILL,   true);
   ObjectSetInteger(0, name, OBJPROP_BACK,   true);
   ObjectSetDouble (0, name, OBJPROP_PRICE1, hi);
   ObjectSetDouble (0, name, OBJPROP_PRICE2, lo);
   ObjectSetInteger(0, name, OBJPROP_TIME1,  t1);
   ObjectSetInteger(0, name, OBJPROP_TIME2,  t2);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,  1);
   ObjectSetInteger(0, name, OBJPROP_STYLE,  STYLE_SOLID);
}

//+------------------------------------------------------------------+
//| Draw BOS line                                                    |
//+------------------------------------------------------------------+
void DrawBOSLine(string name, datetime t1, datetime t2, double price, bool isBull)
{
   if(!ShowBOSLine) return;
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);

   ObjectSetDouble (0, name, OBJPROP_PRICE1, price);
   ObjectSetDouble (0, name, OBJPROP_PRICE2, price);
   ObjectSetInteger(0, name, OBJPROP_TIME1,  t1);
   ObjectSetInteger(0, name, OBJPROP_TIME2,  t2);
   ObjectSetInteger(0, name, OBJPROP_COLOR,  BOSColor);
   ObjectSetInteger(0, name, OBJPROP_STYLE,  STYLE_DASH);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,  2);
   ObjectSetString (0, name, OBJPROP_TEXT,   isBull ? "BOS (Bull)" : "BOS (Bear)");
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
}

//+------------------------------------------------------------------+
//| Draw label on chart                                              |
//+------------------------------------------------------------------+
void DrawLabel(string name, datetime t, double price, string txt, color clr, int anchor)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TEXT, 0, t, price);

   ObjectSetString (0, name, OBJPROP_TEXT,      txt);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,    anchor);
   ObjectSetInteger(0, name, OBJPROP_TIME,      t);
   ObjectSetDouble (0, name, OBJPROP_PRICE,     price);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  8);
   ObjectSetString (0, name, OBJPROP_FONT,      "Arial Bold");
}

//+------------------------------------------------------------------+
//| Draw EMA lines using object (visual only, not buffer-based)     |
//+------------------------------------------------------------------+
void DrawEMAObjects(int bars)
{
   if(!ShowEMALines) return;

   // EMA lines are drawn automatically via indicator buffers
   // We add labels here
   DrawLabel(ObjPrefix + "EMAFastLbl", iTime(_Symbol, PERIOD_CURRENT, 1),
             EmaFast[1], " EMA " + IntegerToString(EMA_Fast), EMA_FastColor, ANCHOR_LEFT);
   DrawLabel(ObjPrefix + "EMASlowLbl", iTime(_Symbol, PERIOD_CURRENT, 1),
             EmaSlow[1], " EMA " + IntegerToString(EMA_Slow), EMA_SlowColor, ANCHOR_LEFT);
}

//+------------------------------------------------------------------+
//| Check if current bar is inside London window                    |
//+------------------------------------------------------------------+
bool InLondonWindow(datetime barTime)
{
   MqlDateTime dt;
   TimeToStruct(barTime, dt);
   int londonStartSrv = ToServer(LondonStartHour);
   int londonEndSrv   = ToServer(LondonEndHour);
   int h = dt.hour;
   if(londonStartSrv < londonEndSrv)
      return (h >= londonStartSrv && h < londonEndSrv);
   else
      return (h >= londonStartSrv || h < londonEndSrv);
}

//+------------------------------------------------------------------+
//| Detect sweep: wick pierces level, body closes back inside       |
//+------------------------------------------------------------------+
bool IsBearishSweep(int bar, double asianLow, double pipSize)
{
   double lo   = iLow  (_Symbol, PERIOD_CURRENT, bar);
   double cls  = iClose(_Symbol, PERIOD_CURRENT, bar);
   double opn  = iOpen (_Symbol, PERIOD_CURRENT, bar);
   double body  = MathMin(cls, opn);
   return (lo < asianLow - SweepPips * pipSize && body >= asianLow - pipSize);
}

bool IsBullishSweep(int bar, double asianHigh, double pipSize)
{
   double hi   = iHigh (_Symbol, PERIOD_CURRENT, bar);
   double cls  = iClose(_Symbol, PERIOD_CURRENT, bar);
   double opn  = iOpen (_Symbol, PERIOD_CURRENT, bar);
   double body  = MathMax(cls, opn);
   return (hi > asianHigh + SweepPips * pipSize && body <= asianHigh + pipSize);
}

//+------------------------------------------------------------------+
//| Detect BOS: break of structure after sweep                      |
//+------------------------------------------------------------------+
bool BullishBOS(int bar, double &bosLevel)
{
   // Look for a swing high being broken
   double swingHigh = -DBL_MAX;
   for(int i = bar + 1; i <= bar + BOSLookback; i++)
      swingHigh = MathMax(swingHigh, iHigh(_Symbol, PERIOD_CURRENT, i));

   double cls = iClose(_Symbol, PERIOD_CURRENT, bar);
   if(cls > swingHigh)
   {
      bosLevel = swingHigh;
      return true;
   }
   return false;
}

bool BearishBOS(int bar, double &bosLevel)
{
   double swingLow = DBL_MAX;
   for(int i = bar + 1; i <= bar + BOSLookback; i++)
      swingLow = MathMin(swingLow, iLow(_Symbol, PERIOD_CURRENT, i));

   double cls = iClose(_Symbol, PERIOD_CURRENT, bar);
   if(cls < swingLow)
   {
      bosLevel = swingLow;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| EMA confluence check                                             |
//+------------------------------------------------------------------+
bool EMABullConfirm(int bar)
{
   if(!RequireEMA) return true;
   double cls = iClose(_Symbol, PERIOD_CURRENT, bar);
   // Price above fast EMA, fast EMA above slow EMA or at least price above fast
   return (cls > EmaFast[bar] && EmaFast[bar] >= EmaSlow[bar] - 5 * _Point);
}

bool EMABearConfirm(int bar)
{
   if(!RequireEMA) return true;
   double cls = iClose(_Symbol, PERIOD_CURRENT, bar);
   return (cls < EmaFast[bar] && EmaFast[bar] <= EmaSlow[bar] + 5 * _Point);
}

//+------------------------------------------------------------------+
//| Fire alert                                                       |
//+------------------------------------------------------------------+
void FireAlert(string msg, bool isBuy)
{
   if(AlertPopup) Alert(msg);
   if(AlertSound)  PlaySound(SoundFile);
   if(AlertPush)   SendNotification(msg);
}

//+------------------------------------------------------------------+
//| Main calculation                                                 |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double   &open[],
                const double   &high[],
                const double   &low[],
                const double   &close[],
                const long     &tick_volume[],
                const long     &volume[],
                const int      &spread[])
{
   if(rates_total < 100) return 0;

   // Copy EMA values
   int copied_fast = CopyBuffer(ema_fast_handle, 0, 0, rates_total, EmaFast);
   int copied_slow = CopyBuffer(ema_slow_handle, 0, 0, rates_total, EmaSlow);
   if(copied_fast <= 0 || copied_slow <= 0) return 0;

   double pipSize = _Point * 10;
   if(_Digits == 3 || _Digits == 5) pipSize = _Point * 10;
   else pipSize = _Point;

   // Draw EMA labels
   DrawEMAObjects(rates_total);

   // Redraw Asian boxes for last N days
   DeleteAllObjects();

   datetime today = iTime(_Symbol, PERIOD_D1, 0);

   for(int d = 0; d < BoxesBack; d++)
   {
      datetime dayTime = iTime(_Symbol, PERIOD_D1, d);
      if(dayTime == 0) continue;

      double asianHigh, asianLow;
      datetime rStart, rEnd;

      if(!GetAsianRange(dayTime, asianHigh, asianLow, rStart, rEnd)) continue;

      string dayStr = IntegerToString(d);

      // Draw Asian box
      DrawAsianBox(ObjPrefix + "Box_" + dayStr, rStart, rEnd, asianHigh, asianLow);

      // Asian H/L labels
      DrawLabel(ObjPrefix + "AsH_" + dayStr, rEnd, asianHigh,
                " Asian H: " + DoubleToString(asianHigh, _Digits), AsianBoxColor, ANCHOR_LEFT_LOWER);
      DrawLabel(ObjPrefix + "AsL_" + dayStr, rEnd, asianLow,
                " Asian L: " + DoubleToString(asianLow, _Digits),  AsianBoxColor, ANCHOR_LEFT_UPPER);
   }

   // ── Signal detection on recent bars ──────────────────────────────
   int limit = MathMin(rates_total - 1, 200);
   int startBar = (prev_calculated <= 0) ? limit : rates_total - prev_calculated + 1;
   if(startBar > limit) startBar = limit;

   for(int i = startBar; i >= 1; i--)
   {
      BuyBuffer[i]  = EMPTY_VALUE;
      SellBuffer[i] = EMPTY_VALUE;

      if(!InLondonWindow(time[rates_total - 1 - i])) continue;

      // Get today's asian range relative to this bar
      datetime barDay = time[rates_total - 1 - i];
      double asianH, asianL;
      datetime rs, re;

      // Find which day this bar belongs to
      int dayIdx = 0;
      datetime checkDay = iTime(_Symbol, PERIOD_D1, 0);
      for(int dd = 0; dd < BoxesBack + 2; dd++)
      {
         datetime dStart = iTime(_Symbol, PERIOD_D1, dd);
         datetime dEnd   = (dd > 0) ? iTime(_Symbol, PERIOD_D1, dd-1) : TimeCurrent();
         if(barDay >= dStart && barDay < dEnd) { dayIdx = dd; break; }
      }

      if(!GetAsianRange(iTime(_Symbol, PERIOD_D1, dayIdx), asianH, asianL, rs, re)) continue;

      // ── BULLISH: Sweep below Asian Low → BOS up → Buy ──────────────
      bool swept_bull = false;
      int  sweepBar_bull = -1;

      for(int s = i + 5; s >= i; s--)
      {
         if(s >= rates_total) continue;
         int barIdx = rates_total - 1 - s;
         if(barIdx < 0) continue;
         if(IsBearishSweep(barIdx, asianL, pipSize))
         {
            swept_bull   = true;
            sweepBar_bull = s;

            // Draw sweep zone
            string swName = ObjPrefix + "SweepBull_" + IntegerToString(barIdx);
            DrawSweepZone(swName,
               time[barIdx],
               time[MathMax(0, barIdx - 3)],
               asianL,
               iLow(_Symbol, PERIOD_CURRENT, barIdx));
            DrawLabel(ObjPrefix + "SweepBullLbl_" + IntegerToString(barIdx),
               time[barIdx], iLow(_Symbol, PERIOD_CURRENT, barIdx) - pipSize * 3,
               "SWEEP", SweepColor, ANCHOR_UPPER);
            break;
         }
      }

      if(swept_bull && sweepBar_bull > i)
      {
         double bosLvl;
         int barIdx = rates_total - 1 - i;
         if(BullishBOS(barIdx, bosLvl) && EMABullConfirm(barIdx))
         {
            BuyBuffer[i] = iLow(_Symbol, PERIOD_CURRENT, barIdx) - pipSize * 5;

            // Draw BOS line
            string bosName = ObjPrefix + "BOSBull_" + IntegerToString(barIdx);
            DrawBOSLine(bosName,
               time[MathMax(0, barIdx - BOSLookback)],
               time[MathMax(0, barIdx - 1)],
               bosLvl, true);
            DrawLabel(ObjPrefix + "BOSBullLbl_" + IntegerToString(barIdx),
               time[barIdx], bosLvl, " BOS", BOSColor, ANCHOR_LEFT);

            // Alert
            if(time[rates_total - 1 - i] > LastAlertBuy && i <= 2)
            {
               string msg = "3AM PICASSO | BUY SIGNAL | " + _Symbol +
                            " | Asian Low Swept | BOS Confirmed" +
                            " | Entry ~" + DoubleToString(iClose(_Symbol, PERIOD_CURRENT, barIdx), _Digits) +
                            " | " + TimeToString(time[rates_total - 1 - i], TIME_DATE|TIME_MINUTES);
               FireAlert(msg, true);
               LastAlertBuy = time[rates_total - 1 - i];
            }
         }
      }

      // ── BEARISH: Sweep above Asian High → BOS down → Sell ──────────
      bool swept_bear = false;
      int  sweepBar_bear = -1;

      for(int s = i + 5; s >= i; s--)
      {
         if(s >= rates_total) continue;
         int barIdx = rates_total - 1 - s;
         if(barIdx < 0) continue;
         if(IsBullishSweep(barIdx, asianH, pipSize))
         {
            swept_bear    = true;
            sweepBar_bear = s;

            string swName = ObjPrefix + "SweepBear_" + IntegerToString(barIdx);
            DrawSweepZone(swName,
               time[barIdx],
               time[MathMax(0, barIdx - 3)],
               iHigh(_Symbol, PERIOD_CURRENT, barIdx),
               asianH);
            DrawLabel(ObjPrefix + "SweepBearLbl_" + IntegerToString(barIdx),
               time[barIdx], iHigh(_Symbol, PERIOD_CURRENT, barIdx) + pipSize * 3,
               "SWEEP", SweepColor, ANCHOR_LOWER);
            break;
         }
      }

      if(swept_bear && sweepBar_bear > i)
      {
         double bosLvl;
         int barIdx = rates_total - 1 - i;
         if(BearishBOS(barIdx, bosLvl) && EMABearConfirm(barIdx))
         {
            SellBuffer[i] = iHigh(_Symbol, PERIOD_CURRENT, barIdx) + pipSize * 5;

            string bosName = ObjPrefix + "BOSBear_" + IntegerToString(barIdx);
            DrawBOSLine(bosName,
               time[MathMax(0, barIdx - BOSLookback)],
               time[MathMax(0, barIdx - 1)],
               bosLvl, false);
            DrawLabel(ObjPrefix + "BOSBearLbl_" + IntegerToString(barIdx),
               time[barIdx], bosLvl, " BOS", BOSColor, ANCHOR_LEFT);

            if(time[rates_total - 1 - i] > LastAlertSell && i <= 2)
            {
               string msg = "3AM PICASSO | SELL SIGNAL | " + _Symbol +
                            " | Asian High Swept | BOS Confirmed" +
                            " | Entry ~" + DoubleToString(iClose(_Symbol, PERIOD_CURRENT, barIdx), _Digits) +
                            " | " + TimeToString(time[rates_total - 1 - i], TIME_DATE|TIME_MINUTES);
               FireAlert(msg, false);
               LastAlertSell = time[rates_total - 1 - i];
            }
         }
      }
   }

   // Draw EMA visually using trend objects for the last 100 bars
   if(ShowEMALines)
   {
      for(int i = MathMin(98, rates_total - 2); i >= 1; i--)
      {
         // Fast EMA segments
         string fName = ObjPrefix + "EMAf_" + IntegerToString(i);
         if(ObjectFind(0, fName) < 0)
            ObjectCreate(0, fName, OBJ_TREND, 0,
               time[rates_total - 1 - i - 1], EmaFast[i+1],
               time[rates_total - 1 - i],     EmaFast[i]);
         ObjectSetInteger(0, fName, OBJPROP_COLOR,     EMA_FastColor);
         ObjectSetInteger(0, fName, OBJPROP_WIDTH,     EMA_Width);
         ObjectSetInteger(0, fName, OBJPROP_STYLE,     STYLE_SOLID);
         ObjectSetInteger(0, fName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, fName, OBJPROP_BACK,      false);

         // Slow EMA segments
         string sName = ObjPrefix + "EMAs_" + IntegerToString(i);
         if(ObjectFind(0, sName) < 0)
            ObjectCreate(0, sName, OBJ_TREND, 0,
               time[rates_total - 1 - i - 1], EmaSlow[i+1],
               time[rates_total - 1 - i],     EmaSlow[i]);
         ObjectSetInteger(0, sName, OBJPROP_COLOR,     EMA_SlowColor);
         ObjectSetInteger(0, sName, OBJPROP_WIDTH,     EMA_Width);
         ObjectSetInteger(0, sName, OBJPROP_STYLE,     STYLE_DOT);
         ObjectSetInteger(0, sName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, sName, OBJPROP_BACK,      false);
      }
   }

   ChartRedraw(0);
   return rates_total;
}
//+------------------------------------------------------------------+
