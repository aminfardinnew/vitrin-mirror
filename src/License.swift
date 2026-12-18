import Cocoa
import CryptoKit
import IOKit
import Security

/// Pro licensing for the website (Developer ID) build.
/// Server contract: https://vitrinmirror.com/api/{activate,validate,deactivate}
/// token = base64(payload JSON) "." base64(Ed25519 signature over payload bytes)
final class License {
    static let shared = License()
    // temp host keeps answering after the domain goes live (vitrinmirror.com then 301s here-from)
    static let api = URL(string: "https://vitrinmirror.vitrinnetwork.com/api/")!
    static let pricingURL = URL(string: "https://vitrinmirror.vitrinnetwork.com/pricing")!
    /// Ed25519 public key (base64, raw 32 bytes) of the license server
    static let publicKeyB64 = "o1jgqrCS86ZJgFfxFTGEkCKVvqqKHuclhuh1JuDtF5A="
    static let offlineGraceDays: Double = 14
    static let changed = Notification.Name("VMLicenseChanged")
    /// before buying: this many minutes of live mirroring in total, then the mirror locks until Pro is bought
    static let freeMinutes: Double = 5

    // MARK: free minutes (both editions), kept in the Keychain so reinstalling does not reset them
    private static let kcService = "com.vitrinnetwork.mirror.trial"
    private static func kcRead(_ acct: String) -> Double? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: kcService, kSecAttrAccount as String: acct,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, let s = String(data: d, encoding: .utf8) else { return nil }
        return Double(s)
    }
    private static func kcWrite(_ acct: String, _ v: Double) {
        let data = Data(String(v).utf8)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: kcService, kSecAttrAccount as String: acct]
        if SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var a = q; a[kSecValueData as String] = data; SecItemAdd(a as CFDictionary, nil)
        }
    }
    private let useLock = NSLock()
    private var usedSec: Double = max(License.kcRead("used") ?? 0, UserDefaults.standard.double(forKey: "freeUsedSec"))
    private var savedSec: Double = -1
    /// seconds of free mirroring already used
    var freeUsed: Double { useLock.lock(); defer { useLock.unlock() }; return usedSec }
    var freeLeft: Double { max(0, Self.freeMinutes * 60 - freeUsed) }
    /// true = no Pro and the free minutes are used up → mirroring is locked
    var locked: Bool { !hasLicense && freeLeft <= 0 }
    /// called from the video thread while a free user mirrors
    func addFreeUse(_ sec: Double) {
        useLock.lock(); usedSec += sec; let v = usedSec; let save = v - savedSec >= 5 || v >= Self.freeMinutes * 60; if save { savedSec = v }; useLock.unlock()
        if save {
            DispatchQueue.global(qos: .utility).async { UserDefaults.standard.set(v, forKey: "freeUsedSec"); Self.kcWrite("used", v) }
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) } // badge countdown
        }
    }
    var freeLeftText: String {
        let s = Int(freeLeft.rounded(.up)); return s <= 0 ? "0:00" : String(format: "%d:%02d", s / 60, s % 60)
    }

    struct Info: Codable { let key: String; let device_id: String; let plan: String; let expires_at: String?; let issued_at: String }

    private let ud = UserDefaults.standard
    private(set) var info: Info?
    var key: String? { ud.string(forKey: "licenseKey") }
    var email: String? { ud.string(forKey: "licenseEmail") }

    lazy var deviceID: String = {
        let srv = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(srv) }
        let uuid = (IORegistryEntryCreateCFProperty(srv, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? UUID().uuidString
        let h = SHA256.hash(data: Data(("vitrinmirror:" + uuid).utf8))
        return h.prefix(16).map { String(format: "%02x", $0) }.joined()
    }()

    init() { info = verify(ud.string(forKey: "licenseToken")) }

    var isPro: Bool {
        #if MAS
        return Store.shared.isPro
        #else
        return hasLicense
        #endif
    }
    /// the "Vitrin Mirror" mark inside the picture: shown before buying, removed once Pro is bought (or a gift key is active)
    var showsBrand: Bool { !hasLicense }
    /// a real, valid paid/gift license 
    var hasLicense: Bool {
        #if MAS
        return Store.shared.isPro
        #else
        guard let info, info.key == key, info.device_id == deviceID else { return false }
        if let e = info.expires_at, let d = Self.iso(e), d < Date() { return false }
        let last = ud.double(forKey: "licenseValidatedAt")
        return Date().timeIntervalSince1970 - last < Self.offlineGraceDays * 86400
        #endif
    }

    var planLabel: String {
        #if MAS
        return Store.shared.isPro ? "Pro" : "Free"
        #else
        if !hasLicense { return locked ? "Free minutes used up" : "Free · \(freeLeftText) min left" }
        guard hasLicense, let info else { return "Free" }
        switch info.plan {
        case "monthly": return "Pro · Monthly"
        case "yearly": return "Pro · Yearly"
        case "lifetime": return "Pro · Lifetime"
        case "gift": return "Pro · Gift"
        default: return "Pro"
        }
        #endif
    }
    var expiryText: String? {
        guard let e = info?.expires_at, let d = Self.iso(e) else { return nil }
        let f = DateFormatter(); f.dateStyle = .medium
        return f.string(from: d)
    }

    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    private func verify(_ token: String?) -> Info? {
        guard let token else { return nil }
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let payload = Data(base64Encoded: String(parts[0])), let sig = Data(base64Encoded: String(parts[1])),
              let pkData = Data(base64Encoded: Self.publicKeyB64), let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: pkData),
              pk.isValidSignature(sig, for: payload) else { return nil }
        return try? JSONDecoder().decode(Info.self, from: payload)
    }

    // MARK: network
    func call(_ ep: String, _ body: [String: Any], _ done: @escaping (Result<[String: Any], Error>) -> Void) {
        var r = URLRequest(url: Self.api.appendingPathComponent(ep))
        r.httpMethod = "POST"; r.timeoutInterval = 20
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: r) { d, _, e in
            DispatchQueue.main.async {
                if let e { done(.failure(e)); return }
                guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
                    done(.failure(NSError(domain: "VM", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"]))); return
                }
                done(.success(j))
            }
        }.resume()
    }

    private func apply(_ j: [String: Any], key: String) -> String? {
        guard j["ok"] as? Bool == true, let token = j["token"] as? String, let inf = verify(token), inf.key == key, inf.device_id == deviceID else {
            return Self.errorText(j["error"] as? String)
        }
        ud.set(key, forKey: "licenseKey"); ud.set(token, forKey: "licenseToken")
        if let m = j["email"] as? String { ud.set(m, forKey: "licenseEmail") }
        ud.set(Date().timeIntervalSince1970, forKey: "licenseValidatedAt")
        info = inf
        NotificationCenter.default.post(name: Self.changed, object: nil)
        return nil
    }

    static func errorText(_ e: String?) -> String {
        switch e {
        case "invalid_key": return "This license key is not valid."
        case "revoked": return "This license key was revoked."
        case "expired": return "This license has expired."
        case "rate_limited": return "Too many attempts. Please wait a minute and try again."
        case "not_activated": return "This Mac is not activated for this key."
        case "device_limit": return "This key is already used on the maximum number of Macs. Deactivate one first."
        default: return "Could not verify the license (\(e ?? "unknown error"))."
        }
    }

    func activate(_ raw: String, done: @escaping (String?) -> Void) {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        call("activate", ["key": k, "device_id": deviceID, "device_name": Host.current().localizedName ?? "Mac", "app_version": v]) { r in
            switch r {
            case .failure(let e): done(e.localizedDescription)
            case .success(let j): done(self.apply(j, key: k))
            }
        }
    }

    /// silent re-check (launch + every 12 h)
    func revalidate() {
        guard let k = key else { return }
        call("validate", ["key": k, "device_id": deviceID]) { r in
            guard case .success(let j) = r else { return } // offline: keep grace period
            if j["ok"] as? Bool == true { _ = self.apply(j, key: k) }
            else if let e = j["error"] as? String, ["invalid_key", "revoked", "expired", "not_activated"].contains(e) {
                self.ud.removeObject(forKey: "licenseToken"); self.info = nil
                NotificationCenter.default.post(name: Self.changed, object: nil)
            }
        }
    }

    func deactivate(done: @escaping () -> Void) {
        let k = key ?? ""
        call("deactivate", ["key": k, "device_id": deviceID]) { _ in
            for x in ["licenseKey", "licenseToken", "licenseEmail", "licenseValidatedAt"] { self.ud.removeObject(forKey: x) }
            self.info = nil
            NotificationCenter.default.post(name: Self.changed, object: nil)
            done()
        }
    }
}

// MARK: - Congratulations popup after activating / buying Pro
enum Congrats {
    /// shows a "you are Pro now" popup on `win`; the button closes it (and `win`) and returns to the app
    static func show(on win: NSWindow?) {
        let a = NSAlert()
        a.icon = App.makeIcon(256)
        a.messageText = "Congratulations! Welcome to Vitrin Mirror Pro"
        a.informativeText = "\(License.shared.planLabel) is now active on this Mac.\n\nUnlimited mirroring, no time limit and no Vitrin Mirror mark in your screenshots and recordings. Enjoy!"
        a.addButton(withTitle: "Start Using Vitrin Mirror")
        let back = { win?.close(); (NSApp.delegate as? App)?.showWelcome() }
        if let win, win.isVisible { a.beginSheetModal(for: win) { _ in back() } } else { a.runModal(); back() }
    }
}

// MARK: - Watermark (free version)
enum Watermark {
    static let text = "Vitrin Mirror · Free"
    /// draws the watermark into a CGContext of the given size
    static func draw(in c: CGContext, size: CGSize) {
        let fs = max(12, min(size.width, size.height) * 0.035)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fs, weight: .bold),
                                                    .foregroundColor: NSColor(white: 1, alpha: 0.85)]
        let s = NSAttributedString(string: text, attributes: attrs)
        let ts = s.size()
        let pad = fs * 0.6
        let box = CGRect(x: (size.width - ts.width) / 2 - pad, y: size.height * 0.46, width: ts.width + pad * 2, height: ts.height + pad * 0.8)
        c.saveGState()
        c.addPath(CGPath(roundedRect: box, cornerWidth: box.height / 2, cornerHeight: box.height / 2, transform: nil))
        c.setFillColor(NSColor(srgbRed: 0.02, green: 0.42, blue: 0.47, alpha: 0.7).cgColor); c.fillPath()
        let g = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        s.draw(at: CGPoint(x: box.minX + pad, y: box.minY + pad * 0.4))
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
    }
    static func apply(to img: CGImage) -> CGImage? {
        guard let c = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        draw(in: c, size: CGSize(width: img.width, height: img.height))
        return c.makeImage()
    }
    /// draws watermark directly into a BGRA pixel buffer (for recordings)
    static func stamp(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_32BGRA, let base = CVPixelBufferGetBaseAddress(pb),
              let c = CGContext(data: base, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        draw(in: c, size: CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)))
    }
}

// MARK: - License window (website edition: plans + checkout + key)
private final class FlipView: NSView { override var isFlipped: Bool { true } }

final class LicenseWindow: NSObject, NSTextFieldDelegate {
    static let shared = LicenseWindow()
    struct Plan { let id, name, per: String; let price: Int; let best: Bool }
    static let site = "https://vitrinmirror.com"
    private var plans: [Plan] = [
        Plan(id: "monthly", name: "Monthly", per: "/ month", price: 5, best: false),
        Plan(id: "yearly", name: "Yearly", per: "/ year", price: 19, best: true),
        Plan(id: "lifetime", name: "Lifetime", per: "one-time", price: 49, best: false),
    ]
    private var win: NSWindow?
    private let root = FlipView()
    private let shop = FlipView()      // plans + e-mail + consent (hidden when licensed)
    private let keyBox = FlipView()    // key field + activate + links
    private let field = NSTextField()
    private let email = NSTextField()
    private let agree = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let shopStatus = NSTextField(labelWithString: "")
    private let planLabel = NSTextField(labelWithString: "")
    private let keyTitle = NSTextField(labelWithString: "Already have a license key?")
    private let button = NSButton()
    private var cards: [(price: NSTextField, per: NSTextField, buy: NSButton)] = []
    private let W: CGFloat = 600, shopH: CGFloat = 338

    func show(prefill: String? = nil) {
        if win == nil { build(); loadPlans() }
        if let p = prefill { field.stringValue = p }
        refresh()
        win?.center(); win?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        if prefill != nil { activate() }
    }

    private func label(_ t: String, _ size: CGFloat, _ w: NSFont.Weight = .regular, _ c: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: size, weight: w); l.textColor = c; return l
    }
    private func wrap(_ l: NSTextField, lines: Int) { l.maximumNumberOfLines = lines; l.lineBreakMode = .byWordWrapping; l.cell?.wraps = true }
    private func linkText(_ parts: [(String, String?)], size: CGFloat) -> NSAttributedString {
        let a = NSMutableAttributedString()
        for (t, u) in parts {
            var at: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.secondaryLabelColor]
            if let u, let url = URL(string: u) { at[.link] = url; at[.foregroundColor] = App.teal }
            a.append(NSAttributedString(string: t, attributes: at))
        }
        return a
    }
    private func linkLabel(_ parts: [(String, String?)], size: CGFloat) -> NSTextField {
        let l = NSTextField(labelWithAttributedString: linkText(parts, size: size))
        l.isSelectable = true; l.allowsEditingTextAttributes = true; return l
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Vitrin Mirror Pro"; w.isReleasedWhenClosed = false
        root.frame = NSRect(x: 0, y: 0, width: W, height: 560)
        let icon = NSImageView(frame: NSRect(x: 24, y: 20, width: 56, height: 56)); icon.image = App.makeIcon(128)
        let t = label("Vitrin Mirror Pro", 20, .bold); t.frame = NSRect(x: 96, y: 20, width: 480, height: 26)
        planLabel.font = .systemFont(ofSize: 13); planLabel.textColor = .secondaryLabelColor
        planLabel.frame = NSRect(x: 96, y: 48, width: 480, height: 36); wrap(planLabel, lines: 2)
        for x in [icon, t, planLabel] as [NSView] { root.addSubview(x) }

        // plans
        shop.frame = NSRect(x: 0, y: 96, width: W, height: shopH)
        let cw: CGFloat = (W - 48 - 24) / 3
        for (i, p) in plans.enumerated() {
            let c = NSView(frame: NSRect(x: 24 + CGFloat(i) * (cw + 12), y: 10, width: cw, height: 168))
            c.wantsLayer = true; c.layer?.cornerRadius = 12
            c.layer?.borderWidth = p.best ? 2 : 1
            c.layer?.borderColor = (p.best ? App.teal : NSColor.separatorColor).cgColor
            c.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            let n = label(p.name, 15, .semibold); n.frame = NSRect(x: 16, y: 132, width: cw - 32, height: 20)
            if p.best {
                let b = label("Best value", 11, .bold, App.teal); b.alignment = .right
                b.frame = NSRect(x: 16, y: 134, width: cw - 32, height: 16); c.addSubview(b)
            }
            let pr = label("$\(p.price)", 30, .bold); pr.frame = NSRect(x: 16, y: 88, width: cw - 32, height: 38)
            let pe = label(p.per, 12, .regular, .secondaryLabelColor); pe.frame = NSRect(x: 16, y: 68, width: cw - 32, height: 16)
            let buy = NSButton(title: "Buy \(p.name)", target: self, action: #selector(buyPlan(_:)))
            buy.tag = i; buy.bezelStyle = .rounded; buy.controlSize = .large
            if p.best { buy.bezelColor = App.teal }
            buy.frame = NSRect(x: 12, y: 14, width: cw - 24, height: 34)
            for x in [n, pr, pe, buy] as [NSView] { c.addSubview(x) }
            shop.addSubview(c)
            cards.append((pr, pe, buy))
        }
        let feat = label("Every plan: unlimited mirroring · no “Vitrin Mirror” mark · wireless & cable · up to 3 Macs", 12, .regular, .secondaryLabelColor)
        feat.alignment = .center; feat.frame = NSRect(x: 24, y: 186, width: W - 48, height: 16); shop.addSubview(feat)
        let el = label("Your e-mail for the license key", 12, .semibold); el.frame = NSRect(x: 24, y: 214, width: 400, height: 16)
        email.placeholderString = "you@example.com"; email.font = .systemFont(ofSize: 14)
        email.frame = NSRect(x: 24, y: 234, width: W - 48, height: 26); email.delegate = self
        email.stringValue = UserDefaults.standard.string(forKey: "buyEmail") ?? License.shared.email ?? ""
        agree.frame = NSRect(x: 22, y: 270, width: 20, height: 20)
        let al = linkLabel([("I agree to the ", nil), ("Terms (AGB)", Self.site + "/agb"), (" and have read the ", nil), ("Privacy Policy", Self.site + "/datenschutz"),
                            (". I request immediate delivery of the license key and know that my right of withdrawal ends when delivery begins.", nil)], size: 11)
        al.frame = NSRect(x: 46, y: 270, width: W - 70, height: 30); wrap(al, lines: 2)
        shopStatus.frame = NSRect(x: 24, y: 304, width: W - 48, height: 30); shopStatus.font = .systemFont(ofSize: 12); wrap(shopStatus, lines: 2)
        for x in [el, email, agree, al, shopStatus] as [NSView] { shop.addSubview(x) }
        let sep = NSBox(frame: NSRect(x: 24, y: shopH - 1, width: W - 48, height: 1)); sep.boxType = .separator; shop.addSubview(sep)
        root.addSubview(shop)

        // key
        keyBox.frame = NSRect(x: 0, y: 96 + shopH, width: W, height: 126)
        keyTitle.font = .systemFont(ofSize: 12, weight: .semibold); keyTitle.frame = NSRect(x: 24, y: 12, width: 400, height: 16)
        field.placeholderString = "VM-XXXX-XXXX-XXXX-XXXX"; field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        field.frame = NSRect(x: 24, y: 34, width: W - 48 - 152, height: 28)
        button.bezelStyle = .rounded; button.controlSize = .large; button.bezelColor = App.teal; button.target = self
        button.frame = NSRect(x: W - 24 - 140, y: 31, width: 140, height: 34); button.keyEquivalent = "\r"
        status.frame = NSRect(x: 24, y: 68, width: W - 48, height: 30); status.font = .systemFont(ofSize: 12); wrap(status, lines: 2)
        let links = linkLabel([("Forgot your key?", Self.site + "/lost-key"), ("   ·   ", nil), ("Manage license & devices", Self.site + "/account"), ("   ·   ", nil), ("Help", Self.site + "/support")], size: 12)
        links.frame = NSRect(x: 24, y: 100, width: W - 48, height: 18)
        for x in [keyTitle, field, button, status, links] as [NSView] { keyBox.addSubview(x) }
        root.addSubview(keyBox)

        w.contentView = root
        win = w
        NotificationCenter.default.addObserver(forName: License.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }

    private func loadPlans() {
        var r = URLRequest(url: License.api.appendingPathComponent("plans")); r.timeoutInterval = 10
        URLSession.shared.dataTask(with: r) { d, _, _ in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ps = j["plans"] as? [[String: Any]] else { return }
            let got = ps.compactMap { p -> Plan? in
                guard let id = p["id"] as? String, let n = p["name"] as? String, let pr = p["price"] as? Int else { return nil }
                return Plan(id: id, name: n, per: p["per"] as? String ?? "", price: pr, best: p["best"] as? Bool ?? false)
            }
            DispatchQueue.main.async {
                // keep the 3 cards; only update price texts of plans the server knows
                for (i, p) in self.plans.enumerated() {
                    guard let g = got.first(where: { $0.id == p.id }), i < self.cards.count else { continue }
                    self.plans[i] = Plan(id: p.id, name: p.name, per: g.per, price: g.price, best: p.best)
                    self.cards[i].price.stringValue = "$\(g.price)"; self.cards[i].per.stringValue = g.per
                }
            }
        }.resume()
    }

    private func layout(licensed: Bool) {
        shop.isHidden = licensed
        var kb = keyBox.frame; kb.origin.y = licensed ? 96 : 96 + shopH; keyBox.frame = kb
        let h = kb.maxY + 8
        root.frame.size.height = h
        guard let w = win else { return }
        var f = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: W, height: h))
        f.origin.x = w.frame.origin.x; f.origin.y = w.frame.maxY - f.height
        w.setFrame(f, display: true)
    }

    private func refresh() {
        let L = License.shared
        if L.hasLicense {
            var s = L.planLabel
            if let e = L.expiryText { s += " · renews/expires \(e)" }
            if let m = L.email { s += "\n\(m)" }
            planLabel.stringValue = s
            keyTitle.stringValue = "Your license key"
            field.stringValue = L.key ?? ""; field.isEditable = false
            button.title = "Deactivate"; button.action = #selector(deactivate)
            status.stringValue = "Thank you! All Pro features are unlocked on this Mac."; status.textColor = .systemGreen
            layout(licensed: true)
        } else {
            planLabel.stringValue = L.locked
                ? "Your \(Int(License.freeMinutes)) free minutes are used up. Choose a plan to keep mirroring."
                : "Try free: \(L.freeLeftText) of \(Int(License.freeMinutes)):00 minutes of mirroring left. Choose a plan for unlimited use."
            keyTitle.stringValue = "Already have a license key?"
            field.isEditable = true
            button.title = "Activate"; button.action = #selector(activate)
            if status.textColor == .systemGreen { status.stringValue = "" }
            layout(licensed: false)
        }
    }

    /// test helper: render the window content to a PNG (used by --license-shot)
    func testBuy(_ mail: String) { email.stringValue = mail; agree.state = .on; buyPlan(cards[1].buy) }
    func snapshot(_ path: String) {
        guard let v = win?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func shopMsg(_ s: String, _ c: NSColor) { shopStatus.stringValue = s; shopStatus.textColor = c }

    @objc private func buyPlan(_ b: NSButton) {
        guard b.tag < plans.count else { return }
        let p = plans[b.tag]
        let m = email.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        guard m.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil else {
            shopMsg("Please enter your e-mail – your license key is sent there.", .systemRed); win?.makeFirstResponder(email); return
        }
        guard agree.state == .on else { shopMsg("Please tick the box to agree to the Terms before buying.", .systemRed); return }
        UserDefaults.standard.set(m, forKey: "buyEmail")
        cards.forEach { $0.buy.isEnabled = false }
        shopMsg("Opening secure checkout…", .secondaryLabelColor)
        License.shared.call("checkout", ["plan": p.id, "email": m, "agree": 1]) { [weak self] r in
            guard let self else { return }
            self.cards.forEach { $0.buy.isEnabled = true }
            if case .success(let j) = r, let u = j["url"] as? String, let url = URL(string: u) {
                if ProcessInfo.processInfo.environment["VM_NO_OPEN"] == nil { NSWorkspace.shared.open(url) } else { print("checkout url:", url.host ?? "") }
                self.shopMsg("Checkout is open in your browser (\(p.name), $\(p.price)). After paying, click “Activate in Vitrin Mirror” – the app activates itself. The key is also e-mailed to \(m).", .secondaryLabelColor)
            } else {
                let e: String
                switch r { case .success(let j): e = j["error"] as? String ?? ""; case .failure: e = "network" }
                self.shopMsg(e == "bad_email" ? "This e-mail address does not look right." :
                             e == "rate_limited" ? "Too many tries – please wait a few minutes." :
                             "Checkout could not be started (\(e)). Check your internet connection and try again.", .systemRed)
            }
        }
    }

    @objc private func activate() {
        let k = field.stringValue
        guard !k.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        status.stringValue = "Checking…"; status.textColor = .secondaryLabelColor; button.isEnabled = false
        License.shared.activate(k) { [weak self] err in
            guard let self else { return }
            self.button.isEnabled = true
            if let err { self.status.stringValue = err; self.status.textColor = .systemRed } else { self.refresh(); Congrats.show(on: self.win) }
        }
    }
    @objc private func deactivate() {
        button.isEnabled = false
        License.shared.deactivate { [weak self] in self?.button.isEnabled = true; self?.status.stringValue = "Deactivated on this Mac."; self?.status.textColor = .secondaryLabelColor; self?.refresh() }
    }
}
