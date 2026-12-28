import Foundation

// Plain technical-indicator maths on arrays of closing prices (and candles for ATR).
// Each returns an array the same length as the input; the first values are nil until
// there is enough data.
enum Ind {
    static func sma(_ v: [Double], _ p: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: v.count)
        guard p > 0, v.count >= p else { return out }
        var sum = 0.0
        for i in 0..<v.count {
            sum += v[i]
            if i >= p { sum -= v[i - p] }
            if i >= p - 1 { out[i] = sum / Double(p) }
        }
        return out
    }

    static func ema(_ v: [Double], _ p: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: v.count)
        guard p > 0, v.count >= p else { return out }
        let k = 2.0 / Double(p + 1)
        var prev = v[0..<p].reduce(0, +) / Double(p)
        out[p - 1] = prev
        if p < v.count {
            for i in p..<v.count {
                prev = v[i] * k + prev * (1 - k)
                out[i] = prev
            }
        }
        return out
    }

    static func rsi(_ v: [Double], _ p: Int = 14) -> [Double?] {
        var out = [Double?](repeating: nil, count: v.count)
        guard v.count > p else { return out }
        var gain = 0.0, loss = 0.0
        for i in 1...p {
            let ch = v[i] - v[i - 1]
            if ch >= 0 { gain += ch } else { loss -= ch }
        }
        var ag = gain / Double(p), al = loss / Double(p)
        out[p] = al == 0 ? 100 : 100 - 100 / (1 + ag / al)
        if p + 1 < v.count {
            for i in (p + 1)..<v.count {
                let ch = v[i] - v[i - 1]
                let g = ch > 0 ? ch : 0
                let l = ch < 0 ? -ch : 0
                ag = (ag * Double(p - 1) + g) / Double(p)
                al = (al * Double(p - 1) + l) / Double(p)
                out[i] = al == 0 ? 100 : 100 - 100 / (1 + ag / al)
            }
        }
        return out
    }

    static func macd(_ v: [Double], _ fast: Int = 12, _ slow: Int = 26, _ sig: Int = 9)
        -> (macd: [Double?], signal: [Double?], hist: [Double?]) {
        let ef = ema(v, fast), es = ema(v, slow)
        var line = [Double?](repeating: nil, count: v.count)
        for i in 0..<v.count {
            if let a = ef[i], let b = es[i] { line[i] = a - b }
        }
        let firstIdx = line.firstIndex(where: { $0 != nil })
        var signal = [Double?](repeating: nil, count: v.count)
        if let fi = firstIdx {
            let vals = line[fi...].compactMap { $0 }
            let sg = ema(vals, sig)
            for (j, val) in sg.enumerated() {
                let idx = fi + j
                if idx < v.count { signal[idx] = val }
            }
        }
        var hist = [Double?](repeating: nil, count: v.count)
        for i in 0..<v.count {
            if let m = line[i], let s = signal[i] { hist[i] = m - s }
        }
        return (line, signal, hist)
    }

    static func bollinger(_ v: [Double], _ p: Int = 20, _ mult: Double = 2)
        -> (mid: [Double?], up: [Double?], low: [Double?]) {
        let mid = sma(v, p)
        var up = [Double?](repeating: nil, count: v.count)
        var low = [Double?](repeating: nil, count: v.count)
        guard v.count >= p else { return (mid, up, low) }
        for i in (p - 1)..<v.count {
            let slice = v[(i - p + 1)...i]
            let mean = slice.reduce(0, +) / Double(p)
            let varr = slice.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(p)
            let sd = varr.squareRoot()
            up[i] = mean + mult * sd
            low[i] = mean - mult * sd
        }
        return (mid, up, low)
    }

    static func atr(_ c: [Candle], _ p: Int = 14) -> [Double?] {
        var out = [Double?](repeating: nil, count: c.count)
        guard c.count > p else { return out }
        var trs = [Double]()
        trs.append(c[0].high - c[0].low)
        for i in 1..<c.count {
            let tr = max(c[i].high - c[i].low,
                         max(abs(c[i].high - c[i - 1].close), abs(c[i].low - c[i - 1].close)))
            trs.append(tr)
        }
        var prev = trs[1...p].reduce(0, +) / Double(p)
        out[p] = prev
        if p + 1 < c.count {
            for i in (p + 1)..<c.count {
                prev = (prev * Double(p - 1) + trs[i]) / Double(p)
                out[i] = prev
            }
        }
        return out
    }
}

func lastValue(_ a: [Double?]) -> Double? {
    for v in a.reversed() { if let v = v { return v } }
    return nil
}
