import Foundation

struct Reason: Identifiable {
    let id = UUID()
    let up: Int   // +1 bullish, -1 bearish, 0 neutral
    let text: String
}

struct Analysis {
    let score: Int
    let label: String
    let tone: Int          // -2...2
    let reasons: [Reason]
    let rsi: Double?
    let atr: Double?
    let price: Double
    let ema20: Double?
    let ema50: Double?
    let ema200: Double?
}

enum Analyzer {
    static func run(_ candles: [Candle]) -> Analysis {
        let closes = candles.map { $0.close }
        let price = closes.last ?? 0
        let ema20  = lastValue(Ind.ema(closes, 20))
        let ema50  = lastValue(Ind.ema(closes, 50))
        let ema200 = lastValue(Ind.ema(closes, 200))
        let rsi    = lastValue(Ind.rsi(closes, 14))
        let m = Ind.macd(closes)
        let macdLine = lastValue(m.macd)
        let macdSig  = lastValue(m.signal)
        let bb = Ind.bollinger(closes, 20, 2)
        let bbUp = lastValue(bb.up)
        let bbLo = lastValue(bb.low)
        let atr  = lastValue(Ind.atr(candles, 14))

        var score = 0
        var reasons: [Reason] = []

        if let e50 = ema50, let e200 = ema200 {
            if e50 > e200 {
                score += 2
                reasons.append(Reason(up: 1, text: "المتوسط ٥٠ فوق المتوسط ٢٠٠ — الاتجاه العام صاعد"))
            } else {
                score -= 2
                reasons.append(Reason(up: -1, text: "المتوسط ٥٠ تحت المتوسط ٢٠٠ — الاتجاه العام هابط"))
            }
        } else if let e20 = ema20, let e50 = ema50 {
            if e20 > e50 {
                score += 1
                reasons.append(Reason(up: 1, text: "المتوسط ٢٠ فوق المتوسط ٥٠ — اتجاه قصير صاعد"))
            } else {
                score -= 1
                reasons.append(Reason(up: -1, text: "المتوسط ٢٠ تحت المتوسط ٥٠ — اتجاه قصير هابط"))
            }
        }

        if let e50 = ema50 {
            if price > e50 {
                score += 1
                reasons.append(Reason(up: 1, text: "السعر فوق المتوسط ٥٠"))
            } else {
                score -= 1
                reasons.append(Reason(up: -1, text: "السعر تحت المتوسط ٥٠"))
            }
        }

        if let ml = macdLine, let ms = macdSig {
            if ml > ms {
                score += 1
                reasons.append(Reason(up: 1, text: "الماكد فوق خط الإشارة — زخم صاعد"))
            } else {
                score -= 1
                reasons.append(Reason(up: -1, text: "الماكد تحت خط الإشارة — زخم هابط"))
            }
        }

        if let r = rsi {
            let ri = Int(r.rounded())
            if ri >= 70 {
                score -= 1
                reasons.append(Reason(up: -1, text: "RSI \(ri) — تشبّع شرائي، احتمال تصحيح للأسفل"))
            } else if ri <= 30 {
                score += 1
                reasons.append(Reason(up: 1, text: "RSI \(ri) — تشبّع بيعي، احتمال ارتداد للأعلى"))
            } else if ri > 55 {
                score += 1
                reasons.append(Reason(up: 1, text: "RSI \(ri) — ميل إلى القوة"))
            } else if ri < 45 {
                score -= 1
                reasons.append(Reason(up: -1, text: "RSI \(ri) — ميل إلى الضعف"))
            } else {
                reasons.append(Reason(up: 0, text: "RSI \(ri) — محايد"))
            }
        }

        if let u = bbUp, let l = bbLo {
            if price >= u {
                reasons.append(Reason(up: 0, text: "السعر عند الحد الأعلى لبولينجر — تمدّد، راقب الارتداد"))
            } else if price <= l {
                reasons.append(Reason(up: 0, text: "السعر عند الحد الأدنى لبولينجر — تمدّد، راقب الارتداد"))
            }
        }

        let label: String
        let tone: Int
        switch score {
        case 4...:        label = "صاعد بقوة";  tone = 2
        case 2...3:       label = "صاعد";        tone = 1
        case 1:           label = "صاعد خفيف";   tone = 1
        case 0:           label = "محايد";       tone = 0
        case -1:          label = "هابط خفيف";   tone = -1
        case -3...(-2):   label = "هابط";        tone = -1
        default:          label = "هابط بقوة";   tone = -2
        }

        return Analysis(score: score, label: label, tone: tone, reasons: reasons,
                        rsi: rsi, atr: atr, price: price,
                        ema20: ema20, ema50: ema50, ema200: ema200)
    }
}

// The trade the app suggests from the analysis.
struct TradePlan {
    let buy: Bool
    let entry: Double
    let stop: Double
    let tps: [Double]
    let units: Double
    let riskAmount: Double
    let stopDistance: Double
}

func buildPlan(price: Double, atr: Double, buy: Bool, atrMult: Double,
               balance: Double, riskPct: Double) -> TradePlan {
    let dist = max(atr * atrMult, max(price * 0.0005, 0.000001))
    let entry = price
    let stop = buy ? entry - dist : entry + dist
    let tps = [1, 2, 3].map { r -> Double in buy ? entry + dist * Double(r) : entry - dist * Double(r) }
    let riskAmount = balance * riskPct / 100
    let units = dist > 0 ? riskAmount / dist : 0
    return TradePlan(buy: buy, entry: entry, stop: stop, tps: tps,
                     units: units, riskAmount: riskAmount, stopDistance: dist)
}
