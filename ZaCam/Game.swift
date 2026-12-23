import SwiftUI
import UIKit

enum GameKind: Int { case bubbles = 0, numbers = 1 }
enum SwipeDir { case up, down, left, right }

// MARK: - Dispatch

/// Shown as a cover while recording. The two games take their input from the gesture layer
/// (`CamModel.gameTap` / `gameSwipe`), so no touch ever reveals the camera.
struct GameView: View {
    @EnvironmentObject var m: CamModel
    var body: some View {
        Group {
            if m.gameKind == .numbers { Numbers2048View() } else { BubbleGameView() }
        }
    }
}

// MARK: - Bubble popping game

final class BubbleGame {
    static let shared = BubbleGame()

    struct Bubble { var x, y, r, vy: CGFloat; var color, kind: Int; var phase: CGFloat }
    struct Pop { var x, y, r: CGFloat; var t: Double; var color: Color; var label: String }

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
            over = true; overAt = clock; bubbles = []
            if score > best { best = score; UserDefaults.standard.set(best, forKey: "zacamBest") }
        }
    }

    func touch(_ p: CGPoint) {
        if over { if clock - overAt > 0.7 { restart() }; return }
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

struct BubbleGameView: View {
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

// MARK: - 2048 numbers game (swipe)

final class Numbers2048: ObservableObject {
    static let shared = Numbers2048()
    @Published var grid = [[Int]](repeating: [Int](repeating: 0, count: 4), count: 4)
    @Published var score = 0
    @Published var best = UserDefaults.standard.integer(forKey: "zacamBest2048")
    @Published var over = false
    @Published var won = false

    func restart() {
        grid = [[Int]](repeating: [Int](repeating: 0, count: 4), count: 4)
        score = 0; over = false; won = false
        spawn(); spawn()
    }

    func swipe(_ d: SwipeDir) {
        if over { return }
        let before = grid
        switch d {
        case .left:  for r in 0..<4 { grid[r] = merge(grid[r]) }
        case .right: for r in 0..<4 { grid[r] = Array(merge(Array(grid[r].reversed())).reversed()) }
        case .up:    for c in 0..<4 { writeCol(c, merge(col(c))) }
        case .down:  for c in 0..<4 { writeCol(c, Array(merge(Array(col(c).reversed())).reversed())) }
        }
        if grid != before {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            spawn()
            if score > best { best = score; UserDefaults.standard.set(best, forKey: "zacamBest2048") }
            if isStuck() { over = true }
        }
    }

    private func col(_ c: Int) -> [Int] { (0..<4).map { grid[$0][c] } }
    private func writeCol(_ c: Int, _ v: [Int]) { for r in 0..<4 { grid[r][c] = v[r] } }

    private func merge(_ line: [Int]) -> [Int] {
        let a = line.filter { $0 != 0 }
        var out: [Int] = []
        var i = 0
        while i < a.count {
            if i + 1 < a.count && a[i] == a[i + 1] {
                let v = a[i] * 2; out.append(v); score += v
                if v == 2048 { won = true }
                i += 2
            } else { out.append(a[i]); i += 1 }
        }
        while out.count < 4 { out.append(0) }
        return out
    }

    private func spawn() {
        var empty: [(Int, Int)] = []
        for r in 0..<4 { for c in 0..<4 where grid[r][c] == 0 { empty.append((r, c)) } }
        guard let cell = empty.randomElement() else { return }
        grid[cell.0][cell.1] = Int.random(in: 0..<10) == 0 ? 4 : 2
    }

    private func isStuck() -> Bool {
        for r in 0..<4 { for c in 0..<4 {
            if grid[r][c] == 0 { return false }
            if c + 1 < 4 && grid[r][c] == grid[r][c + 1] { return false }
            if r + 1 < 4 && grid[r][c] == grid[r + 1][c] { return false }
        } }
        return true
    }

    static func color(_ v: Int) -> (Color, Color) {
        switch v {
        case 2:    return (Color(white: 0.30), .white)
        case 4:    return (Color(red: 0.36, green: 0.30, blue: 0.52), .white)
        case 8:    return (Color(red: 0.55, green: 0.30, blue: 0.70), .white)
        case 16:   return (Color(red: 0.72, green: 0.25, blue: 0.72), .white)
        case 32:   return (Color(red: 0.90, green: 0.28, blue: 0.55), .white)
        case 64:   return (Color(red: 0.97, green: 0.42, blue: 0.30), .white)
        case 128:  return (Color(red: 0.98, green: 0.60, blue: 0.20), .white)
        case 256:  return (Color(red: 0.98, green: 0.72, blue: 0.14), .white)
        case 512:  return (Color(red: 0.95, green: 0.80, blue: 0.10), .black)
        case 1024: return (Color(red: 0.55, green: 0.85, blue: 0.35), .white)
        default:   return (Color(red: 0.20, green: 0.80, blue: 0.55), .white)
        }
    }
}

struct Numbers2048View: View {
    @ObservedObject var g = Numbers2048.shared
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.07, blue: 0.14), Color(red: 0.14, green: 0.08, blue: 0.20)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("٢٠٤٨").font(.system(size: 30, weight: .heavy)).foregroundColor(.white)
                        Text("اسحب لتجمع الأرقام").font(.system(size: 13)).foregroundColor(Color(white: 0.7))
                    }
                    Spacer()
                    score("النقاط", g.score)
                    score("الأفضل", g.best)
                }
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    board(side)
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text(g.won ? "وصلت ٢٠٤٨! 🎉 كمّل أكثر." : "اسحب ← → ↑ ↓ لدمج المتشابه")
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(Color(white: 0.75))
            }
            .padding(22).padding(.top, 50)

            if g.over {
                Color.black.opacity(0.55).ignoresSafeArea()
                VStack(spacing: 14) {
                    Text("انتهت اللعبة").font(.system(size: 32, weight: .heavy)).foregroundColor(.white)
                    Text("نقاطك \(g.score)").font(.system(size: 22, weight: .bold)).foregroundColor(zaccent)
                    Text("المس الشاشة لتبدأ من جديد").font(.system(size: 16)).foregroundColor(Color(white: 0.8))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { if g.grid.flatMap({ $0 }).allSatisfy({ $0 == 0 }) { g.restart() } }
    }

    func score(_ title: String, _ v: Int) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundColor(Color(white: 0.7))
            Text("\(v)").font(.system(size: 20, weight: .heavy).monospacedDigit()).foregroundColor(.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
    }

    func board(_ side: CGFloat) -> some View {
        let gap: CGFloat = 10
        let cell = (side - gap * 5) / 4
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.06))
            ForEach(0..<4, id: \.self) { r in
                ForEach(0..<4, id: \.self) { c in
                    let v = g.grid[r][c]
                    let colors = Numbers2048.color(v)
                    RoundedRectangle(cornerRadius: 12)
                        .fill(v == 0 ? Color.white.opacity(0.05) : colors.0)
                        .overlay(
                            Text(v == 0 ? "" : "\(v)")
                                .font(.system(size: v >= 1000 ? 26 : 32, weight: .heavy))
                                .minimumScaleFactor(0.5).foregroundColor(colors.1)
                        )
                        .frame(width: cell, height: cell)
                        .offset(x: gap + CGFloat(c) * (cell + gap), y: gap + CGFloat(r) * (cell + gap))
                        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: v)
                }
            }
        }
    }
}
