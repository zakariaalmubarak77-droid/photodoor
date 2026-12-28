import Foundation

// One price bar.
struct Candle: Identifiable {
    let id = UUID()
    let time: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
}

// A tradable thing: a Yahoo symbol + an Arabic name the owner sees.
struct Instrument: Identifiable, Codable, Equatable, Hashable {
    var symbol: String
    var name: String
    var id: String { symbol }

    static let defaults: [Instrument] = [
        Instrument(symbol: "XAUUSD=X", name: "الذهب"),
        Instrument(symbol: "EURUSD=X", name: "يورو / دولار"),
        Instrument(symbol: "GBPUSD=X", name: "جنيه / دولار"),
        Instrument(symbol: "USDJPY=X", name: "دولار / ين"),
        Instrument(symbol: "BTC-USD",  name: "بيتكوين"),
        Instrument(symbol: "CL=F",     name: "النفط"),
    ]
}

// Timeframe buttons.
enum TF: String, CaseIterable, Identifiable {
    case m15, h1, d1, w1
    var id: String { rawValue }
    var label: String {
        switch self {
        case .m15: return "١٥ دقيقة"
        case .h1:  return "ساعة"
        case .d1:  return "يوم"
        case .w1:  return "أسبوع"
        }
    }
    var interval: String {
        switch self {
        case .m15: return "15m"
        case .h1:  return "60m"
        case .d1:  return "1d"
        case .w1:  return "1wk"
        }
    }
    var range: String {
        switch self {
        case .m15: return "5d"
        case .h1:  return "3mo"
        case .d1:  return "1y"
        case .w1:  return "5y"
        }
    }
}

struct ChartResult {
    let candles: [Candle]
    let price: Double
    let prevClose: Double
}

enum Market {
    // In the simulator and in screenshot mode there is no real network, so we draw
    // believable stand-in candles — the real app on the phone uses live data.
    static var mock = false

    static func fetch(_ symbol: String, _ tf: TF) async -> ChartResult? {
        if mock { return mockResult(symbol, tf) }
        let enc = symbol.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(enc)?interval=\(tf.interval)&range=\(tf.range)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return parse(data)
    }

    static func parse(_ data: Data) -> ChartResult? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = root["chart"] as? [String: Any],
              let results = chart["result"] as? [[String: Any]],
              let r = results.first,
              let ind = r["indicators"] as? [String: Any],
              let quotes = ind["quote"] as? [[String: Any]],
              let q = quotes.first else { return nil }
        let ts = (r["timestamp"] as? [Any]) ?? []
        let opens  = (q["open"]  as? [Any]) ?? []
        let highs  = (q["high"]  as? [Any]) ?? []
        let lows   = (q["low"]   as? [Any]) ?? []
        let closes = (q["close"] as? [Any]) ?? []
        let n = [ts.count, opens.count, highs.count, lows.count, closes.count].min() ?? 0
        guard n > 2 else { return nil }
        var candles: [Candle] = []
        for i in 0..<n {
            guard let t = (ts[i] as? NSNumber)?.doubleValue,
                  let o = (opens[i] as? NSNumber)?.doubleValue,
                  let h = (highs[i] as? NSNumber)?.doubleValue,
                  let l = (lows[i] as? NSNumber)?.doubleValue,
                  let c = (closes[i] as? NSNumber)?.doubleValue else { continue }
            candles.append(Candle(time: Date(timeIntervalSince1970: t), open: o, high: h, low: l, close: c))
        }
        guard candles.count > 2 else { return nil }
        let meta = r["meta"] as? [String: Any]
        let price = (meta?["regularMarketPrice"] as? NSNumber)?.doubleValue ?? candles.last!.close
        let prev  = (meta?["chartPreviousClose"] as? NSNumber)?.doubleValue
            ?? (meta?["previousClose"] as? NSNumber)?.doubleValue
            ?? candles[candles.count - 2].close
        return ChartResult(candles: candles, price: price, prevClose: prev)
    }

    static func mockResult(_ symbol: String, _ tf: TF) -> ChartResult {
        let base: Double
        switch symbol {
        case "XAUUSD=X": base = 2648
        case "EURUSD=X": base = 1.082
        case "GBPUSD=X": base = 1.268
        case "USDJPY=X": base = 151.8
        case "BTC-USD":  base = 95200
        case "CL=F":     base = 71.4
        case "XAGUSD=X": base = 30.6
        default:         base = 100
        }
        var seed = UInt64(truncatingIfNeeded: symbol.hashValue) ^ 0x9E3779B9 ^ UInt64(tf.rawValue.count)
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0xFFFF) / 65535.0
        }
        let step: TimeInterval
        switch tf {
        case .m15: step = 900
        case .h1:  step = 3600
        case .d1:  step = 86400
        case .w1:  step = 604800
        }
        let vol = base * 0.012
        let count = 80
        var candles: [Candle] = []
        var p = base
        var drift = (rnd() - 0.45) * vol * 0.25
        let now = Date()
        for i in 0..<count {
            drift += (rnd() - 0.5) * vol * 0.12
            drift = max(min(drift, vol), -vol)
            let o = p
            let c = o + drift + (rnd() - 0.5) * vol * 0.9
            let h = max(o, c) + rnd() * vol * 0.6
            let l = min(o, c) - rnd() * vol * 0.6
            candles.append(Candle(time: now.addingTimeInterval(-step * Double(count - i)),
                                  open: o, high: h, low: l, close: c))
            p = c
        }
        return ChartResult(candles: candles, price: candles.last!.close, prevClose: candles[count - 2].close)
    }
}
