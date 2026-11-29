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

Kauft XAUUSD um **18:00 New York** (Wiedereröffnung nach der Tagespause), aber nur, wenn Gold seit **03:00 NY gestiegen** ist, und schließt nach **9 Stunden**. Gehandelt wird Mo–Do.

## Version 2.00 – Ergebnis der Datenanalyse 2011–2026
Getestet mit 16 Jahren XAUUSD-M1-Daten (Exness + Dukascopy, öffentlicher Datensatz `Best6626840/xauusd-m1-data` auf GitHub), mit echten Spreads aus den Daten.

### Der Hauptfehler: falsche Serverzeit
Der Broker GlobalDynamicMarkets läuft auf **UTC+0 ohne Sommerzeit**. Eingestellt war UTC+2 mit US-Sommerzeit, daher kaufte der EA erst um 20:00 bzw. 21:00 NY statt um 18:00 und verpasste die stärksten Stunden.
- Mit UTC+0 stimmen die Kurse aus dem Backtest-Bericht auf durchschnittlich 0,44 $ genau mit den Daten überein.
- Simulation dessen, was der EA tatsächlich tat (11.02.–16.04.2026): −201 $ (Bericht: −219 $). Mit der richtigen Uhrzeit: +230 $.

### Was die Daten zeigen
| Befund (2011–2026) | Konsequenz in v2.00 |
|---|---|
| Gold steigt im Fenster 18:00–03:00 NY in 14 von 16 Jahren (auch 2026, obwohl Gold seit Jahresbeginn rund 15 % gefallen ist) | Kernidee bleibt |
| Nach einem positiven US-Handelstag ist der Effekt viel stärker (Profitfaktor 1,18 statt 0,93 nach Minus-Tagen) | Neuer Tages-Filter |
| H4-Trendfilter schadet (−13,8 R statt +3,3 R) | Standardmäßig aus |
| Stop-Loss 0,5 × ATR schadet, 1 × ATR wird fast nie getroffen | SL 1 × ATR als Notbremse |
| Sonntagabend (Wochenöffnung) klar negativ (Profitfaktor 0,85) | Bleibt aus |
| Kosten entscheiden: mit +0,60 $ pro Trade wird die Strategie negativ | Spread-Grenze 0,60 $ |
| Trendfolge (Tag oder 15 Minuten) bringt nach Kosten nichts | Nicht verwendet |

### Ergebnis je Jahr (Simulation der v2.00-Einstellungen)
R = Gewinn in Vielfachen des Risikos. Bei 1 % Risiko pro Trade entspricht 1 R ungefähr 1 % Kontozuwachs.

| Jahr | Trades | R (nur Spread) | R (+0,30 $ Kosten) | $ bei 0,01 Lot (5.000 $, Notbremse 2 %) |
|---|---|---|---|---|
| 2011 | 11 | +0,4 | +0,3 | +16 $ |
| 2012 | 100 | +6,2 | +4,8 | +139 $ |
| 2013 | 84 | +2,7 | +1,7 | +95 $ |
| 2014 | 85 | -3,5 | -5,0 | -65 $ |
| 2015 | 75 | +2,5 | +1,1 | +42 $ |
| 2016 | 91 | +1,7 | +0,1 | +29 $ |
| 2017 | 101 | +1,1 | -1,3 | +12 $ |
| 2018 | 99 | -3,7 | -6,2 | -44 $ |
| 2019 | 110 | +3,4 | +1,1 | +24 $ |
| 2020 | 110 | +4,1 | +2,8 | +28 $ |
| 2021 | 94 | +4,1 | +2,9 | +94 $ |
| 2022 | 99 | +0,8 | -0,4 | +16 $ |
| 2023 | 90 | +5,4 | +4,3 | +113 $ |
| 2024 | 113 | +4,1 | +3,0 | +131 $ |
| 2025 | 126 | +4,7 | +3,8 | +221 $ |
| 2026 | 88 | +3,2 | +2,9 | +136 $ |

Gesamt: 14 von 16 Jahren im Plus (nur Spread) bzw. 12 von 16 (mit 0,30 $ Zusatzkosten), Profitfaktor 1,29 bzw. 1,18, größter Rückgang 5,6 R bzw. 12,4 R. 2026 läuft bis 19.11.

**Achtung:** Vergangene Ergebnisse garantieren nichts. 2014 und 2018 waren Verlustjahre. Der Vorteil pro Trade ist klein, deshalb muss der Spread niedrig sein.

## Version 3.00 – Smart Money Concepts (LuxAlgo-Logik)
Vor dem Einbau habe ich die SMC-Logik der beiden LuxAlgo-Skripte (Liquidity Sweeps, Marktstruktur BOS/CHoCH) auf denselben 16 Jahren getestet, mit Spread plus 0,30 $ Kosten:

| Variante | Profitfaktor | Jahre im Plus |
|---|---|---|
| SMC-Einstieg: nach Sweep sofort umkehren (M15) | 0,61 | 0 / 16 |
| SMC-Einstieg: Sweep + CHoCH (M15) | 0,75 | 0 / 16 |
| SMC-Einstieg: Sweep + CHoCH (H1) | 0,90 | 4 / 16 |
| Sweep + CHoCH (H1) ganz ohne Kosten | 1,01 | 7 / 16 |
| **Overnight v2.00** | **1,18** | **12 / 16** |
| Overnight + SMC-Strukturfilter (H1 bullisch) | 1,16, Drawdown 7,3 R statt 12,4 R | 12 / 16 |
| Overnight + Liquidity-Sweep-Filter | 1,11 | 7 / 16 |

**Ergebnis:** Als eigene Einstiegssignale haben SMC und Sweeps bei Gold keinen messbaren Vorteil, selbst ohne Kosten liegen sie auf Münzwurf-Niveau. Als Zusatzfilter senkt die Marktstruktur den Drawdown, kostet aber etwas Gewinn. Beide Filter sind im Bot als Schalter eingebaut und standardmäßig aus.

## Version 3.20 – nur noch Einstieg direkt nach der Öffnung
Bei GDM öffnet Gold ganzjährig um 23:05 UTC, im Sommer ist das erst 19:05 NY. Über 16 Jahre mit GDM-Öffnung und GDM-Swap gerechnet:

| Overnight bei GDM | Trades | Profitfaktor | Jahre im Plus |
|---|---|---|---|
| Winter (Einstieg 18:05 NY) | 507 | 1,32 | 11 / 16 |
| Sommer (Einstieg 19:05 NY) | 962 | 0,92 | 10 / 16 |

Deshalb steigt der Bot jetzt nur noch bis 30 Minuten nach 18:00 NY ein (`InpMaxDelayMin`). Bei GDM handelt er damit nur noch im Winterhalbjahr, bei einem Broker mit NY-Serverzeit das ganze Jahr.

## Scalping-Test (16 Jahre, M1-Daten)
Getestet mit echten Spreads aus den Daten:

| Scalping-Ansatz | Trades/Jahr | Profitfaktor | Jahre im Plus |
|---|---|---|---|
| Dip-Kauf in der Asien-Session (M5) | ~720 | 0,71 (ohne Zusatzkosten) | 0 / 16 |
| RSI(2)-Umkehr ganztags, Long/Short (M5) | ~5.300 | 0,68 | 0 / 16 |
| Momentum-Scalper, Long/Short (M5) | ~5.100 | 0,76 (ohne Zusatzkosten) | 0 / 16 |
| SMC: Sweep + CHoCH (M15) | ~90 | 0,75 | 0 / 16 |
| London-Breakout (korrekte Stop-Ausführung) | ~190 | ≈1,0, über 16 Jahre −179 R | 5 / 16 |

Kein Scalping-Ansatz war profitabel. Der London-Breakout sah zuerst mit Profitfaktor 1,28 hervorragend aus. Das kam aber nur daher, dass die Simulation zum Eröffnungskurs der Ausbruchskerze kaufte, den es in Wirklichkeit nicht gibt. Viele verkaufte „Scalping-Bots" zeigen genau solche geschönten Backtests oder arbeiten mit Martingale bzw. Grid.

## Session-Test: London und New York (16 Jahre, M1-Daten, Kosten inkl.)
Jede Idee wurde getrennt auf 2011–2018 und 2019–2026 geprüft. Rein käme nur, was in beiden Hälften hält.

| Session-Idee | Profitfaktor | 2011–2018 | 2019–2026 | Jahre im Plus |
|---|---|---|---|---|
| Tag-Session short (03–17 NY) | 1,02 | +26 R | −50 R | 7 / 16 |
| Tag-Session short, nur im Abwärtstrend (SMA50) | 1,12 | +37 R | −1 R | 9 / 16 |
| Tag-Session long, nur im Aufwärtstrend (SMA50) | 1,00 | −22 R | +27 R | 7 / 16 |
| NY-Vormittag short im Abwärtstrend (08–12 NY) | 0,98 | −10 R | −9 R | 6 / 16 |
| Short vor dem London-PM-Fix (08–10 NY) | 0,99 | −9 R | −16 R | 5 / 16 |
| NY-Open-Momentum (10–16 NY) | 0,96 | −15 R | −30 R | 3 / 16 |
| London-Open-Momentum (04–08 NY) | 0,95 | −13 R | −25 R | 5 / 16 |
| **Wiedereröffnung 18:00 NY (Overnight)** | **1,18–1,29** | positiv | positiv | **12–14 / 16** |

Die erste Version dieses Tests zeigte für „short im Abwärtstrend" 16 von 16 Plusjahren. Das kam aber von einem Lookahead-Fehler: Die Tageskerze war beim Einstieg noch gar nicht fertig. Korrigiert bleibt kein Vorteil. Zusammen mit dem Overnight-Bot würden sogar weniger Jahre im Plus liegen (9 statt 11 von 15). Deshalb handeln beide Bots nur die Wiedereröffnung.

## Broker-Wahl ist entscheidend
GDM öffnet Gold anscheinend ganzjährig um 23:05 UTC (im Sommer = 19:05 NY) und berechnet den Swap um 00:00 UTC, also mitten im Trade. Ein Broker mit **New-York-Serverzeit (UTC+2 im Winter / UTC+3 im Sommer)** öffnet um 18:00 NY, und der Trade läuft ohne Swap.

| 0,01 Lot, Simulation | 2023 | 2024 | 2025 | 2026 (bis 19.11.) | Profitfaktor |
|---|---|---|---|---|---|
| GDM (Einstieg 23:05 UTC, Swap) | +40 $ | +49 $ | −42 $ | +188 $ | 1,07 |
| Broker mit NY-Serverzeit (18:00 NY, kein Swap) | +113 $ | +131 $ | +221 $ | +446 $ | 1,34 |

Einstellung für so einen Broker: `InpGMTOffset = 2`, `InpDSTRule = DST_US`.

## Einstellungen
| Einstellung | Standard | Bedeutung |
|---|---|---|
| `InpMaxDelayMin` | 30 | Einstieg nur bis 30 Minuten nach 18:00 NY. Öffnet der Broker später (GDM im Sommer um 19:05 NY), wird nicht gehandelt, weil späte Einstiege im Test im Minus waren |
| `InpGMTOffset` / `InpDSTRule` | 0 / keine | Serverzeit für GDM. Bei anderem Broker anpassen, der EA warnt im Live-Betrieb, wenn es nicht passt |
| `InpDayFilter` | true | Nur kaufen, wenn Gold seit `InpDayStartNY` (03:00 NY) gestiegen ist |
| `InpSLxATR` | 1.0 | Stop-Loss = 1 × Tages-ATR |
| `InpUseBE` / `InpBETriggerR` | true / 0.5 | Break-Even ab halbem SL-Abstand (ändert im Test kaum etwas) |
| `InpRiskPercent` | 1.0 | Risiko pro Trade in % |
| `InpMaxRiskPct` | 2.0 | Notbremse: kein Trade, wenn mehr als 2 % riskiert würden |
| `InpMaxSpreadUSD` | 0.60 | Kein Einstieg bei höherem Spread (wartet im 15-Minuten-Fenster) |
| `InpTrendH4` | false | Alter H4-Trendfilter |
| `InpSMCFilter` | false | Nur kaufen, wenn die Marktstruktur bullisch ist (letzter BOS/CHoCH nach oben). Sicherer, etwas weniger Gewinn |
| `InpSMCTF` / `InpSMCSize` | H1 / 5 | Zeitrahmen und Länge der internen Struktur (wie LuxAlgo) |
| `InpSweepFilter` | false | Nur kaufen nach bullischem Liquidity Sweep seit 03:00 NY (im Test schlechter) |
| `InpSweepLen` | 5 | Swing-Länge für Sweeps (wie LuxAlgo „Swings") |

## Installation und Test
1. Datei nach `MQL5/Experts/` kopieren und in MetaEditor kompilieren (F7).
2. Strategietester: XAUUSD, H1, „Jeder Tick basierend auf echten Ticks", Einlage 5.000 $.
3. Im Journal steht zu Beginn eine Zeile `Zeit-Check: Serverzeit … = New York …`. Die NY-Zeit muss stimmen.

---

# MT5-EA: GoldScalper (`mt5/GoldScalper.mq5`) – nur für Demo
Kurzer Long-Scalp nach der Wiedereröffnung um **18:00 New York** (Mo–Do). Ziel und Stop liegen je bei 1 × ATR(H1), Ausstieg spätestens nach 3 Stunden. Das Einstiegsfenster ist 3 Stunden lang, damit der Bot auch bei Brokern handelt, die im Sommer später öffnen. Eigene Magic-Nummer (260002), damit er parallel zum Overnight-Bot laufen kann.

**v1.10:** Die Bestätigung ist standardmäßig aus (`InpConfirm = false`), weil sie im Test nichts gebracht hat. Die Spread-Grenze liegt bei 1,00 $.

**v1.20 (nach dem GDM-Test 2026 mit 148 Trades):**
- **Nur noch früher Einstieg:** Der Bot steigt nur noch bis 30 Minuten nach 18:00 NY ein (`InpMaxDelayMin`). GDM öffnet Gold ganzjährig um 23:05 UTC, das ist im Sommer 19:05 NY. Diese späten Einstiege waren über 16 Jahre klar im Verlust:

| GDM, 16 Jahre | Trades | Profitfaktor | 2021–2026 |
|---|---|---|---|
| Winter (Einstieg 18:05 NY) | 1.066 | 1,06 | +24 R |
| Sommer (Einstieg 19:05 NY) | 2.025 | 0,81 | −62 R |

- **Folge bei GDM:** Der Scalper handelt dort nur noch im Winterhalbjahr. Bei einem Broker mit NY-Serverzeit handelt er das ganze Jahr.
- **Parameter-Optimierung:** 27 Kombinationen aus Ziel, Stop und Haltedauer, optimiert auf 2011–2020 und geprüft auf 2021–2026. Keine war zuverlässig besser, deshalb bleiben die Parameter unverändert.
- **GDM-Bericht:** Ein Trade (04.08.2026) lief wegen fehlender Tickdaten 5 Tage und brachte +275 $. Das ist ein Datenfehler. Ohne ihn lag das Ergebnis bei etwa −86 $ statt +161 $. Der Swap kostete zusätzlich 151 $.

**Testergebnis 2011–2026 (M1-Daten, Spread + 0,10 $):**

| | Broker mit NY-Serverzeit | GDM (Öffnung 23:05 UTC, Swap) |
|---|---|---|
| Trades pro Woche | ~3,7 | ~3,7 |
| Profitfaktor über 16 Jahre | 1,05 | 0,88 |
| Jahre im Plus | 7 von 16 | 2 von 16 |
| 2023–2025 | +55 R | +8 R |
| Feb.–Nov. 2026 (0,01 Lot) | 161 Trades, +232 $ | 161 Trades, +380 $ |

Ein „Money-Glitch" ist das nicht: Langfristig ist der Scalper höchstens leicht positiv, bei GDM sogar negativ. 2026 lief er gut, weil Gold nach der Wiedereröffnung oft gestiegen ist. Ob das so bleibt, weiß niemand.

## Lizenz
Die SMC- und Sweep-Logik in `mt5/GoldOvernight.mq5` und `mt5/GoldScalper.mq5` ist eine Adaption der TradingView-Skripte „Smart Money Concepts [LuxAlgo]" und „Liquidity Sweeps [LuxAlgo]" (© LuxAlgo, [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)). Beide Dateien stehen deshalb ebenfalls unter CC BY-NC-SA 4.0. Das heißt: nur nicht-kommerzielle Nutzung, Namensnennung, und Weitergabe nur unter denselben Bedingungen. Verkaufen darfst du den Bot nicht.
