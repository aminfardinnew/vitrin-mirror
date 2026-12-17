// Vitrin Mirror — iPhone Control (website edition only, Developer Mode).
// Clicks / drags / scrolls / typing on the mirror window are sent to the iPhone through
// WebDriverAgent (Appium, BSD license) running as a UI test on the phone.
// Needs: Xcode, iPhone with Developer Mode on, an Apple developer team for signing.
#if !MAS
import AppKit

final class PhoneControl {
    static let shared = PhoneControl()
    static let changed = Notification.Name("VMControlChanged")
    static let wdaTag = "v16.15.2"

    enum State: Equatable { case off, building, starting, on, failed(String) }
    private(set) var state: State = .off { didSet { DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) } } }
    private(set) var log = ""
    private var proc: Process?
    private var base: URL?
    private var sid = ""
    private var pt = CGSize(width: 393, height: 852)    // iPhone screen in points (from WDA)
    private let q = DispatchQueue(label: "vm.control")

    let ud = UserDefaults.standard
    var team: String { get { ud.string(forKey: "ctlTeam") ?? "" } set { ud.set(newValue, forKey: "ctlTeam") } }
    var keyPath: String { get { ud.string(forKey: "ctlKeyPath") ?? "" } set { ud.set(newValue, forKey: "ctlKeyPath") } }
    var keyID: String { get { ud.string(forKey: "ctlKeyID") ?? "" } set { ud.set(newValue, forKey: "ctlKeyID") } }
    var issuer: String { get { ud.string(forKey: "ctlIssuer") ?? "" } set { ud.set(newValue, forKey: "ctlIssuer") } }
    var udid: String { get { ud.string(forKey: "ctlUDID") ?? "" } set { ud.set(newValue, forKey: "ctlUDID") } }
    var isOn: Bool { state == .on }

    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VitrinMirror/control")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var src: URL { Self.dir.appendingPathComponent("WebDriverAgent") }
    private var derived: URL { Self.dir.appendingPathComponent("build-\(udid)") }
    var xctestrun: URL? {
        let p = derived.appendingPathComponent("Build/Products")
        let f = (try? FileManager.default.contentsOfDirectory(atPath: p.path))?.first { $0.hasSuffix(".xctestrun") && $0.contains("iphoneos") }
        return f.map { p.appendingPathComponent($0) }
    }
    var isBuilt: Bool { xctestrun != nil }

    // MARK: devices (Developer Mode iPhones that Xcode can use)
    struct Device { let udid: String; let name: String; let model: String; let available: Bool }
    func devices() -> [Device] {
        let out = Self.dir.appendingPathComponent("devices.json")
        _ = Self.run("/usr/bin/xcrun", ["devicectl", "list", "devices", "--json-output", out.path, "-q"])
        guard let d = try? Data(contentsOf: out), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let list = (j["result"] as? [String: Any])?["devices"] as? [[String: Any]] else { return [] }
        return list.compactMap { x in
            let hw = x["hardwareProperties"] as? [String: Any] ?? [:], dp = x["deviceProperties"] as? [String: Any] ?? [:]
            let cp = x["connectionProperties"] as? [String: Any] ?? [:]
            guard (hw["platform"] as? String) == "iOS", let u = hw["udid"] as? String else { return nil }
            let paired = (cp["pairingState"] as? String) == "paired"
            let tun = (cp["tunnelState"] as? String) ?? ""
            return Device(udid: u, name: dp["name"] as? String ?? "iPhone", model: hw["marketingName"] as? String ?? "", available: paired && tun != "unavailable")
        }
    }

    // MARK: one-time setup: download + build WebDriverAgent for this iPhone (signed with the user's team)
    func setup(done: @escaping (String?) -> Void) {
        guard !udid.isEmpty else { done("Choose an iPhone first."); return }
        guard !team.isEmpty else { done("Enter your Apple Team ID."); return }
        state = .building; log = ""
        q.async { [self] in
            if !FileManager.default.fileExists(atPath: src.appendingPathComponent("WebDriverAgent.xcodeproj").path) {
                append("Downloading WebDriverAgent \(Self.wdaTag)…\n")
                let r = Self.run("/usr/bin/git", ["clone", "-q", "--depth", "1", "--branch", Self.wdaTag, "https://github.com/appium/WebDriverAgent.git", src.path])
                append(r.out)
                if r.code != 0 { finish(done, "Could not download WebDriverAgent (git).\n" + r.out.suffix(400)); return }
            }
            var a = ["build-for-testing", "-project", src.appendingPathComponent("WebDriverAgent.xcodeproj").path, "-scheme", "WebDriverAgentRunner",
                     "-destination", "id=\(udid)", "-derivedDataPath", derived.path, "-allowProvisioningUpdates",
                     "DEVELOPMENT_TEAM=\(team)", "CODE_SIGN_STYLE=Automatic", "PRODUCT_BUNDLE_IDENTIFIER=\(bundleID)"]
            if !keyPath.isEmpty && !keyID.isEmpty && !issuer.isEmpty {
                a += ["-authenticationKeyPath", keyPath, "-authenticationKeyID", keyID, "-authenticationKeyIssuerID", issuer]
            }
            append("Building for your iPhone (takes 1–3 minutes)…\n")
            let r = Self.run("/usr/bin/xcrun", ["xcodebuild"] + a) { self.append($0) }
            if r.code != 0 || !isBuilt {
                let errs = r.out.split(separator: "\n").filter { $0.contains("error:") }.prefix(4).joined(separator: "\n")
                finish(done, "Build failed.\n" + (errs.isEmpty ? String(r.out.suffix(500)) : errs)); return
            }
            finish(done, nil)
        }
    }
    private var bundleID: String { "com.vitrinmirror.control.\(team.lowercased()).WebDriverAgentRunner" }
    private func finish(_ done: @escaping (String?) -> Void, _ err: String?) {
        state = err == nil ? .off : .failed(err!)
        DispatchQueue.main.async { done(err) }
    }
    private func append(_ s: String) { q.async { self.log += s; if self.log.count > 200_000 { self.log = String(self.log.suffix(100_000)) } } }

    // MARK: start / stop the agent on the phone
    func start(done: @escaping (String?) -> Void) {
        guard let run = xctestrun else { done("Run “Set Up” first."); return }
        stop()
        state = .starting
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        p.arguments = ["xcodebuild", "test-without-building", "-xctestrun", run.path, "-destination", "id=\(udid)"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        var buf = "", found = false
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            self.append(s)
            guard !found else { return }
            buf += s
            if let r = buf.range(of: "ServerURLHere->"), let e = buf.range(of: "<-", range: r.upperBound..<buf.endIndex),
               let u = URL(string: String(buf[r.upperBound..<e.lowerBound])) {
                found = true
                self.connect(u, done: done)
            }
        }
        p.terminationHandler = { [weak self] pr in
            guard let self else { return }
            DispatchQueue.main.async {
                if !found { self.state = .failed("The agent stopped on the iPhone. Is it unlocked and trusted?"); done("The agent did not start. Unlock the iPhone, then try again.\n\n" + String(self.log.suffix(400))) }
                else if self.proc === pr { self.state = .off; self.base = nil }
            }
        }
        do { try p.run(); proc = p } catch { state = .failed(error.localizedDescription); done(error.localizedDescription); return }
        // the iPhone may show "Trust developer": give it 90 s
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
            guard let self, !found, self.proc === p else { return }
            p.terminate()
        }
    }

    private func connect(_ u: URL, done: @escaping (String?) -> Void) {
        base = u
        req("POST", "session", ["capabilities": ["alwaysMatch": [:], "firstMatch": [[:]]]]) { [weak self] j in
            guard let self else { return }
            let v = j?["value"] as? [String: Any]
            self.sid = (j?["sessionId"] as? String) ?? (v?["sessionId"] as? String) ?? ""
            guard !self.sid.isEmpty else { self.state = .failed("No session"); DispatchQueue.main.async { done("Connected, but could not open a session on the iPhone.") }; return }
            self.req("GET", "session/\(self.sid)/window/size", nil) { j in
                if let v = j?["value"] as? [String: Any], let w = v["width"] as? Double, let h = v["height"] as? Double, w > 0, h > 0 { self.pt = CGSize(width: w, height: h) }
                Log.w("control on: \(u.absoluteString) \(self.pt)")
                self.state = .on
                DispatchQueue.main.async { done(nil) }
            }
        }
    }

    func stop() {
        if let p = proc, p.isRunning { p.terminate() }
        proc = nil; base = nil; sid = ""
        if state == .on || state == .starting { state = .off }
    }

    // MARK: input (normalized 0…1, origin top-left)
    private func P(_ n: CGPoint) -> (Double, Double) { (Double(max(0, min(1, n.x)) * pt.width), Double(max(0, min(1, n.y)) * pt.height)) }
    func tap(_ n: CGPoint) {
        let (x, y) = P(n); req("POST", "session/\(sid)/wda/tap", ["x": x, "y": y])
    }
    func drag(_ a: CGPoint, _ b: CGPoint, seconds: Double) {
        let (x1, y1) = P(a), (x2, y2) = P(b)
        req("POST", "session/\(sid)/wda/dragfromtoforduration", ["fromX": x1, "fromY": y1, "toX": x2, "toY": y2, "duration": max(0.05, min(3, seconds))])
    }
    func longPress(_ n: CGPoint) {
        let (x, y) = P(n); req("POST", "session/\(sid)/wda/touchAndHold", ["x": x, "y": y, "duration": 1.0])
    }
    func type(_ s: String) { req("POST", "session/\(sid)/wda/keys", ["value": s.map { String($0) }]) }
    func home() { req("POST", "wda/homescreen", [:]) }
    func lock() { req("POST", "session/\(sid)/wda/lock", [:]) }

    private func req(_ m: String, _ path: String, _ body: [String: Any]?, _ done: (([String: Any]?) -> Void)? = nil) {
        guard let base else { done?(nil); return }
        var r = URLRequest(url: base.appendingPathComponent(path)); r.httpMethod = m; r.timeoutInterval = 30
        if let body { r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        URLSession.shared.dataTask(with: r) { d, _, e in
            if let e { Log.w("control \(path): \(e.localizedDescription)") }
            done?(d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        }.resume()
    }

    @discardableResult
    static func run(_ exe: String, _ args: [String], live: ((String) -> Void)? = nil) -> (code: Int32, out: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        var out = ""; let lock = NSLock()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData; guard !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            lock.lock(); out += s; lock.unlock(); live?(s)
        }
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        if let rest = try? pipe.fileHandleForReading.readToEnd(), let s = String(data: rest, encoding: .utf8) { out += s }
        return (p.terminationStatus, out)
    }
}

// MARK: - setup / control window
final class ControlWindow: NSObject {
    static let shared = ControlWindow()
    private var win: NSWindow?
    private let devPop = NSPopUpButton()
    private let team = NSTextField(), keyPath = NSTextField(), keyID = NSTextField(), issuer = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let setupBtn = NSButton(), startBtn = NSButton()
    private var devs: [PhoneControl.Device] = []

    func show() {
        if win == nil { build() }
        reloadDevices(); refresh()
        win?.center(); win?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 470), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "iPhone Control"; w.isReleasedWhenClosed = false
        let v = FlippedView(frame: NSRect(x: 0, y: 0, width: 520, height: 470))
        var y: CGFloat = 20
        let t = NSTextField(labelWithString: "Control your iPhone from the Mac"); t.font = .systemFont(ofSize: 18, weight: .bold)
        t.frame = NSRect(x: 24, y: y, width: 470, height: 24); v.addSubview(t); y += 30
        let info = NSTextField(wrappingLabelWithString: "Click = tap · drag = swipe · scroll = scroll · type on the keyboard.\nFor developers: needs Xcode, Developer Mode on the iPhone (Settings › Privacy & Security) and an Apple developer team to sign a small helper (WebDriverAgent) that is installed on the iPhone once.")
        info.font = .systemFont(ofSize: 12); info.textColor = .secondaryLabelColor
        info.frame = NSRect(x: 24, y: y, width: 472, height: 64); v.addSubview(info); y += 74
        func row(_ label: String, _ f: NSView, _ ph: String = "") {
            let l = NSTextField(labelWithString: label); l.alignment = .right; l.font = .systemFont(ofSize: 12)
            l.frame = NSRect(x: 16, y: y + 4, width: 118, height: 18); v.addSubview(l)
            f.frame = NSRect(x: 142, y: y, width: 354, height: 26); v.addSubview(f)
            if let tf = f as? NSTextField { tf.placeholderString = ph; tf.font = .systemFont(ofSize: 12) }
            y += 34
        }
        row("iPhone", devPop)
        row("Apple Team ID", team, "e.g. AB12CD34EF")
        let opt = NSTextField(labelWithString: "Optional — only if Xcode has no Apple account signed in:"); opt.font = .systemFont(ofSize: 11); opt.textColor = .tertiaryLabelColor
        opt.frame = NSRect(x: 142, y: y, width: 354, height: 16); v.addSubview(opt); y += 20
        row("Key file (.p8)", keyPath, "/path/AuthKey_XXXX.p8")
        row("Key ID", keyID, "XXXXXXXXXX")
        row("Issuer ID", issuer, "xxxxxxxx-xxxx-…")
        status.font = .systemFont(ofSize: 12); status.frame = NSRect(x: 24, y: y + 4, width: 472, height: 70); v.addSubview(status)
        for (b, title, act, x) in [(setupBtn, "Set Up iPhone", #selector(setup), CGFloat(24)), (startBtn, "Start Control", #selector(startStop), CGFloat(352))] {
            b.title = title; b.bezelStyle = .rounded; b.controlSize = .large; b.target = self; b.action = act
            b.frame = NSRect(x: x, y: 412, width: 144, height: 34); v.addSubview(b)
        }
        startBtn.keyEquivalent = "\r"
        let logB = NSButton(title: "Show Log", target: self, action: #selector(showLog)); logB.bezelStyle = .rounded
        logB.frame = NSRect(x: 196, y: 416, width: 100, height: 28); v.addSubview(logB)
        let c = PhoneControl.shared
        team.stringValue = c.team; keyPath.stringValue = c.keyPath; keyID.stringValue = c.keyID; issuer.stringValue = c.issuer
        w.contentView = v; win = w
        NotificationCenter.default.addObserver(forName: PhoneControl.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }

    private func reloadDevices() {
        devPop.removeAllItems(); devPop.addItem(withTitle: "Looking for iPhones…")
        DispatchQueue.global().async {
            let d = PhoneControl.shared.devices()
            DispatchQueue.main.async { [self] in
                devs = d; devPop.removeAllItems()
                if d.isEmpty { devPop.addItem(withTitle: "No iPhone found — connect it and turn on Developer Mode"); return }
                for x in d { devPop.addItem(withTitle: "\(x.name) — \(x.model)\(x.available ? "" : " (not available)")") }
                if let i = d.firstIndex(where: { $0.udid == PhoneControl.shared.udid }) ?? d.firstIndex(where: { $0.available }) { devPop.selectItem(at: i) }
                refresh()
            }
        }
    }
    private func save() {
        let c = PhoneControl.shared
        if devPop.indexOfSelectedItem >= 0, devPop.indexOfSelectedItem < devs.count { c.udid = devs[devPop.indexOfSelectedItem].udid }
        c.team = team.stringValue.trimmingCharacters(in: .whitespaces).uppercased()
        c.keyPath = keyPath.stringValue.trimmingCharacters(in: .whitespaces); c.keyID = keyID.stringValue.trimmingCharacters(in: .whitespaces)
        c.issuer = issuer.stringValue.trimmingCharacters(in: .whitespaces)
    }
    private func refresh() {
        let c = PhoneControl.shared
        switch c.state {
        case .building: status.stringValue = "Setting up… (Xcode builds the helper for your iPhone)"; status.textColor = .secondaryLabelColor
        case .starting: status.stringValue = "Starting on the iPhone… Keep it unlocked. The first time, allow the developer on the iPhone: Settings › General › VPN & Device Management."; status.textColor = .secondaryLabelColor
        case .on: status.stringValue = "✓ Control is on. Click, drag and type in the mirror window."; status.textColor = .systemGreen
        case .failed(let e): status.stringValue = e; status.textColor = .systemRed
        case .off: status.stringValue = c.isBuilt ? "Ready. Mirror your iPhone, then press Start Control." : "First press “Set Up iPhone” (one time per iPhone)."; status.textColor = .secondaryLabelColor
        }
        let busy = c.state == .building || c.state == .starting
        setupBtn.isEnabled = !busy; startBtn.isEnabled = !busy && (c.isBuilt || c.isOn)
        startBtn.title = c.isOn ? "Stop Control" : "Start Control"
    }
    @objc private func setup() { save(); PhoneControl.shared.setup { [weak self] _ in self?.refresh() } }
    @objc private func startStop() {
        save()
        let c = PhoneControl.shared
        if c.isOn { c.stop(); refresh(); return }
        c.start { [weak self] e in self?.refresh(); if e == nil { (NSApp.delegate as? App)?.showMirror() } }
    }
    @objc private func showLog() {
        let f = PhoneControl.dir.appendingPathComponent("control.log")
        try? PhoneControl.shared.log.write(to: f, atomically: true, encoding: .utf8)
        NSWorkspace.shared.open(f)
    }
}
#endif
