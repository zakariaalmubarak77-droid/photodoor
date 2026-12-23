import SwiftUI
import UIKit

/// A small bubble-popping game shown instead of the black screen while the camera records.
/// Touches arrive from the full-screen `ThreeFingerTap` layer (window coordinates), so the stop gesture keeps working.
final class BubbleGame {
    static let shared = BubbleGame()

    struct Bubble {
        var x: CGFloat, y: CGFloat, r: CGFloat, vy: CGFloat
        var color: Int
        var kind: Int          // 0 normal, 1 gold (+5), 2 bomb (do not touch)
        var phase: CGFloat
    }
    struct Pop { var x: CGFloat, y: CGFloat, r: CGFloat, t: Double, color: Color, label: String }

    private(set) var bubbles: [Bubble] = []
    private(set) var pops: [Pop] = []
    private(set) var score = 0
    private(set) var lives = 3
    private(set) var best = UserDefaults.standard.integer(forKey: "zacamBest")
    private(set) var over = false
    private(set) var clock = 0.0
    private var overAt = 0.0
    private var last = 0.0
    private var nextSpawn = 0.6
    private var size = CGSize(width: 390, height: 844)

    static let palette: [(Color, Color)] = [
        (Color(red: 1.00, green: 0.62, blue: 0.80), Color(red: 0.93, green: 0.22, blue: 0.52)),
        (Color(red: 0.62, green: 0.85, blue: 1.00), Color(red: 0.16, green: 0.52, blue: 0.95)),
        (Color(red: 0.70, green: 1.00, blue: 0.78), Color(red: 0.13, green: 0.72, blue: 0.42)),
        (Color(red: 0.86, green: 0.70, blue: 1.00), Color(red: 0.69, green: 0.16, blue: 0.78)),
        (Color(red: 1.00, green: 0.80, blue: 0.58), Color(red: 0.97, green: 0.48, blue: 0.13)),
        (Color(red: 0.62, green: 0.96, blue: 0.96), Color(red: 0.05, green: 0.66, blue: 0.72))
    ]

    func restart() {
        bubbles = []; pops = []
        score = 0; lives = 3; over = false
        nextSpawn = clock + 0.5
    }

    func step(now: Double, size: CGSize) {
        self.size = size
        let dt = last > 0 ? min(max(now - last, 0), 0.05) : 0
        last = now
        clock += dt
        pops.removeAll { clock - $0.t > 0.45 }
        if over { return }

        if clock >= nextSpawn {
            spawn()
            nextSpawn = clock + max(0.95 - Double(score) * 0.012, 0.32) * Double.random(in: 0.8...1.2)
        }
        var lost = 0
        for i in bubbles.indices { bubbles[i].y -= bubbles[i].vy * CGFloat(dt) }
        bubbles.removeAll { b in
            guard b.y < -b.r else { return false }
            if b.kind == 0 { lost += 1 }
            return true
        }
        if lost > 0 { loseLife(lost) }
    }

    private func spawn() {
        let speed = min(120 + CGFloat(score) * 3, 420)
        let r = CGFloat.random(in: 30...46)
        let roll = Int.random(in: 0..<100)
        let kind = roll < 7 ? 1 : (roll < 22 && score >= 5 ? 2 : 0)
        let w = max(size.width, 2 * r + 20)
        bubbles.append(Bubble(x: .random(in: (r + 8)...(w - r - 8)), y: size.height + r, r: r,
                              vy: speed * .random(in: 0.85...1.2), color: Int.random(in: 0..<BubbleGame.palette.count),
                              kind: kind, phase: .random(in: 0...6.28)))
    }

    private func loseLife(_ n: Int) {
        lives = max(lives - n, 0)
        if lives == 0 {
            over = true
            overAt = clock
            bubbles = []
            if score > best { best = score; UserDefaults.standard.set(best, forKey: "zacamBest") }
        }
    }

    /// A finger touched the screen at `p` (window coordinates).
    func touch(_ p: CGPoint) {
        if over {
            if clock - overAt > 0.7 { restart() }
            return
        }
        guard let i = bubbles.indices.reversed().first(where: {
            hypot(bubbles[$0].x - p.x, bubbles[$0].y - p.y) <= bubbles[$0].r + 14
        }) else { return }
        let b = bubbles.remove(at: i)
        switch b.kind {
        case 2:
            pops.append(Pop(x: b.x, y: b.y, r: b.r, t: clock, color: .red, label: "✕"))
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            loseLife(1)
        case 1:
            score += 5
            pops.append(Pop(x: b.x, y: b.y, r: b.r, t: clock, color: .yellow, label: "+5"))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        default:
            score += 1
            pops.append(Pop(x: b.x, y: b.y, r: b.r, t: clock, color: BubbleGame.palette[b.color].1, label: ""))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

struct GameView: View {
    private let game = BubbleGame.shared

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                game.step(now: tl.date.timeIntervalSinceReferenceDate, size: size)
                draw(&ctx, size)
            }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { game.restart() }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let full = CGRect(origin: .zero, size: size)
        ctx.fill(Path(full), with: .linearGradient(
            Gradient(colors: [Color(red: 0.07, green: 0.06, blue: 0.16), Color(red: 0.16, green: 0.07, blue: 0.24)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

        for b in game.bubbles {
            let x = b.x + sin(CGFloat(game.clock) * 2 + b.phase) * 6
            let rect = CGRect(x: x - b.r, y: b.y - b.r, width: b.r * 2, height: b.r * 2)
            let circle = Path(ellipseIn: rect)
            let colors: (Color, Color)
            switch b.kind {
            case 1: colors = (Color(red: 1, green: 0.95, blue: 0.6), Color(red: 0.95, green: 0.68, blue: 0.05))
            case 2: colors = (Color(white: 0.42), Color(white: 0.10))
            default: colors = BubbleGame.palette[b.color]
            }
            ctx.fill(circle, with: .radialGradient(Gradient(colors: [colors.0, colors.1]),
                                                   center: CGPoint(x: x - b.r * 0.3, y: b.y - b.r * 0.35),
                                                   startRadius: 2, endRadius: b.r * 1.25))
            if b.kind == 2 {
                ctx.stroke(circle, with: .color(.red), lineWidth: 3)
                ctx.draw(Text("✕").font(.system(size: b.r * 0.9, weight: .heavy)).foregroundColor(.red), at: CGPoint(x: x, y: b.y))
            } else {
                let shine = CGRect(x: x - b.r * 0.55, y: b.y - b.r * 0.62, width: b.r * 0.42, height: b.r * 0.28)
                ctx.fill(Path(ellipseIn: shine), with: .color(.white.opacity(0.55)))
                if b.kind == 1 {
                    ctx.draw(Text("★").font(.system(size: b.r * 0.9, weight: .bold)).foregroundColor(.white), at: CGPoint(x: x, y: b.y))
                }
            }
        }

        for p in game.pops {
            let k = CGFloat((game.clock - p.t) / 0.45)
            let r = p.r * (1 + k * 0.8)
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                       with: .color(p.color.opacity(Double(1 - k))), lineWidth: 4 * (1 - k) + 1)
            if !p.label.isEmpty {
                ctx.draw(Text(p.label).font(.system(size: 26, weight: .heavy)).foregroundColor(p.color.opacity(Double(1 - k))),
                         at: CGPoint(x: p.x, y: p.y - k * 30))
            }
        }

        // Score, lives, best.
        ctx.draw(Text("\(game.score)").font(.system(size: 46, weight: .heavy).monospacedDigit()).foregroundColor(.white),
                 at: CGPoint(x: size.width / 2, y: 92))
        let hearts = String(repeating: "♥", count: game.lives) + String(repeating: "♡", count: 3 - game.lives)
        ctx.draw(Text(hearts).font(.system(size: 24, weight: .bold)).foregroundColor(Color(red: 1, green: 0.3, blue: 0.4)),
                 at: CGPoint(x: size.width - 58, y: 92))
        ctx.draw(Text("الأفضل \(game.best)").font(.system(size: 15, weight: .semibold)).foregroundColor(Color(white: 0.7)),
                 at: CGPoint(x: 58, y: 92))

        if game.over {
            ctx.fill(Path(full), with: .color(.black.opacity(0.45)))
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            ctx.draw(Text("انتهت اللعبة").font(.system(size: 34, weight: .heavy)).foregroundColor(.white), at: CGPoint(x: c.x, y: c.y - 60))
            ctx.draw(Text("نقاطك \(game.score)").font(.system(size: 24, weight: .bold)).foregroundColor(zaccent), at: c)
            ctx.draw(Text("المس الشاشة لتلعب من جديد").font(.system(size: 17)).foregroundColor(Color(white: 0.8)), at: CGPoint(x: c.x, y: c.y + 50))
        } else if game.score == 0 && game.clock < 6 {
            ctx.draw(Text("فرقع البالونات قبل ما تهرب، وابعد عن ✕").font(.system(size: 16, weight: .semibold)).foregroundColor(Color(white: 0.8)),
                     at: CGPoint(x: size.width / 2, y: 140))
        }
    }
}
