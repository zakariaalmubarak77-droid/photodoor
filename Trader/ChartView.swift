import SwiftUI

// Hand-drawn candlestick chart with two moving-average lines over it.
// Forced left-to-right so Arabic RTL does not mirror the time axis.
struct CandleChart: View {
    let candles: [Candle]
    var fast: [Double?] = []
    var slow: [Double?] = []
    var maxBars: Int = 60

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let data = Array(candles.suffix(maxBars))
                guard data.count > 1 else { return }
                let lows = data.map { $0.low }
                let highs = data.map { $0.high }
                guard let minP = lows.min(), let maxP = highs.max() else { return }
                let pad = max((maxP - minP) * 0.08, maxP * 0.0005)
                let lo = minP - pad
                let hi = maxP + pad
                let range = max(hi - lo, 0.0000001)
                func yFor(_ p: Double) -> CGFloat { size.height * (1 - CGFloat((p - lo) / range)) }
                let n = data.count
                let slot = size.width / CGFloat(n)
                let bw = min(slot * 0.62, 14)

                for (i, c) in data.enumerated() {
                    let x = slot * (CGFloat(i) + 0.5)
                    let up = c.close >= c.open
                    let col = up ? Pal.up : Pal.down
                    var wick = Path()
                    wick.move(to: CGPoint(x: x, y: yFor(c.high)))
                    wick.addLine(to: CGPoint(x: x, y: yFor(c.low)))
                    ctx.stroke(wick, with: .color(col), lineWidth: 1.3)
                    let yo = yFor(c.open), yc = yFor(c.close)
                    let top = min(yo, yc)
                    let h = max(abs(yo - yc), 1.2)
                    let rect = CGRect(x: x - bw / 2, y: top, width: bw, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(col))
                }

                func drawLine(_ arr: [Double?], _ color: Color, _ width: CGFloat) {
                    guard !arr.isEmpty else { return }
                    let tail = Array(arr.suffix(n))
                    var path = Path()
                    var started = false
                    for (i, v) in tail.enumerated() {
                        guard let v = v else { continue }
                        let x = slot * (CGFloat(i) + 0.5)
                        let y = yFor(v)
                        if !started { path.move(to: CGPoint(x: x, y: y)); started = true }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(path, with: .color(color), lineWidth: width)
                }
                drawLine(fast, Pal.accent.opacity(0.9), 1.6)
                drawLine(slow, Pal.sub.opacity(0.9), 1.6)

                // last price dashed line
                if let last = data.last {
                    let y = yFor(last.close)
                    var l = Path()
                    l.move(to: CGPoint(x: 0, y: y))
                    l.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(l, with: .color(Pal.text.opacity(0.25)),
                               style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
