import SwiftUI

struct Quote { let price: Double; let changePct: Double; let tone: Int }

final class Store: ObservableObject {
    @Published var instruments: [Instrument]
    @Published var quotes: [String: Quote] = [:]
    @Published var loadingList = false
    @Published var pin: String { didSet { UserDefaults.standard.set(pin, forKey: "trader.pin") } }
    @Published var balance: Double { didSet { UserDefaults.standard.set(balance, forKey: "trader.balance") } }
    @Published var riskPct: Double { didSet { UserDefaults.standard.set(riskPct, forKey: "trader.risk") } }

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "trader.instruments"),
           let arr = try? JSONDecoder().decode([Instrument].self, from: data), !arr.isEmpty {
            instruments = arr
        } else {
            instruments = Instrument.defaults
        }
        pin = d.string(forKey: "trader.pin") ?? ""
        let b = d.double(forKey: "trader.balance"); balance = b > 0 ? b : 1000
        let r = d.double(forKey: "trader.risk");    riskPct = r > 0 ? r : 1
    }

    func saveInstruments() {
        if let data = try? JSONEncoder().encode(instruments) {
            UserDefaults.standard.set(data, forKey: "trader.instruments")
        }
    }
    func add(_ ins: Instrument) {
        guard !instruments.contains(where: { $0.symbol == ins.symbol }) else { return }
        instruments.append(ins); saveInstruments()
        Task { await refresh(ins) }
    }
    func remove(_ ins: Instrument) {
        instruments.removeAll { $0.symbol == ins.symbol }; saveInstruments()
        quotes[ins.symbol] = nil
    }

    @MainActor func refresh(_ ins: Instrument) async {
        if let res = await Market.fetch(ins.symbol, .d1) {
            let pct = res.prevClose != 0 ? (res.price - res.prevClose) / res.prevClose * 100 : 0
            let a = Analyzer.run(res.candles)
            quotes[ins.symbol] = Quote(price: res.price, changePct: pct, tone: a.tone)
        }
    }
    @MainActor func refreshAll() async {
        loadingList = true
        for ins in instruments { await refresh(ins) }
        loadingList = false
    }
}

// MARK: - Markets tab

struct TradingRoot: View {
    @EnvironmentObject var app: AppModel
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            WatchlistView().tabItem { Label("الأسواق", systemImage: "chart.line.uptrend.xyaxis") }.tag(0)
            SettingsView().tabItem { Label("الإعدادات", systemImage: "gearshape.fill") }.tag(1)
        }
        .tint(Pal.accent)
        .onAppear { if app.shot == "settings" { tab = 1 } }
    }
}

struct WatchlistView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: Store
    @State private var path: [Instrument] = []
    @State private var showAdd = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(store.instruments) { ins in
                        NavigationLink(value: ins) { row(ins) }.buttonStyle(.plain)
                    }
                    Button { showAdd = true } label: {
                        Label("إضافة سوق", systemImage: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Pal.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                }
                .padding(16)
            }
            .background(Pal.bg.ignoresSafeArea())
            .navigationTitle("الأسواق")
            .navigationDestination(for: Instrument.self) { ins in
                DetailView(instrument: ins, autoTrade: app.shot == "trade")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { app.hide() } label: { Image(systemName: "eye.slash").foregroundColor(Pal.sub) }
                }
            }
            .refreshable { await store.refreshAll() }
        }
        .task {
            await store.refreshAll()
            if (app.shot == "detail" || app.shot == "trade"), let first = store.instruments.first, path.isEmpty {
                path = [first]
            }
        }
        .sheet(isPresented: $showAdd) { AddSheet().environmentObject(store) }
    }

    func row(_ ins: Instrument) -> some View {
        let q = store.quotes[ins.symbol]
        return Card {
            HStack {
                Image(systemName: toneIcon(q?.tone ?? 0))
                    .foregroundColor(toneColor(q?.tone ?? 0))
                    .frame(width: 34, height: 34)
                    .background(toneColor(q?.tone ?? 0).opacity(0.12))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(ins.name).font(.system(size: 17, weight: .bold)).foregroundColor(Pal.text)
                    Text(ins.symbol).font(.system(size: 12)).foregroundColor(Pal.sub)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    if let q = q {
                        Text(fmtPrice(q.price)).font(.system(size: 16, weight: .bold)).foregroundColor(Pal.text)
                        Text(fmtSigned(q.changePct) + "%")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(q.changePct >= 0 ? Pal.up : Pal.down)
                    } else {
                        Text("—").foregroundColor(Pal.sub)
                    }
                }
            }
        }
    }
}

func toneIcon(_ t: Int) -> String {
    switch t {
    case 2: return "arrow.up.forward"
    case 1: return "arrow.up.right"
    case -1: return "arrow.down.right"
    case -2: return "arrow.down.forward"
    default: return "minus"
    }
}

// MARK: - One market: chart + analysis

struct DetailView: View {
    let instrument: Instrument
    var autoTrade = false
    @EnvironmentObject var store: Store
    @State private var tf: TF = .h1
    @State private var candles: [Candle] = []
    @State private var analysis: Analysis?
    @State private var price: Double = 0
    @State private var changePct: Double = 0
    @State private var fast: [Double?] = []
    @State private var slow: [Double?] = []
    @State private var loading = true
    @State private var showTrade = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                tfRow
                chartCard
                if let a = analysis { biasCard(a); reasonsCard(a); numbersCard(a) }
                Text("تحليل آلي للمؤشرات الفنية — مش توصية بالشراء أو البيع، ولا ضمان. القرار قرارك.")
                    .font(.system(size: 12)).foregroundColor(Pal.sub)
                    .multilineTextAlignment(.center).padding(.top, 4)
            }
            .padding(16)
        }
        .background(Pal.bg.ignoresSafeArea())
        .navigationTitle(instrument.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: tf) { await load() }
        .sheet(isPresented: $showTrade) {
            if let a = analysis {
                TradeSheet(instrument: instrument, price: price, atr: a.atr ?? price * 0.01,
                           startBuy: a.tone >= 0)
                    .environmentObject(store)
            }
        }
        .onChange(of: loading) { l in
            if !l, autoTrade, analysis != nil, !showTrade { showTrade = true }
        }
    }

    var header: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(instrument.name).font(.system(size: 20, weight: .bold)).foregroundColor(Pal.text)
                    Text(instrument.symbol).font(.system(size: 12)).foregroundColor(Pal.sub)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 4) {
                    Text(loading && price == 0 ? "…" : fmtPrice(price))
                        .font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.text)
                    Text(fmtSigned(changePct) + "%")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(changePct >= 0 ? Pal.up : Pal.down)
                }
            }
        }
    }

    var tfRow: some View {
        HStack(spacing: 8) {
            ForEach(TF.allCases) { t in
                Button { tf = t } label: { Pill(text: t.label, on: tf == t) }.buttonStyle(.plain)
            }
        }
    }

    var chartCard: some View {
        Card(pad: 10) {
            VStack(spacing: 6) {
                CandleChart(candles: candles, fast: fast, slow: slow)
                    .frame(height: 230)
                    .opacity(candles.isEmpty ? 0 : 1)
                    .overlay { if candles.isEmpty { ProgressView() } }
                HStack(spacing: 14) {
                    legendDot(Pal.accent, "متوسط ٢٠")
                    legendDot(Pal.sub, "متوسط ٥٠")
                    Spacer()
                }
            }
        }
    }

    func legendDot(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).font(.system(size: 11)).foregroundColor(Pal.sub)
        }
    }

    func biasCard(_ a: Analysis) -> some View {
        Card {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("الميل الفني").font(.system(size: 13)).foregroundColor(Pal.sub)
                        Text(a.label).font(.system(size: 24, weight: .heavy)).foregroundColor(toneColor(a.tone))
                    }
                    Spacer()
                    Image(systemName: toneIcon(a.tone))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(toneColor(a.tone))
                        .frame(width: 56, height: 56)
                        .background(toneColor(a.tone).opacity(0.12)).clipShape(Circle())
                }
                Button { showTrade = true } label: {
                    Label("ابنِ صفقة من هذا التحليل", systemImage: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Pal.accent).clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    func reasonsCard(_ a: Analysis) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("ليش؟").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.text)
                ForEach(a.reasons) { r in
                    HStack(alignment: .top, spacing: 8) {
                        Text(r.text).font(.system(size: 14)).foregroundColor(Pal.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Circle().fill(r.up == 1 ? Pal.up : (r.up == -1 ? Pal.down : Pal.sub))
                            .frame(width: 8, height: 8).padding(.top, 6)
                    }
                }
            }
        }
    }

    func numbersCard(_ a: Analysis) -> some View {
        Card {
            HStack {
                chip("RSI", a.rsi == nil ? "—" : "\(Int(a.rsi!.rounded()))")
                Spacer()
                chip("متوسط ٥٠", a.ema50 == nil ? "—" : fmtPrice(a.ema50!))
                Spacer()
                chip("متوسط ٢٠٠", a.ema200 == nil ? "—" : fmtPrice(a.ema200!))
            }
        }
    }

    func chip(_ t: String, _ v: String) -> some View {
        VStack(spacing: 4) {
            Text(t).font(.system(size: 12)).foregroundColor(Pal.sub)
            Text(v).font(.system(size: 16, weight: .bold)).foregroundColor(Pal.text)
        }
    }

    @MainActor func load() async {
        loading = true
        if let res = await Market.fetch(instrument.symbol, tf) {
            candles = res.candles
            price = res.price
            changePct = res.prevClose != 0 ? (res.price - res.prevClose) / res.prevClose * 100 : 0
            let closes = res.candles.map { $0.close }
            fast = Ind.ema(closes, 20)
            slow = Ind.ema(closes, 50)
            analysis = Analyzer.run(res.candles)
        }
        loading = false
    }
}

// MARK: - Trade builder

struct TradeSheet: View {
    let instrument: Instrument
    let price: Double
    let atr: Double
    let startBuy: Bool
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var buy = true
    @State private var atrMult: Double = 1.5
    @State private var balanceText = ""
    @State private var riskText = ""

    var plan: TradePlan {
        let bal = Double(balanceText) ?? store.balance
        let risk = Double(riskText) ?? store.riskPct
        return buildPlan(price: price, atr: atr, buy: buy, atrMult: atrMult, balance: bal, riskPct: risk)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Card {
                        HStack(spacing: 10) {
                            dirButton("بيع", false)
                            dirButton("شراء", true)
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            field("رأس المال ($)", $balanceText, String(Int(store.balance)))
                            field("نسبة المخاطرة بالصفقة (%)", $riskText, String(format: "%g", store.riskPct))
                            VStack(alignment: .leading, spacing: 6) {
                                Text("بُعد وقف الخسارة = \(String(format: "%.1f", atrMult))× التذبذب (ATR)")
                                    .font(.system(size: 13)).foregroundColor(Pal.sub)
                                Slider(value: $atrMult, in: 1...3, step: 0.5).tint(Pal.accent)
                            }
                        }
                    }
                    planCard
                    Text("أرقام إرشادية من المؤشرات — مش توصية ولا ضمان ربح. تحكّم بحجمك ومخاطرتك.")
                        .font(.system(size: 12)).foregroundColor(Pal.sub)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Pal.bg.ignoresSafeArea())
            .navigationTitle("صفقة \(instrument.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("تم") { dismiss() } } }
        }
        .onAppear { buy = startBuy }
    }

    func dirButton(_ t: String, _ isBuy: Bool) -> some View {
        Button { buy = isBuy } label: {
            Text(t).font(.system(size: 17, weight: .bold))
                .foregroundColor(buy == isBuy ? .white : Pal.text)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(buy == isBuy ? (isBuy ? Pal.up : Pal.down) : Pal.tile)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    func field(_ label: String, _ text: Binding<String>, _ placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13)).foregroundColor(Pal.sub)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.leading)
                .font(.system(size: 17, weight: .semibold))
                .padding(10).background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    var planCard: some View {
        let p = plan
        return Card {
            VStack(spacing: 10) {
                planRow("الدخول", fmtPrice(p.entry), Pal.text)
                Divider().background(Pal.line)
                planRow("وقف الخسارة", fmtPrice(p.stop), Pal.down)
                planRow("هدف ١ (1:1)", fmtPrice(p.tps[0]), Pal.up)
                planRow("هدف ٢ (1:2)", fmtPrice(p.tps[1]), Pal.up)
                planRow("هدف ٣ (1:3)", fmtPrice(p.tps[2]), Pal.up)
                Divider().background(Pal.line)
                planRow("المبلغ المخاطر به", "$" + String(format: "%.2f", p.riskAmount), Pal.text)
                planRow("الحجم التقريبي", String(format: "%.2f", p.units) + " وحدة", Pal.text)
            }
        }
    }

    func planRow(_ t: String, _ v: String, _ c: Color) -> some View {
        HStack {
            Text(t).font(.system(size: 15)).foregroundColor(Pal.sub)
            Spacer()
            Text(v).font(.system(size: 16, weight: .bold)).foregroundColor(c)
        }
    }
}

// MARK: - Add market

struct AddSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var symbol = ""
    @State private var name = ""

    let suggestions: [Instrument] = [
        Instrument(symbol: "XAGUSD=X", name: "الفضة"),
        Instrument(symbol: "ETH-USD",  name: "إيثيريوم"),
        Instrument(symbol: "^GSPC",    name: "ستاندرد آند بورز ٥٠٠"),
        Instrument(symbol: "AAPL",     name: "آبل"),
        Instrument(symbol: "NVDA",     name: "نفيديا"),
        Instrument(symbol: "USDCAD=X", name: "دولار / كندي"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("أضف برمز ياهو فاينانس").font(.system(size: 14, weight: .bold)).foregroundColor(Pal.text)
                            TextField("الرمز مثل EURUSD=X", text: $symbol)
                                .autocorrectionDisabled().textInputAutocapitalization(.characters)
                                .multilineTextAlignment(.leading)
                                .padding(10).background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 12))
                            TextField("الاسم بالعربي", text: $name)
                                .multilineTextAlignment(.leading)
                                .padding(10).background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 12))
                            Button {
                                let s = symbol.trimmingCharacters(in: .whitespaces)
                                guard !s.isEmpty else { return }
                                store.add(Instrument(symbol: s, name: name.isEmpty ? s : name))
                                dismiss()
                            } label: {
                                Text("إضافة").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(Pal.accent).clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("أو اختر جاهز").font(.system(size: 14, weight: .bold)).foregroundColor(Pal.text)
                            ForEach(suggestions) { ins in
                                Button { store.add(ins); dismiss() } label: {
                                    HStack {
                                        Image(systemName: "plus.circle.fill").foregroundColor(Pal.accent)
                                        Spacer()
                                        VStack(alignment: .leading) {
                                            Text(ins.name).foregroundColor(Pal.text).font(.system(size: 15, weight: .semibold))
                                            Text(ins.symbol).foregroundColor(Pal.sub).font(.system(size: 11))
                                        }
                                    }.padding(.vertical, 4)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.padding(16)
            }
            .background(Pal.bg.ignoresSafeArea())
            .navigationTitle("إضافة سوق")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إلغاء") { dismiss() } } }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: Store
    @State private var lockOn = false
    @State private var pinText = ""
    @State private var balanceText = ""
    @State private var riskText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: $lockOn) {
                                Text("قفل بالرمز قبل الفتح").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.text)
                            }.tint(Pal.accent)
                            .onChange(of: lockOn) { on in if !on { store.pin = ""; pinText = "" } }
                            if lockOn {
                                TextField("رمز من ٤ أرقام", text: $pinText)
                                    .keyboardType(.numberPad).multilineTextAlignment(.leading)
                                    .padding(10).background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 12))
                                    .onChange(of: pinText) { v in
                                        let d = String(v.filter { $0.isNumber }.prefix(4))
                                        if d != v { pinText = d }
                                        store.pin = d.count == 4 ? d : store.pin
                                    }
                                Text(store.pin.count == 4 ? "الرمز محفوظ ✓" : "اكتب ٤ أرقام ليُحفظ")
                                    .font(.system(size: 12)).foregroundColor(Pal.sub)
                            }
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("إعدادات الصفقة").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.text)
                            setField("رأس المال الافتراضي ($)", $balanceText, String(Int(store.balance))) {
                                if let v = Double($0), v > 0 { store.balance = v }
                            }
                            setField("نسبة المخاطرة الافتراضية (%)", $riskText, String(format: "%g", store.riskPct)) {
                                if let v = Double($0), v > 0 { store.riskPct = v }
                            }
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("أسواقي").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.text)
                            ForEach(store.instruments) { ins in
                                HStack {
                                    Button { store.remove(ins) } label: {
                                        Image(systemName: "minus.circle.fill").foregroundColor(Pal.down)
                                    }
                                    Spacer()
                                    Text(ins.name).foregroundColor(Pal.text).font(.system(size: 15))
                                }
                            }
                        }
                    }
                    Button { app.hide() } label: {
                        Label("إخفاء التطبيق الآن", systemImage: "eye.slash.fill")
                            .font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Pal.text).clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    Text("يرجع لشكل الحاسبة. افتحه من جديد بالضغط ٣ أصابع ٣ مرّات.")
                        .font(.system(size: 12)).foregroundColor(Pal.sub).multilineTextAlignment(.center)
                    Text("الإصدار ١٫٠").font(.system(size: 11)).foregroundColor(Pal.sub)
                }.padding(16)
            }
            .background(Pal.bg.ignoresSafeArea())
            .navigationTitle("الإعدادات")
        }
        .onAppear { lockOn = store.pin.count == 4 }
    }

    func setField(_ label: String, _ text: Binding<String>, _ placeholder: String, _ onChange: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13)).foregroundColor(Pal.sub)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad).multilineTextAlignment(.leading)
                .padding(10).background(Pal.tile).clipShape(RoundedRectangle(cornerRadius: 12))
                .onChange(of: text.wrappedValue) { onChange($0) }
        }
    }
}
