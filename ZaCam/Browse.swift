import SwiftUI
import WebKit

/// An in-app web browser shown instead of the black screen while the camera records.
/// Leaving ZaCam for Safari/Facebook would make iOS stop the camera, so the whole web page lives inside the app,
/// on top of the still-recording camera preview. The 3-finger triple tap still stops/saves/closes — it is a gesture
/// on the web view itself (cancelsTouchesInView = false), so browsing keeps working underneath it.
final class WebController: NSObject, ObservableObject, WKNavigationDelegate {
    let web: WKWebView
    @Published var canBack = false
    @Published var loading = false
    var demo = false
    var onStop: () -> Void = {}
    private var started = false

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = true
    }

    func start() {
        if started { return }
        started = true
        if demo { web.loadHTMLString(Self.demoPage, baseURL: nil) }
        else { go("https://www.google.com") }
    }

    func go(_ s: String) {
        var t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let looksURL = t.contains(".") && !t.contains(" ")
        if !looksURL {
            let q = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t
            t = "https://www.google.com/search?q=\(q)"
        } else if !t.lowercased().hasPrefix("http") {
            t = "https://\(t)"
        }
        if let u = URL(string: t) { web.load(URLRequest(url: u)) }
    }

    func back() { if web.canGoBack { web.goBack() } }
    func reload() { if web.url != nil { web.reload() } else { start() } }

    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { loading = true }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loading = false; canBack = w.canGoBack }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { loading = false; canBack = w.canGoBack }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { loading = false }

    static let demoPage = """
    <!doctype html><html lang="ar" dir="rtl"><head><meta name="viewport" content="width=device-width,initial-scale=1">
    <style>body{font-family:-apple-system;background:#fff;margin:0;color:#111}
    .bar{display:flex;gap:8px;align-items:center;padding:14px;border-bottom:1px solid #eee}
    .logo{font-size:30px;font-weight:800}.b{color:#1a73e8}.r{color:#ea4335}.y{color:#fbbc05}.g{color:#34a853}
    .q{flex:1;border:1px solid #ddd;border-radius:22px;padding:12px 16px;color:#777}
    .card{margin:14px;padding:16px;border:1px solid #eee;border-radius:16px}
    h3{margin:0 0 6px}</style></head><body>
    <div class="bar"><span class="logo"><span class="b">G</span><span class="r">o</span><span class="y">o</span><span class="b">g</span><span class="g">l</span><span class="r">e</span></span>
    <div class="q">ابحث في جوجل…</div></div>
    <div class="card"><h3>تتصفّح والكاميرا تسجّل</h3><div style="color:#666">الصفحة تفتح جوّا ZaCam، والفيديو يُسجَّل تحتها.</div></div>
    <div class="card"><h3>فيسبوك · يوتيوب · جوجل</h3><div style="color:#666">أزرار سريعة فوق تنقلك لأي موقع.</div></div>
    </body></html>
    """
}

struct ZaWebView: UIViewRepresentable {
    let controller: WebController
    func makeCoordinator() -> Coord { Coord(controller.onStop) }
    func makeUIView(context: Context) -> WKWebView {
        let w = controller.web
        let g = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coord.fire))
        g.numberOfTapsRequired = 3
        g.numberOfTouchesRequired = 3
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = context.coordinator
        w.addGestureRecognizer(g)
        return w
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
    final class Coord: NSObject, UIGestureRecognizerDelegate {
        let stop: () -> Void
        init(_ s: @escaping () -> Void) { stop = s }
        @objc func fire() { stop() }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

struct BrowseView: View {
    @EnvironmentObject var m: CamModel
    @StateObject private var c = WebController()
    @State private var field = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { c.back() } label: { Image(systemName: "chevron.backward").font(.system(size: 18, weight: .semibold)) }
                    .disabled(!c.canBack).opacity(c.canBack ? 1 : 0.35)
                Button { c.reload() } label: {
                    Image(systemName: c.loading ? "xmark" : "arrow.clockwise").font(.system(size: 17, weight: .semibold))
                }
                TextField("بحث أو رابط", text: $field)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.webSearch).submitLabel(.go).focused($editing)
                    .foregroundColor(.white)
                    .onSubmit { c.go(field); editing = false }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color(white: 0.16)).cornerRadius(11)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
            .foregroundColor(.white)

            HStack(spacing: 8) {
                chip("Google", "https://www.google.com")
                chip("فيسبوك", "https://m.facebook.com")
                chip("يوتيوب", "https://m.youtube.com")
                Spacer()
            }
            .padding(.horizontal, 12).padding(.bottom, 8)

            ZaWebView(controller: c).ignoresSafeArea(edges: .bottom)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            c.demo = m.rec.demo || m.shot != nil
            c.onStop = { m.stopSaveClose() }
            c.start()
        }
    }

    func chip(_ title: String, _ url: String) -> some View {
        Button { field = ""; c.go(url) } label: {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(zaccent.opacity(0.85)))
        }
    }
}
