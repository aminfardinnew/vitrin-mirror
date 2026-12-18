import AppKit
import CryptoKit

/// In-app updates. The server (vitrinmirror.com/api/update) says which version is the latest and which is the minimum.
/// Below the minimum the app is locked until it updates (forced update). Website edition installs itself; App Store edition opens the App Store.
final class Updater: NSObject, URLSessionDownloadDelegate {
    static let shared = Updater()
    #if MAS
    static let edition = "mas"
    #else
    static let edition = "web"
    #endif
    static let teamID = "SR83Z77M8S"
    static let endpoint = URL(string: "https://vitrinmirror.com/api/update")!

    struct Info {
        let latest: String, min: String, url: URL?, sha256: String, notes: String, store: URL?, page: URL?
    }

    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// true while this version is below the server minimum: the mirror shows no picture
    private(set) var blocked = false
    /// App stops recording / hides the mirror when this is called
    var onBlock: (() -> Void)?
    private var lastCheck = Date.distantPast
    private var laterFor: String?        // "Later" pressed for this version (until next launch)
    private var busy = false             // dialog or download in progress
    private var timer: Timer?

    // MARK: checking
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.check() }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, Date().timeIntervalSince(self.lastCheck) > 5 * 60 else { return }
            self.check()
        }
    }

    static func cmp(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? -1 : 1 }
        }
        return 0
    }

    @objc func checkNow() { check(manual: true) }

    func check(manual: Bool = false) {
        if busy { return }
        lastCheck = Date()
        var c = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "v", value: current), URLQueryItem(name: "ed", value: Self.edition)]
        var req = URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("VitrinMirror/\(current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, err in
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                guard let j, j["ok"] as? Bool == true, let latest = j["latest"] as? String else {
                    if manual { self.say("Couldn't check for updates", err?.localizedDescription ?? "Please try again later.") }
                    return
                }
                let s = { (k: String) in (j[k] as? String) ?? "" }
                let info = Info(latest: latest, min: s("min"), url: URL(string: s("url")), sha256: s("sha256").lowercased(), notes: s("notes"),
                                store: URL(string: s("store_url")), page: URL(string: s("page")))
                self.handle(info, manual: manual)
            }
        }.resume()
    }

    private func handle(_ i: Info, manual: Bool) {
        if Self.cmp(current, i.min) < 0 {
            if !blocked { blocked = true; onBlock?() }
            forced(i)
        } else {
            blocked = false
            if Self.cmp(current, i.latest) < 0 {
                if manual || laterFor != i.latest { available(i) }
            } else if manual {
                say("You're up to date", "Vitrin Mirror \(current) is the newest version.")
            }
        }
    }

    // MARK: dialogs
    private func alert(_ title: String, _ text: String) -> NSAlert {
        let a = NSAlert(); a.icon = App.makeIcon(256); a.messageText = title; a.informativeText = text; return a
    }
    private func say(_ t: String, _ s: String) {
        let a = alert(t, s); a.addButton(withTitle: "OK"); NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    private func notesText(_ i: Info) -> String { i.notes.isEmpty ? "" : "\n\nWhat's new:\n\(i.notes)" }

    private func available(_ i: Info) {
        busy = true
        let a = alert("Vitrin Mirror \(i.latest) is available", "You have version \(current). Update now – it takes a few seconds and Vitrin Mirror restarts by itself.\(notesText(i))")
        a.addButton(withTitle: "Update Now"); a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        let r = a.runModal(); busy = false
        if r == .alertFirstButtonReturn { install(i) } else { laterFor = i.latest }
    }

    private func forced(_ i: Info) {
        busy = true
        let a = alert("Update required", "This version of Vitrin Mirror (\(current)) is no longer supported. Please update to version \(i.latest) to keep using Vitrin Mirror.\(notesText(i))")
        a.addButton(withTitle: "Update Now"); a.addButton(withTitle: "Quit Vitrin Mirror")
        NSApp.activate(ignoringOtherApps: true)
        let r = a.runModal(); busy = false
        if r == .alertFirstButtonReturn { install(i) } else { NSApp.terminate(nil) }
    }

    private func failed(_ i: Info, _ why: String) {
        busy = false; panel?.close(); panel = nil
        let a = alert("Couldn't update automatically", "\(why)\n\nThe new version will now be downloaded in your browser. Open it and drag Vitrin Mirror to Applications.")
        a.addButton(withTitle: "OK"); NSApp.activate(ignoringOtherApps: true); a.runModal()
        if let u = i.url ?? i.page { NSWorkspace.shared.open(u) }
        if blocked { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.forced(i) } }
    }

    // MARK: install
    private var pending: Info?
    private var panel: NSPanel?
    private var bar: NSProgressIndicator?
    private var label: NSTextField?

    private func install(_ i: Info) {
        #if MAS
        if let s = i.store { NSWorkspace.shared.open(s) }
        if blocked { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.forced(i) } }
        #else
        guard let url = i.url else { failed(i, "No download address."); return }
        busy = true; pending = i
        showPanel("Downloading Vitrin Mirror \(i.latest)…")
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
        s.downloadTask(with: url).resume()
        #endif
    }

    private func showPanel(_ text: String) {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 110), styleMask: [.titled], backing: .buffered, defer: false)
        p.title = "Vitrin Mirror Update"; p.isReleasedWhenClosed = false
        let l = NSTextField(labelWithString: text); l.frame = NSRect(x: 20, y: 62, width: 340, height: 22); l.font = .systemFont(ofSize: 13, weight: .medium)
        let b = NSProgressIndicator(frame: NSRect(x: 20, y: 30, width: 340, height: 20)); b.isIndeterminate = false; b.minValue = 0; b.maxValue = 1
        p.contentView?.addSubview(l); p.contentView?.addSubview(b)
        p.center(); p.level = .modalPanel; NSApp.activate(ignoringOtherApps: true); p.makeKeyAndOrderFront(nil)
        panel = p; bar = b; label = l
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite t: Int64) {
        if t > 0 { bar?.doubleValue = Double(w) / Double(t) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, let i = pending { failed(i, error.localizedDescription) }
        s.finishTasksAndInvalidate()
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo loc: URL) {
        guard let i = pending else { return }
        if let h = downloadTask.response as? HTTPURLResponse, h.statusCode != 200 { failed(i, "Download error \(h.statusCode)."); return }
        let dmg = FileManager.default.temporaryDirectory.appendingPathComponent("VitrinMirror-update-\(i.latest).dmg")
        try? FileManager.default.removeItem(at: dmg)
        do { try FileManager.default.moveItem(at: loc, to: dmg) } catch { failed(i, error.localizedDescription); return }
        label?.stringValue = "Installing Vitrin Mirror \(i.latest)…"; bar?.isIndeterminate = true; bar?.startAnimation(nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = self.installDMG(dmg, i)
            DispatchQueue.main.async {
                if let err = r { self.failed(i, err); return }
                self.relaunch()
            }
        }
    }

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> (Int32, String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(data: d, encoding: .utf8) ?? "")
    }

    /// returns nil on success or an error text
    private func installDMG(_ dmg: URL, _ i: Info) -> String? {
        let fm = FileManager.default
        if !i.sha256.isEmpty {
            guard let d = try? Data(contentsOf: dmg) else { return "Could not read the download." }
            let h = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
            if h != i.sha256 { return "The download is damaged (checksum mismatch)." }
        }
        let mnt = fm.temporaryDirectory.appendingPathComponent("vm-update-mnt-\(UUID().uuidString.prefix(8))")
        try? fm.createDirectory(at: mnt, withIntermediateDirectories: true)
        let (st, out) = run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mnt.path, dmg.path])
        if st != 0 { return "Could not open the disk image. \(out.prefix(200))" }
        defer { run("/usr/bin/hdiutil", ["detach", "-force", mnt.path]); try? fm.removeItem(at: mnt); try? fm.removeItem(at: dmg) }
        guard let appName = (try? fm.contentsOfDirectory(atPath: mnt.path))?.first(where: { $0.hasSuffix(".app") }) else { return "No app in the disk image." }
        let newApp = mnt.appendingPathComponent(appName)
        // trust only our own signed + notarized app
        let (vs, vo) = run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        if vs != 0 { return "The new version's signature is not valid. \(vo.prefix(200))" }
        let (_, info) = run("/usr/bin/codesign", ["-dv", "--verbose=2", newApp.path])
        if !info.contains("TeamIdentifier=\(Self.teamID)") { return "The new version is not signed by Vitrin Network." }
        let bid = Bundle(url: newApp)?.bundleIdentifier
        if bid != Bundle.main.bundleIdentifier { return "The download is a different app." }
        let cur = Bundle.main.bundleURL
        let stage = cur.deletingLastPathComponent().appendingPathComponent(".VitrinMirror-update-\(UUID().uuidString.prefix(6)).app")
        let (ds, dout) = run("/usr/bin/ditto", [newApp.path, stage.path])
        if ds != 0 { try? fm.removeItem(at: stage); return "Could not copy the new version (\(cur.deletingLastPathComponent().path) not writable?). \(dout.prefix(160))" }
        do { _ = try fm.replaceItemAt(cur, withItemAt: stage) } catch { try? fm.removeItem(at: stage); return "Could not replace the app: \(error.localizedDescription)" }
        return nil
    }

    private func relaunch() {
        let path = Bundle.main.bundleURL.path
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1.2; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
