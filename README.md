# XAU Safe SMC Signals (TradingView / Pine Script v6)

Indikator für Gold (XAUUSD), der BUY- und SELL-Signale anzeigt. Er setzt auf wenige, dafür gefilterte Setups
(Smart-Money-Konzepte und Price Action).

## Installation
1. TradingView öffnen → unten **Pine Editor**.
2. Inhalt von `XAU_Safe_SMC_Signals.pine` komplett hineinkopieren.
3. **Speichern** → **Zum Chart hinzufügen**.
4. Empfohlen: XAUUSD auf **M5 oder M15** (HTF-Filter steht auf 1H).

## Wann kommt ein BUY? (SELL spiegelbildlich)
| Schritt | Bedingung |
|---|---|
| 1. Liquidity Sweep | Kerze sticht unter ein bestätigtes Swing-Low und schließt wieder darüber (Stop-Hunt) |
| 2. Market Structure Shift | Danach schließt eine Kerze über dem letzten internen Swing-High |
| 3. Fair Value Gap | Nach dem Sweep entsteht ein bullisches FVG (Displacement) |
| 4. Retest | Preis kommt ins FVG zurück und hält dessen Unterkante |
| 5. Price Action | Bullische Bestätigungskerze (Rejection-Wick oder Engulfing) |
| 6. Filter | 1H-EMA-200-Trend, EMA 50/200, London-/NY-Session, News-Spike-Filter, max. SL-Abstand |

- **SL** liegt hinter dem Sweep-Wick plus ATR-Puffer. **TP1** = 1R, **TP2** = 2,5R. Nach TP1 wird der SL auf Break-Even gesetzt.
- Es ist immer nur ein Trade gleichzeitig offen.
- Signale kommen erst **nach Kerzenschluss**, sie repainten also nicht.
- Die Tabelle rechts oben zeigt die Statistik der Signale im sichtbaren Verlauf.

## Alerts
Rechtsklick auf den Chart → **Alarm hinzufügen** → Bedingung „XAU Safe SMC“ → **„Jeder Funktionsaufruf von alert()“**.
Der Alarm enthält dann Entry, SL, TP1 und TP2.

## Wichtig
Kein Indikator ist 100 % sicher. Teste ihn erst auf einem Demokonto und riskiere pro Trade maximal 0,5–1 % deines Kontos.

---

# MT5-EA: GoldOvernight (`mt5/GoldOvernight.mq5`)

Kauft XAUUSD um 18:00 New York und schließt nach 9 Stunden (Mo–Do).

## Version 1.10 – Änderungen nach dem Backtest 2026
| Problem im Backtest | Änderung |
|---|---|
| Kein Stop-Loss, Einzelverluste bis −164 $ | Stop-Loss ist Pflicht: 0,5 × ATR(D1) oder fester Abstand |
| Trades im Plus liefen zurück ins Minus | SL wird ab +0,5 R automatisch auf Einstieg + 0,50 $ gezogen (Break-Even) |
| 0,01 Lot war für 250 $ viel zu groß, Konto am Ende 30,80 $ | Lotgröße nach Risiko: 1 % vom Konto pro Trade |
| Einzelne Trades riskierten fast 20 % vom Konto | Notbremse: kein Trade, wenn das Risiko über 5 % liegt |
| 7 Monate keine Trades, weil die Margin fehlte | Margin-Prüfung vor jeder Order, eine klare Meldung pro Tag im Journal |
| −346 $ im Abwärtstrend ab dem 19.03. | Trendfilter (H4-EMA 200) jetzt standardmäßig an |

## Neue Einstellungen
| Einstellung | Standard | Bedeutung |
|---|---|---|
| `InpSLMode` | ATR | Stop-Loss nach ATR oder fester Abstand |
| `InpSLATR` | 0.5 | SL-Abstand = 0,5 × Tages-ATR |
| `InpSLFixed` | 30 | Fester SL-Abstand im Goldpreis (30 = 30 $) |
| `InpUseBE` | true | Break-Even an/aus |
| `InpBETriggerR` | 0.5 | Break-Even, sobald der Gewinn halb so groß ist wie der SL-Abstand |
| `InpBEOffset` | 0.5 | Neuer SL = Einstieg + 0,50 $ |
| `InpRiskPercent` | 1.0 | Risiko pro Trade in % (0 = fixe Lots wie bisher) |
| `InpMaxRiskPercent` | 5.0 | Notbremse (0 = aus) |
| `InpTrendFilter` | true | Nur kaufen, wenn H4-Close über der EMA 200 liegt |

## Installation
1. Datei nach `MQL5/Experts/` kopieren (MetaTrader: Datei → Dateiordner öffnen).
2. In MetaEditor öffnen und kompilieren (F7).
3. Im Strategietester eine Ersteinlage von mindestens 2.000–5.000 $ wählen. Mit 250 $ würde selbst 0,01 Lot mehr als 5 % riskieren, daher blockiert die Notbremse jeden Trade.
