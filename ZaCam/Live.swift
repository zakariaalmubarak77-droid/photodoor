import Foundation
import Network
import UIKit

/// The Wi-Fi address of this phone (en0), e.g. "192.168.1.5". Empty when not on Wi-Fi.
func localIP() -> String {
    var candidates: [(String, String)] = []
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = ptr {
        let ifa = cur.pointee
        ptr = ifa.ifa_next
        guard let sa = ifa.ifa_addr else { continue }
        if Int32(sa.pointee.sa_family) != AF_INET { continue }
        let name = String(cString: ifa.ifa_name)
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let len = socklen_t(MemoryLayout<sockaddr_in>.size)
        if getnameinfo(sa, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) != 0 { continue }
        let ip = String(cString: host)
        if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") || ip.isEmpty { continue }
        candidates.append((name, ip))
    }
    freeifaddrs(first)
    if let wifi = candidates.first(where: { $0.0 == "en0" }) { return wifi.1 }
    if let en = candidates.first(where: { $0.0.hasPrefix("en") }) { return en.1 }
    if let lan = candidates.first(where: { $0.1.hasPrefix("192.168.") || $0.1.hasPrefix("10.") || $0.1.hasPrefix("172.") }) { return lan.1 }
    return ""
}

/// A tiny plain HTTP server (port 8081) that lets a second phone on the same Wi-Fi watch the camera live, in a browser.
/// No Bonjour — a plain listener needs no local-network permission (same as PhotoDoor's photo server on 8080).
/// It only ever serves the newest frame the recorder hands it; it never touches the Photos library or the saved video.
final class LiveServer {
    static let shared = LiveServer()
    let port: UInt16 = 8081

    /// Set to the owner's 4-digit code while a code lock is on, so the page needs `?k=<code>`; empty means open.
    var pin: String = ""
    /// True only while recording with live sharing on — the recorder fills frames only then.
    var streaming = false
    /// Called when the viewer on the other phone asks to change the zoom, in UI "×" units.
    var onZoom: (CGFloat) -> Void = { _ in }
    /// Called to set focus: a value < 0 means auto (continuous), 0…1 means locked from near (0) to far (1).
    var onFocus: (Double) -> Void = { _ in }
    /// The camera's zoom range in UI "×" units (set by the recorder), so the page's slider spans the real lenses.
    var zoomMinX: Double = 1
    var zoomMaxX: Double = 1

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "zacam.live", attributes: .concurrent)
    private let lock = NSLock()
    private var latest: Data?

    func setFrame(_ d: Data) { lock.lock(); latest = d; lock.unlock() }
    private func frame() -> Data? { lock.lock(); defer { lock.unlock() }; return latest }

    var address: String { let ip = localIP(); return ip.isEmpty ? "" : "http://\(ip):\(port)" }

    func start() {
        lock.lock(); let running = listener != nil; lock.unlock()
        if running { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                guard let self = self else { conn.cancel(); return }
                conn.start(queue: self.queue)
                self.read(conn, Data())
            }
            l.stateUpdateHandler = { [weak self] state in
                if case .failed = state { self?.clear() }
                if case .cancelled = state { self?.clear() }
            }
            lock.lock(); listener = l; lock.unlock()
            l.start(queue: queue)
        } catch { clear() }
    }

    func stop() {
        lock.lock(); let l = listener; listener = nil; latest = nil; lock.unlock()
        l?.cancel()
    }

    private func clear() { lock.lock(); listener = nil; lock.unlock() }

    // MARK: requests

    private func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self = self else { c.cancel(); return }
            var buf = buffer
            if let d = data { buf.append(d) }
            if let r = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf.subdata(in: buf.startIndex..<r.lowerBound), as: UTF8.self)
                self.handle(c, head)
            } else if isComplete || error != nil || buf.count > 16384 {
                c.cancel()
            } else {
                self.read(c, buf)
            }
        }
    }

    private func handle(_ c: NWConnection, _ head: String) {
        let first = (head.components(separatedBy: "\r\n").first ?? "").components(separatedBy: " ")
        guard first.count >= 2, first[0] == "GET" else { send(c, "405 Method Not Allowed", "text/plain", Data("GET".utf8)); return }
        let target = first[1]
        let path = target.components(separatedBy: "?").first ?? "/"
        var q: [String: String] = [:]
        if let qs = target.components(separatedBy: "?").dropFirst().first {
            for pair in qs.components(separatedBy: "&") {
                let kv = pair.components(separatedBy: "=")
                if kv.count == 2 { q[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
            }
        }
        let ok = pin.isEmpty || q["k"] == pin

        switch path {
        case "/f.jpg":
            guard ok else { send(c, "403 Forbidden", "text/plain", Data("no".utf8)); return }
            if let d = frame() {
                send(c, "200 OK", "image/jpeg", d, extra: ["Cache-Control: no-store"])
            } else {
                send(c, "503 Service Unavailable", "text/plain", Data("no frame".utf8))
            }
        case "/zoom":
            guard ok else { send(c, "403 Forbidden", "text/plain", Data("no".utf8)); return }
            if let v = q["v"], let f = Double(v) { onZoom(CGFloat(f)) }
            send(c, "200 OK", "text/plain", Data("ok".utf8))
        case "/focus":
            guard ok else { send(c, "403 Forbidden", "text/plain", Data("no".utf8)); return }
            if let v = q["v"] {
                if v == "a" { onFocus(-1) } else if let f = Double(v) { onFocus(f) }
            }
            send(c, "200 OK", "text/plain", Data("ok".utf8))
        case "/":
            if !ok { send(c, "200 OK", "text/html; charset=utf-8", Data(Self.login.utf8)); return }
            send(c, "200 OK", "text/html; charset=utf-8", Data(page(k: q["k"] ?? "").utf8))
        default:
            send(c, "404 Not Found", "text/plain", Data("404".utf8))
        }
    }

    private func send(_ c: NWConnection, _ status: String, _ type: String, _ body: Data, extra: [String] = []) {
        var h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        for e in extra { h += e + "\r\n" }
        h += "\r\n"
        var out = Data(h.utf8); out.append(body)
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: pages

    private func page(k: String) -> String {
        """
        <!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <title>ZaCam مباشر</title>
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
        #v{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;background:#000}
        #b{position:absolute;top:12px;right:12px;z-index:2;background:rgba(0,0,0,.55);color:#fff;
        font:600 14px -apple-system;padding:6px 12px;border-radius:20px;display:flex;align-items:center;gap:7px}
        .d{width:10px;height:10px;border-radius:50%;background:#e53;animation:p 1s infinite}
        @keyframes p{50%{opacity:.3}}
        #m{position:absolute;inset:0;display:none;align-items:center;justify-content:center;color:#888;font:500 17px -apple-system}
        #z{position:absolute;bottom:20px;left:16px;right:16px;z-index:2;display:flex;flex-direction:column;align-items:center;gap:10px}
        #zl{color:#fff;font:800 16px -apple-system;background:rgba(0,0,0,.55);padding:3px 14px;border-radius:14px}
        #zr{width:100%;max-width:520px;height:30px}
        #zp{display:flex;gap:8px}
        #zp button{font:700 15px -apple-system;color:#fff;background:rgba(0,0,0,.55);border:1px solid rgba(255,255,255,.25);
        padding:7px 13px;border-radius:12px}
        #zp button.on{background:#B128C7;border-color:#B128C7}
        #fz{display:flex;flex-direction:column;align-items:center;gap:8px;width:100%}
        #fl{color:#fff;font:700 14px -apple-system;background:rgba(0,0,0,.55);padding:3px 12px;border-radius:14px}
        #fr{width:100%;max-width:520px;height:30px;accent-color:#2ea0ff}
        #fp{display:flex;gap:8px}
        #fp button{font:700 14px -apple-system;color:#fff;background:rgba(0,0,0,.55);border:1px solid rgba(255,255,255,.25);
        padding:6px 13px;border-radius:12px}
        #fp button.on{background:#2ea0ff;border-color:#2ea0ff}
        </style></head><body>
        <div id="b"><span class="d"></span>مباشر</div>
        <img id="v"><div id="m">في انتظار الصورة…</div>
        <div id="z">
        <div id="fz"><span id="fl">التركيز: تلقائي</span>
        <input id="fr" type="range" min="0" max="1" step="0.02" value="1">
        <div id="fp"><button data-f="a">تلقائي</button><button data-f="1">بعيد</button></div></div>
        <div id="zl">1.0×</div>
        <input id="zr" type="range" min="\(String(format: "%.2f", zoomMinX))" max="\(String(format: "%.2f", zoomMaxX))" step="0.1" value="1">
        <div id="zp"></div></div>
        <script>
        var k="\(k)", minx=\(String(format: "%.2f", zoomMinX)), maxx=\(String(format: "%.2f", zoomMaxX));
        var v=document.getElementById('v'), m=document.getElementById('m');
        function tick(){var i=new Image();
        i.onload=function(){v.src=i.src;m.style.display='none';setTimeout(tick,90)};
        i.onerror=function(){m.style.display='flex';setTimeout(tick,600)};
        i.src='/f.jpg?k='+k+'&t='+Date.now();}
        tick();
        var zr=document.getElementById('zr'), zl=document.getElementById('zl'), zp=document.getElementById('zp');
        function lbl(x){zl.textContent=(+x).toFixed(1)+'×';}
        function mark(x){[].forEach.call(zp.children,function(b){b.className=Math.abs(b.dataset.v-x)<0.06?'on':'';});}
        function send(x){fetch('/zoom?k='+k+'&v='+x);}
        zr.oninput=function(){lbl(this.value);mark(this.value);send(this.value);};
        function go(x){x=Math.max(minx,Math.min(maxx,+x));zr.value=x;lbl(x);mark(x);send(x);}
        [0.5,1,2,3,5].forEach(function(val){if(val<minx-0.01||val>maxx+0.01)return;
        var b=document.createElement('button');b.textContent=val+'×';b.dataset.v=val;
        b.onclick=function(){go(val);};zp.appendChild(b);});
        go(1);
        var fr=document.getElementById('fr'), fl=document.getElementById('fl'), fp=document.getElementById('fp');
        function fmark(sel){[].forEach.call(fp.children,function(b){b.className=(b.dataset.f===sel)?'on':'';});}
        function fsend(val){fetch('/focus?k='+k+'&v='+val);}
        fr.oninput=function(){fl.textContent='التركيز: يدوي';fmark('');fsend((+this.value).toFixed(2));};
        [].forEach.call(fp.children,function(b){b.onclick=function(){
        if(b.dataset.f==='a'){fl.textContent='التركيز: تلقائي';fmark('a');fsend('a');}
        else{fr.value=1;fl.textContent='التركيز: بعيد';fmark('1');fsend('1');}};});
        fmark('a');
        </script></body></html>
        """
    }

    static let login = """
    <!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>ZaCam</title>
    <style>body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#111;
    font-family:-apple-system}form{text-align:center;color:#fff}
    input{font-size:22px;text-align:center;padding:12px;border-radius:12px;border:none;width:160px;letter-spacing:6px}
    button{margin-top:14px;font-size:18px;padding:12px 28px;border:none;border-radius:12px;background:#B128C7;color:#fff;font-weight:700}
    </style></head><body>
    <form onsubmit="location='/?k='+document.getElementById('c').value;return false">
    <div style="font-size:20px;font-weight:700;margin-bottom:16px">أدخل الرمز</div>
    <input id="c" inputmode="numeric" maxlength="4" autofocus><br><button>دخول</button>
    </form></body></html>
    """
}
