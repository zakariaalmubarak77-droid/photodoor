import SwiftUI
import UIKit

@main
struct TraderApp: App {
    @StateObject private var app = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.store)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

final class AppModel: ObservableObject {
    let store = Store()
    @Published var revealed = false
    @Published var askingPin = false
    let shot: String?

    init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-shot"), i + 1 < args.count { shot = args[i + 1] } else { shot = nil }
        #if targetEnvironment(simulator)
        Market.mock = true
        #endif
        if shot != nil { Market.mock = true }
        switch shot {
        case "calc", .none: revealed = false
        case "pin": store.pin = "1234"; revealed = false; askingPin = true
        default: revealed = true          // watchlist / detail / trade / settings
        }
    }

    // The 3-finger triple tap: hide if open, otherwise reveal (asking for the code first if set).
    func tripleTap() {
        if revealed { hide(); return }
        if store.pin.count == 4 { askingPin = true }
        else { withAnimation(.easeOut(duration: 0.25)) { revealed = true } }
    }
    func submitPin(_ p: String) -> Bool {
        if p == store.pin {
            askingPin = false
            withAnimation(.easeOut(duration: 0.25)) { revealed = true }
            return true
        }
        return false
    }
    func hide() {
        askingPin = false
        withAnimation(.easeOut(duration: 0.25)) { revealed = false }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        ZStack {
            CalculatorView()
            if app.revealed {
                TradingRoot().transition(.move(edge: .bottom)).zIndex(1)
            }
            if app.askingPin {
                RevealPinPad().zIndex(2)
            }
            // Window-level gesture: never blocks the calculator's own buttons.
            TripleTapInstaller { app.tripleTap() }
                .allowsHitTesting(false).frame(width: 0, height: 0)
        }
    }
}

// MARK: - The 3-finger triple tap, installed on the window so it never steals single taps.

struct TripleTapInstaller: UIViewRepresentable {
    let action: () -> Void
    func makeCoordinator() -> C { C(action) }
    func makeUIView(context: Context) -> PassView {
        let v = PassView(); v.coordinator = context.coordinator; return v
    }
    func updateUIView(_ uiView: PassView, context: Context) { context.coordinator.action = action }

    final class C: NSObject {
        var action: () -> Void
        init(_ a: @escaping () -> Void) { action = a }
        @objc func fire() { action() }
    }

    final class PassView: UIView {
        weak var coordinator: C?
        private var installed = false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard !installed, let w = window, let c = coordinator else { return }
            let g = UITapGestureRecognizer(target: c, action: #selector(C.fire))
            g.numberOfTapsRequired = 3
            g.numberOfTouchesRequired = 3
            g.cancelsTouchesInView = false
            w.addGestureRecognizer(g)
            installed = true
        }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    }
}

// MARK: - Code pad shown after the gesture when a lock is set.

struct RevealPinPad: View {
    @EnvironmentObject var app: AppModel
    @State private var entry = ""
    @State private var wrong = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            VStack(spacing: 24) {
                Text("أدخل الرمز").font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                HStack(spacing: 16) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle()
                            .strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5)
                            .background(Circle().fill(i < entry.count ? Color.white : .clear))
                            .frame(width: 18, height: 18)
                    }
                }
                .offset(x: wrong ? 10 : 0)
                VStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { r in
                        HStack(spacing: 24) {
                            ForEach(0..<3, id: \.self) { c in
                                key("\(r * 3 + c + 1)")
                            }
                        }
                    }
                    HStack(spacing: 24) {
                        Color.clear.frame(width: 72, height: 72)
                        key("0")
                        Button { if !entry.isEmpty { entry.removeLast() } } label: {
                            Image(systemName: "delete.left").font(.system(size: 22)).foregroundColor(.white)
                                .frame(width: 72, height: 72)
                        }
                    }
                }
                Button("إلغاء") { app.hide() }.foregroundColor(.white.opacity(0.7))
            }
        }
    }

    func key(_ d: String) -> some View {
        Button {
            guard entry.count < 4 else { return }
            entry += d
            if entry.count == 4 { check() }
        } label: {
            Text(d).font(.system(size: 28, weight: .semibold)).foregroundColor(.white)
                .frame(width: 72, height: 72)
                .background(Color.white.opacity(0.12)).clipShape(Circle())
        }
    }

    func check() {
        if app.submitPin(entry) { return }
        withAnimation(.default) { wrong = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            wrong = false; entry = ""
        }
    }
}

// MARK: - The disguise: a plain, working calculator.

final class CalcModel: ObservableObject {
    @Published var display = "0"
    private var acc: Double?
    private var op: String?
    private var typing = false

    func tap(_ k: String) {
        switch k {
        case "0","1","2","3","4","5","6","7","8","9": digit(k)
        case ".": dot()
        case "C": clearAll()
        case "±": negate()
        case "%": percent()
        case "+","−","×","÷": setOp(k)
        case "=": equals()
        default: break
        }
    }

    private var value: Double { Double(display) ?? 0 }

    private func digit(_ d: String) {
        if typing {
            if display == "0" { display = d } else if display.count < 12 { display += d }
        } else {
            display = d; typing = true
        }
    }
    private func dot() {
        if !typing { display = "0."; typing = true; return }
        if !display.contains(".") { display += "." }
    }
    private func clearAll() { display = "0"; acc = nil; op = nil; typing = false }
    private func negate() { if display.hasPrefix("-") { display.removeFirst() } else if display != "0" { display = "-" + display } }
    private func percent() { display = trim(value / 100); typing = false }

    private func setOp(_ o: String) {
        if op != nil, typing { equals() }
        acc = value; op = o; typing = false
    }
    private func equals() {
        guard let o = op, let a = acc else { return }
        let b = value
        var r = 0.0
        switch o {
        case "+": r = a + b
        case "−": r = a - b
        case "×": r = a * b
        case "÷": r = b == 0 ? 0 : a / b
        default: break
        }
        display = trim(r); op = nil; acc = nil; typing = false
    }
    private func trim(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1e12 { return String(Int(v)) }
        return String(format: "%.6g", v)
    }
}

struct CalculatorView: View {
    @StateObject private var m = CalcModel()
    private let rows: [[String]] = [
        ["C","±","%","÷"],
        ["7","8","9","×"],
        ["4","5","6","−"],
        ["1","2","3","+"],
        ["0",".","="]
    ]

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 12
            let side = (geo.size.width - gap * 5) / 4
            VStack(spacing: gap) {
                Spacer()
                HStack {
                    Spacer()
                    Text(m.display)
                        .font(.system(size: 64, weight: .light, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.4)
                }
                .padding(.horizontal, 20).padding(.bottom, 8)
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(rows[r], id: \.self) { k in
                            CalcKey(label: k, side: side, wide: k == "0")
                                .onTapGesture { m.tap(k) }
                        }
                    }
                }
            }
            .padding(.horizontal, gap)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .background(Color.black.ignoresSafeArea())
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct CalcKey: View {
    let label: String
    let side: CGFloat
    var wide = false
    private var isOp: Bool { ["÷","×","−","+","="].contains(label) }
    private var isTop: Bool { ["C","±","%"].contains(label) }
    private var bg: Color {
        if isOp { return Color(red: 1.0, green: 0.58, blue: 0.0) }
        if isTop { return Color(white: 0.35) }
        return Color(white: 0.2)
    }
    private var fg: Color { isTop ? .black : .white }

    var body: some View {
        Text(label)
            .font(.system(size: 30, weight: .medium))
            .foregroundColor(fg)
            .frame(width: wide ? side * 2 + 12 : side, height: side)
            .background(bg)
            .clipShape(wide ? AnyShape(Capsule()) : AnyShape(Circle()))
    }
}
