#if MAS
import Cocoa
import StoreKit

/// Mac App Store edition: Pro via Apple in-app purchase (StoreKit 2)
final class Store {
    static let shared = Store()
    static let prefix = "com.vitrinnetwork.vitrinmirror.pro."
    static let ids = [prefix + "monthly", prefix + "yearly", prefix + "lifetime"]
    private(set) var products: [Product] = []
    private(set) var isPro = UserDefaults.standard.bool(forKey: "masPro")
    private(set) var activePlan: String?

    func start() {
        Task {
            for await u in Transaction.updates {
                if case .verified(let t) = u { await t.finish() }
                await refresh()
            }
        }
        Task { await loadProducts(); await refresh() }
    }

    func loadProducts() async {
        if let p = try? await Product.products(for: Self.ids) {
            products = p.sorted { (Self.ids.firstIndex(of: $0.id) ?? 0) < (Self.ids.firstIndex(of: $1.id) ?? 0) }
        }
        await MainActor.run { NotificationCenter.default.post(name: License.changed, object: nil) }
    }

    func refresh() async {
        var pro = false, plan: String?
        for await r in Transaction.currentEntitlements {
            guard case .verified(let t) = r, t.revocationDate == nil, Self.ids.contains(t.productID) else { continue }
            if let e = t.expirationDate, e < Date() { continue }
            pro = true; plan = t.productID.replacingOccurrences(of: Self.prefix, with: "")
        }
        isPro = pro; activePlan = plan
        UserDefaults.standard.set(pro, forKey: "masPro")
        await MainActor.run { NotificationCenter.default.post(name: License.changed, object: nil) }
    }

    /// returns an error text, or nil on success / user cancel
    func buy(_ p: Product) async -> String? {
        do {
            switch try await p.purchase() {
            case .success(let v):
                if case .verified(let t) = v { await t.finish(); await refresh(); return nil }
                return "The purchase could not be verified."
            case .pending: return "The purchase is pending approval."
            case .userCancelled: return nil
            @unknown default: return nil
            }
        } catch { return error.localizedDescription }
    }

    func restore() async -> String? {
        do { try await AppStore.sync() } catch { return error.localizedDescription }
        await refresh()
        return isPro ? nil : "No previous purchase was found for this Apple ID."
    }
}

/// Paywall window (App Store edition)
final class PaywallWindow: NSObject {
    static let shared = PaywallWindow()
    private var win: NSWindow?
    private let stack = NSStackView()
    private let status = NSTextField(labelWithString: "")
    private let head = NSTextField(labelWithString: "")

    func show() {
        if win == nil { build() }
        rebuild()
        Task { await Store.shared.loadProducts() }
        win?.center(); win?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 430), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Vitrin Mirror Pro"; w.isReleasedWhenClosed = false
        let v = NSView(frame: w.contentRect(forFrameRect: w.frame))
        let icon = NSImageView(frame: NSRect(x: 188, y: 340, width: 64, height: 64)); icon.image = App.makeIcon(128)
        let t = NSTextField(labelWithString: "Vitrin Mirror Pro"); t.font = .systemFont(ofSize: 22, weight: .bold); t.alignment = .center
        t.frame = NSRect(x: 20, y: 304, width: 400, height: 28)
        head.font = .systemFont(ofSize: 13); head.textColor = .secondaryLabelColor; head.alignment = .center
        head.frame = NSRect(x: 20, y: 262, width: 400, height: 36); head.maximumNumberOfLines = 2
        stack.orientation = .vertical; stack.spacing = 10; stack.alignment = .centerX
        stack.frame = NSRect(x: 40, y: 150, width: 360, height: 106)
        let disc = NSTextField(wrappingLabelWithString: "Subscriptions renew automatically unless cancelled at least 24 hours before the end of the period. Payment is charged to your Apple ID; manage or cancel in your App Store account settings.")
        disc.font = .systemFont(ofSize: 10.5); disc.textColor = .secondaryLabelColor; disc.alignment = .center
        disc.frame = NSRect(x: 30, y: 100, width: 380, height: 42)
        v.addSubview(disc)
        status.frame = NSRect(x: 20, y: 80, width: 400, height: 20); status.alignment = .center; status.font = .systemFont(ofSize: 12)
        let restore = NSButton(title: "Restore Purchases", target: self, action: #selector(restore))
        restore.bezelStyle = .rounded; restore.frame = NSRect(x: 140, y: 44, width: 160, height: 28)
        let terms = NSButton(title: "Terms of Use", target: self, action: #selector(openTerms)); terms.bezelStyle = .inline
        terms.frame = NSRect(x: 100, y: 14, width: 110, height: 20)
        let priv = NSButton(title: "Privacy Policy", target: self, action: #selector(openPrivacy)); priv.bezelStyle = .inline
        priv.frame = NSRect(x: 230, y: 14, width: 110, height: 20)
        for x in [icon, t, head, stack, status, restore, terms, priv] as [NSView] { v.addSubview(x) }
        w.contentView = v
        win = w
        NotificationCenter.default.addObserver(forName: License.changed, object: nil, queue: .main) { [weak self] _ in self?.rebuild() }
    }

    private func rebuild() {
        let S = Store.shared
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if S.isPro {
            head.stringValue = "Thank you! Pro is active on this Mac (\(S.activePlan ?? "Pro"))."
            let m = NSButton(title: "Manage Subscription…", target: self, action: #selector(manage)); m.bezelStyle = .rounded
            stack.addArrangedSubview(m)
            return
        }
        head.stringValue = (License.shared.locked ? "Your \(Int(License.freeMinutes)) free minutes are used up.\n" : "") + "Unlimited mirroring, no Vitrin Mirror mark in the picture.\nAll features, all future updates."
        if S.products.isEmpty, ProcessInfo.processInfo.environment["VM_PAYWALL_DEMO"] != nil {
            for (t, y) in [("Pro Monthly — 7 days free, then $4.99 / month", false), ("Pro Yearly — 7 days free, then $19.99 / year", true), ("Pro Lifetime — $49.99 once", false)] {
                let b = NSButton(title: t, target: nil, action: nil); b.bezelStyle = .rounded; b.controlSize = .large
                if y { b.bezelColor = App.teal }
                b.widthAnchor.constraint(equalToConstant: 340).isActive = true
                stack.addArrangedSubview(b)
            }
        } else if S.products.isEmpty {
            stack.addArrangedSubview(NSTextField(labelWithString: "Loading prices…"))
        }
        for p in S.products {
            let per: String
            switch p.subscription?.subscriptionPeriod.unit {
            case .month?: per = " / month"
            case .year?: per = " / year"
            default: per = " once"
            }
            let trial = p.subscription?.introductoryOffer?.paymentMode == .freeTrial
            let b = NSButton(title: trial ? "\(p.displayName) — 7 days free, then \(p.displayPrice)\(per)" : "\(p.displayName) — \(p.displayPrice)\(per)", target: nil, action: nil)
            b.bezelStyle = .rounded; b.controlSize = .large
            if p.id.hasSuffix("yearly") { b.bezelColor = App.teal; b.keyEquivalent = "\r" }
            b.widthAnchor.constraint(equalToConstant: 340).isActive = true
            let prod = p
            b.target = ClosureTarget.make(b) { [weak self] in self?.purchase(prod) }
            b.action = #selector(ClosureTarget.fire)
            stack.addArrangedSubview(b)
        }
    }

    private func purchase(_ p: Product) {
        status.stringValue = "…"; status.textColor = .secondaryLabelColor
        let wasPro = Store.shared.isPro
        Task {
            let e = await Store.shared.buy(p)
            await MainActor.run {
                self.status.stringValue = e ?? ""; self.status.textColor = .systemRed
                if e == nil && !wasPro && Store.shared.isPro { Congrats.show(on: self.win) }   // bought (not cancelled)
            }
        }
    }
    @objc private func restore() {
        status.stringValue = "Restoring…"; status.textColor = .secondaryLabelColor
        Task { let e = await Store.shared.restore(); await MainActor.run { self.status.stringValue = e ?? "Restored."; self.status.textColor = e == nil ? .systemGreen : .systemRed } }
    }
    @objc private func manage() { NSWorkspace.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!) }
    @objc private func openTerms() { NSWorkspace.shared.open(URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!) }
    @objc private func openPrivacy() { NSWorkspace.shared.open(URL(string: "https://vitrinmirror.com/datenschutz")!) }
}
#endif
