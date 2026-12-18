import Cocoa
import AVFoundation
import CoreMediaIO
import VideoToolbox
import UniformTypeIdentifiers

// MARK: - Log
enum Log {
    static let url: URL = {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/VitrinMirror.log")
        try? FileManager.default.removeItem(at: u)
        FileManager.default.createFile(atPath: u.path, contents: nil)
        return u
    }()
    static let q = DispatchQueue(label: "log")
    static func w(_ s: String) {
        q.async {
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write((s + "\n").data(using: .utf8)!); try? h.close() }
        }
    }
}

// MARK: - Frame style + geometry
enum FrameStyle: String, CaseIterable {
    case black = "Black", silver = "Silver", titanium = "Titanium", none = "No Frame"
    var color: NSColor {
        switch self {
        case .black: return NSColor(white: 0.07, alpha: 1)
        case .silver: return NSColor(white: 0.84, alpha: 1)
        case .titanium: return NSColor(red: 0.47, green: 0.45, blue: 0.42, alpha: 1)
        case .none: return .clear
        }
    }
}

enum Geo {
    static let k: CGFloat = 0.034
    /// outer size for a given screen (video) size
    static func outer(for video: CGSize, style: FrameStyle) -> CGSize {
        guard style != .none else { return video }
        let short = min(video.width, video.height)
        let outerShort = short / (1 - 2 * k)
        let b = outerShort * k
        return CGSize(width: video.width + 2 * b, height: video.height + 2 * b)
    }
    static func bezel(_ r: CGRect, _ s: FrameStyle) -> CGFloat { s == .none ? 0 : min(r.width, r.height) * k }
    static func inner(_ r: CGRect, _ s: FrameStyle) -> CGRect { let b = bezel(r, s); return r.insetBy(dx: b, dy: b) }
    static func innerRadius(_ r: CGRect, _ s: FrameStyle) -> CGFloat {
        s == .none ? 0 : min(inner(r, s).width, inner(r, s).height) * 0.125
    }
    /// draws the device body (everything except the screen content), CG coords (y up)
    static func drawBody(_ c: CGContext, _ r: CGRect, _ s: FrameStyle) {
        guard s != .none else { return }
        let ir = inner(r, s), irad = innerRadius(r, s), b = bezel(r, s)
        let orad = irad + b
        let outerPath = CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: orad, cornerHeight: orad, transform: nil)
        c.saveGState()
        c.addPath(outerPath); c.setFillColor(s.color.cgColor); c.fillPath()
        // metallic edge
        c.addPath(outerPath); c.setLineWidth(max(1, b * 0.12))
        c.setStrokeColor(NSColor(white: 1, alpha: s == .black ? 0.22 : 0.55).cgColor); c.strokePath()
        let ring = CGPath(roundedRect: r.insetBy(dx: b * 0.35, dy: b * 0.35), cornerWidth: orad - b * 0.35, cornerHeight: orad - b * 0.35, transform: nil)
        c.addPath(ring); c.setLineWidth(max(1, b * 0.08)); c.setStrokeColor(NSColor(white: 0, alpha: 0.35).cgColor); c.strokePath()
        // screen glass base
        c.addPath(CGPath(roundedRect: ir, cornerWidth: irad, cornerHeight: irad, transform: nil))
        c.setFillColor(NSColor.black.cgColor); c.fillPath()
        c.restoreGState()
    }
    static func drawIsland(_ c: CGContext, _ r: CGRect, _ s: FrameStyle) {
        guard s != .none else { return }
        let ir = inner(r, s)
        guard ir.height > ir.width else { return }
        let w = ir.width * 0.31, h = ir.width * 0.088
        let isl = CGRect(x: ir.midX - w / 2, y: ir.maxY - h - ir.width * 0.03, width: w, height: h)
        c.addPath(CGPath(roundedRect: isl, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
        c.setFillColor(NSColor.black.cgColor); c.fillPath()
    }
    /// "Vitrin Mirror" brand pill (rendered once per size); h = pill height in pixels
    private static var brandCache: [Int: CGImage] = [:]
    private static let brandLock = NSLock()
    static func brandImage(h: CGFloat) -> CGImage? {
        let key = Int(h.rounded())
        brandLock.lock(); defer { brandLock.unlock() }
        if let c = brandCache[key] { return c }
        let fs = h * 0.5
        let str = NSAttributedString(string: "Vitrin Mirror", attributes: [.font: NSFont.systemFont(ofSize: fs, weight: .bold), .foregroundColor: NSColor.white])
        let ic = h * 0.68, pad = h * 0.34
        let w = pad + ic + h * 0.22 + str.size().width + pad * 1.1
        guard let c = CGContext(data: nil, width: Int(w.rounded(.up)), height: key, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let box = CGRect(x: 0, y: 0, width: w.rounded(.up), height: CGFloat(key))
        c.addPath(CGPath(roundedRect: box, cornerWidth: box.height / 2, cornerHeight: box.height / 2, transform: nil))
        c.setFillColor(NSColor(srgbRed: 0.02, green: 0.42, blue: 0.47, alpha: 0.82).cgColor); c.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        App.makeIcon(ic).draw(in: NSRect(x: pad, y: (box.height - ic) / 2, width: ic, height: ic))
        str.draw(at: NSPoint(x: pad + ic + h * 0.22, y: (box.height - str.size().height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        let img = c.makeImage()
        brandCache[key] = img
        return img
    }
    /// brand pill frame inside the screen area (bottom centre)
    static func brandRect(screen ir: CGRect, image: CGImage) -> CGRect {
        let h = CGFloat(image.height), w = CGFloat(image.width)
        return CGRect(x: (ir.midX - w / 2).rounded(), y: (ir.minY + min(ir.width, ir.height) * 0.012).rounded(), width: w, height: h)
    }
    static func brandHeight(screen ir: CGRect) -> CGFloat { max(12, min(ir.width, ir.height) * 0.05) }
    static func drawBrand(_ c: CGContext, _ r: CGRect, _ s: FrameStyle) {
        guard License.shared.showsBrand else { return } // buyers get clean output
        let ir = s == .none ? r : inner(r, s)
        guard let b = brandImage(h: brandHeight(screen: ir)) else { return }
        c.draw(b, in: brandRect(screen: ir, image: b))
    }
    /// full framed image (transparent background)
    static func framed(_ img: CGImage, style: FrameStyle) -> CGImage? {
        let v = CGSize(width: img.width, height: img.height)
        let o = outer(for: v, style: style)
        guard let c = CGContext(data: nil, width: Int(o.width.rounded()), height: Int(o.height.rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(origin: .zero, size: o)
        drawBody(c, r, style)
        let ir = inner(r, style), irad = innerRadius(r, style)
        c.saveGState()
        c.addPath(CGPath(roundedRect: ir, cornerWidth: irad, cornerHeight: irad, transform: nil)); c.clip()
        c.draw(img, in: ir)
        c.restoreGState()
        drawIsland(c, r, style)
        drawBrand(c, r, style)
        return c.makeImage()
    }
}

// MARK: - Bezel view (screen content = IOSurface on a CALayer)
final class BezelView: NSView {
    var style: FrameStyle = .black { didSet { needsDisplay = true; needsLayout = true } }
    let screenHost = NSView()
    let screen = CALayer()
    let island = CALayer()
    let label = NSTextField(labelWithString: "")
    var hasVideo = false { didSet { label.isHidden = hasVideo; screen.isHidden = !hasVideo; needsLayout = true } }
    /// brand strip above the device ("Vitrin Mirror" name tag)
    static let header: CGFloat = 34
    let toolbar = NSView()
    let brand = CALayer()
    private(set) var recBtn: NSButton!
    let recLabel = NSTextField(labelWithString: "")
    var onClose: (() -> Void)?, onShot: (() -> Void)?, onRecord: (() -> Void)?, onControl: (() -> Void)?
    /// size of the video frames (for click → iPhone coordinate mapping)
    var videoSize: CGSize = .zero
    private(set) var ctlBtn: NSButton!, homeBtn: NSButton!
    /// iPhone Control on: clicks/drags/scroll/keys go to the phone
    var controlling = false { didSet { updateToolbar(); window?.invalidateCursorRects(for: self); if controlling { window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(self) } } }
    @objc private func tapControl() { onControl?() }
    @objc private func tapHome() {
        #if !MAS
        PhoneControl.shared.home()
        #endif
    }
    private var recording = false, recElapsed: TimeInterval = 0
    private func updateToolbar() {
        var bs: [NSButton] = [toolbar.subviews[0] as! NSButton, toolbar.subviews[1] as! NSButton, recBtn]
        #if !MAS
        bs += [ctlBtn]; if controlling { bs.append(homeBtn) }
        #endif
        homeBtn?.isHidden = !controlling
        ctlBtn?.contentTintColor = controlling ? NSColor(srgbRed: 0.35, green: 0.93, blue: 0.88, alpha: 1) : .white
        ctlBtn?.image = NSImage(systemSymbolName: controlling ? "hand.tap.fill" : "hand.tap", accessibilityDescription: nil)
        for (i, b) in bs.enumerated() { b.frame = NSRect(x: 6 + CGFloat(i) * 30, y: 1, width: 26, height: 24) }
        let w = 6 + CGFloat(bs.count) * 30 + 2
        recLabel.frame = NSRect(x: w - 2, y: 5, width: 46, height: 16)
        recLabel.isHidden = !recording
        toolbar.frame.size.width = w + (recording ? 48 : 0)
        needsLayout = true
    }
    @objc private func tapClose() { onClose?() }
    @objc private func tapShot() { onShot?() }
    @objc private func tapRec() { onRecord?() }
    func setRecording(_ on: Bool, elapsed: TimeInterval = 0) {
        recBtn.image = NSImage(systemSymbolName: on ? "stop.circle.fill" : "record.circle", accessibilityDescription: nil)
        recBtn.contentTintColor = on ? NSColor.systemRed : .white
        recording = on
        recLabel.stringValue = String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
        updateToolbar()
    }
    var devRect: NSRect { NSRect(x: 0, y: 0, width: bounds.width, height: max(1, bounds.height - Self.header)) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(forName: License.changed, object: nil, queue: .main) { [weak self] _ in self?.needsLayout = true }
        wantsLayer = true
        layer?.backgroundColor = .clear
        screenHost.wantsLayer = true
        screenHost.layer = CALayer()
        screenHost.layer?.masksToBounds = true
        screenHost.layer?.backgroundColor = NSColor(white: 0.04, alpha: 1).cgColor
        screen.contentsGravity = .resizeAspectFill
        screen.isHidden = true
        screenHost.layer?.addSublayer(screen)
        island.backgroundColor = NSColor.black.cgColor
        screenHost.layer?.addSublayer(island)
        addSubview(screenHost)
        label.alignment = .center
        label.textColor = NSColor(white: 1, alpha: 0.75)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.maximumNumberOfLines = 6
        label.lineBreakMode = .byWordWrapping
        addSubview(label)
        // app name inside the picture (also in screenshots and recordings)
        brand.contentsGravity = .resizeAspect
        screenHost.layer?.addSublayer(brand)
        // toolbar above the device: close · screenshot · record
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor(srgbRed: 0.03, green: 0.20, blue: 0.23, alpha: 0.88).cgColor
        toolbar.layer?.cornerRadius = 13
        func btn(_ sym: String, _ tip: String, _ act: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: sym, accessibilityDescription: tip)!, target: self, action: act)
            b.isBordered = false; b.contentTintColor = .white; b.toolTip = tip
            b.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
            return b
        }
        let close = btn("xmark", "Close", #selector(tapClose))
        let shot = btn("camera.fill", "Screenshot (⌘S)", #selector(tapShot))
        recBtn = btn("record.circle", "Record (⌘R)", #selector(tapRec))
        recLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold); recLabel.textColor = .white
        recLabel.isHidden = true
        for b in [close, shot, recBtn!] { toolbar.addSubview(b) }
        #if !MAS
        ctlBtn = btn("hand.tap", "Control iPhone (click = tap, drag = swipe, type = keyboard)", #selector(tapControl))
        homeBtn = btn("house.fill", "Home Screen", #selector(tapHome))
        toolbar.addSubview(ctlBtn); toolbar.addSubview(homeBtn)
        #endif
        toolbar.addSubview(recLabel)
        toolbar.frame = NSRect(x: 0, y: 0, width: 98, height: 26)
        addSubview(toolbar)
        updateToolbar()
        setMessage(App.waitText)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setMessage(_ s: String) { label.stringValue = s }

    func show(_ pb: CVPixelBuffer) {
        guard let surf = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        screen.contents = surf
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        let ir = Geo.inner(devRect, style)
        screenHost.frame = ir
        screenHost.layer?.cornerRadius = Geo.innerRadius(devRect, style)
        toolbar.frame.origin = NSPoint(x: ((bounds.width - toolbar.frame.width) / 2).rounded(), y: bounds.height - Self.header + 4)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        screen.frame = screenHost.bounds
        let w = ir.width * 0.31, h = ir.width * 0.088
        island.frame = CGRect(x: (ir.width - w) / 2, y: ir.height - h - ir.width * 0.03, width: w, height: h)
        island.cornerRadius = h / 2
        island.isHidden = style == .none || ir.height <= ir.width || !hasVideo
        let sc = window?.backingScaleFactor ?? 2
        let local = CGRect(origin: .zero, size: ir.size)
        if let b = Geo.brandImage(h: Geo.brandHeight(screen: local) * sc) {
            brand.contents = b
            let br = Geo.brandRect(screen: CGRect(origin: .zero, size: CGSize(width: ir.width * sc, height: ir.height * sc)), image: b)
            brand.frame = CGRect(x: br.minX / sc, y: br.minY / sc, width: br.width / sc, height: br.height / sc)
        }
        brand.isHidden = !hasVideo || !License.shared.showsBrand
        CATransaction.commit()
        label.frame = NSRect(x: 16, y: devRect.midY - 60, width: bounds.width - 32, height: 120)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        // near-invisible fill so the transparent rounded corners still catch the mouse (corner resize)
        c.setFillColor(NSColor(white: 0, alpha: 0.004).cgColor); c.fill(bounds)
        Geo.drawBody(c, devRect, style)
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override var isOpaque: Bool { false }

    // MARK: resize from corners / edges, move from anywhere else
    var onResize: ((CGFloat) -> Void)?
    private let grip: CGFloat = 22
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard let sv = superview else { return self }
        let q = convert(p, from: sv)
        guard bounds.contains(q) else { return nil }
        if toolbar.frame.contains(q), let hit = toolbar.hitTest(convert(q, to: toolbar.superview)), hit is NSButton { return hit }
        return self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func edges(_ p: NSPoint) -> (l: Bool, r: Bool, b: Bool, t: Bool) {
        (p.x < grip, p.x > bounds.width - grip, p.y < grip, p.y > bounds.height - grip)
    }
    override func resetCursorRects() {
        let g = grip, w = bounds.width, h = bounds.height
        let rects: [(NSRect, Int)] = [
            (NSRect(x: 0, y: 0, width: g, height: g), 0), (NSRect(x: w - g, y: 0, width: g, height: g), 1),
            (NSRect(x: 0, y: h - g, width: g, height: g), 2), (NSRect(x: w - g, y: h - g, width: g, height: g), 3),
            (NSRect(x: 0, y: g, width: g, height: h - 2 * g), 4), (NSRect(x: w - g, y: g, width: g, height: h - 2 * g), 5),
            (NSRect(x: g, y: 0, width: w - 2 * g, height: g), 6), (NSRect(x: g, y: h - g, width: w - 2 * g, height: g), 7)
        ]
        for (r, i) in rects {
            if #available(macOS 15.0, *) {
                let pos: NSCursor.FrameResizePosition = [.bottomLeft, .bottomRight, .topLeft, .topRight, .left, .right, .bottom, .top][i]
                addCursorRect(r, cursor: .frameResize(position: pos, directions: .all))
            } else {
                addCursorRect(r, cursor: i >= 6 ? .resizeUpDown : (i >= 4 ? .resizeLeftRight : .crosshair))
            }
        }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); window?.invalidateCursorRects(for: self) }

    // MARK: iPhone Control input
    /// point in this view → normalized point on the iPhone screen (0…1, top-left origin), nil if outside the picture
    func phonePoint(_ p: NSPoint) -> CGPoint? {
        let r = screenHost.frame
        guard hasVideo, r.contains(p) else { return nil }
        let vs = videoSize.width > 0 ? videoSize : r.size
        let sc = max(r.width / vs.width, r.height / vs.height)     // resizeAspectFill
        let dw = vs.width * sc, dh = vs.height * sc
        let x = (p.x - r.minX - (r.width - dw) / 2) / dw, y = (p.y - r.minY - (r.height - dh) / 2) / dh
        return CGPoint(x: max(0, min(1, x)), y: max(0, min(1, 1 - y)))
    }
    override var acceptsFirstResponder: Bool { true }
    private var scrollAcc = CGSize.zero, scrollAt: CGPoint?
    override func scrollWheel(with e: NSEvent) {
        #if !MAS
        guard controlling, let n = phonePoint(convert(e.locationInWindow, from: nil)) else { super.scrollWheel(with: e); return }
        if e.phase == .began || scrollAt == nil { scrollAt = n; scrollAcc = .zero }
        scrollAcc.width += e.scrollingDeltaX; scrollAcc.height += e.scrollingDeltaY
        let done = e.phase == .ended || e.phase == .cancelled || (e.phase == [] && e.momentumPhase == [])
        if done, let a = scrollAt {
            let r = screenHost.frame
            let b = CGPoint(x: a.x + scrollAcc.width / max(1, r.width) * 1.6, y: a.y - scrollAcc.height / max(1, r.height) * 1.6)
            if hypot(b.x - a.x, b.y - a.y) > 0.01 { PhoneControl.shared.drag(a, b, seconds: 0.25) }
            scrollAt = nil
        }
        #else
        super.scrollWheel(with: e)
        #endif
    }
    override func keyDown(with e: NSEvent) {
        #if !MAS
        guard controlling else { super.keyDown(with: e); return }
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        var s = e.characters ?? ""
        switch e.keyCode {
        case 51: s = "\u{8}"          // delete
        case 36, 76: s = "\n"         // return
        case 53: PhoneControl.shared.home(); return   // esc = Home
        default: break
        }
        if !s.isEmpty { PhoneControl.shared.type(s) }
        #else
        super.keyDown(with: e)
        #endif
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        #if !MAS
        // ⌘H while controlling = Home screen
        if controlling, e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "h" { PhoneControl.shared.home(); return true }
        #endif
        return super.performKeyEquivalent(with: e)
    }

    override func mouseDown(with e: NSEvent) {
        guard let win = window else { return }
        let ed = edges(convert(e.locationInWindow, from: nil))
        #if !MAS
        if controlling, !(ed.l || ed.r || ed.b || ed.t), let start = phonePoint(convert(e.locationInWindow, from: nil)) {
            let t0 = e.timestamp, p0 = e.locationInWindow
            var moved = false, last = start
            while let ev = win.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if let n = phonePoint(convert(ev.locationInWindow, from: nil)) { last = n }
                if hypot(ev.locationInWindow.x - p0.x, ev.locationInWindow.y - p0.y) > 5 { moved = true }
                if ev.type == .leftMouseUp {
                    let dt = ev.timestamp - t0
                    if moved { PhoneControl.shared.drag(start, last, seconds: dt) }
                    else if dt > 0.6 { PhoneControl.shared.longPress(start) }
                    else { PhoneControl.shared.tap(start) }
                    break
                }
            }
            return
        }
        #endif
        guard ed.l || ed.r || ed.b || ed.t else { win.performDrag(with: e); return }
        let hd = Self.header
        let start = NSEvent.mouseLocation, f0 = win.frame, aspect = f0.width / max(1, f0.height - hd)
        let maxH = (win.screen?.visibleFrame.height ?? 2000) * 1.0
        while let ev = win.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if ev.type == .leftMouseUp { break }
            let m = NSEvent.mouseLocation
            var dx = m.x - start.x, dy = m.y - start.y
            if ed.l { dx = -dx }
            if ed.b { dy = -dy }
            let horiz = ed.l || ed.r, vert = ed.b || ed.t
            var dw: CGFloat
            if horiz && vert { dw = abs(dx) > abs(dy * aspect) ? dx : dy * aspect }
            else if horiz { dw = dx } else { dw = dy * aspect }
            var w = f0.width + dw
            var h = w / aspect + hd
            let minLong: CGFloat = 220
            if max(w, h - hd) < minLong { if w >= h - hd { w = minLong; h = w / aspect + hd } else { h = minLong + hd; w = (h - hd) * aspect } }
            if h > maxH { h = maxH; w = (h - hd) * aspect }
            let x = ed.l ? f0.maxX - w : (horiz ? f0.minX : f0.midX - w / 2)
            let y = ed.t ? f0.minY : f0.maxY - h   // top edge: keep bottom fixed, otherwise keep top fixed
            win.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded()), display: true)
        }
        onResize?(max(win.frame.width, win.frame.height - hd))
    }

    override func magnify(with e: NSEvent) {
        guard let win = window else { return }
        let f = win.frame, s = 1 + e.magnification
        let hd = Self.header
        let w = max(160, f.width * s), h = w * (f.height - hd) / f.width + hd
        win.setFrame(NSRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h), display: true)
        if e.phase == .ended || e.phase == .cancelled { onResize?(max(w, h - hd)) }
    }
}

// MARK: - H.264 decoder (Annex-B from AirPlay)
final class H264Decoder {
    private var fmt: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    private var sps = Data(), pps = Data()
    var onFrame: ((CVPixelBuffer) -> Void)?

    func reset() {
        if let s = session { VTDecompressionSessionInvalidate(s) }
        session = nil; fmt = nil; sps = Data(); pps = Data()
    }

    func decode(_ p: UnsafePointer<UInt8>, _ len: Int) {
        guard len > 5, p[0] == 0 else { return } // p[0]==1 marks invalid packet
        // split on 00 00 00 01
        var starts: [Int] = []
        var i = 0
        while i + 3 < len {
            if p[i] == 0 && p[i+1] == 0 && p[i+2] == 0 && p[i+3] == 1 { starts.append(i + 4); i += 4 } else { i += 1 }
        }
        var newSps: Data?, newPps: Data?
        var avcc = Data()
        for (n, s) in starts.enumerated() {
            let e = n + 1 < starts.count ? starts[n + 1] - 4 : len
            guard e > s else { continue }
            let type = p[s] & 0x1f
            switch type {
            case 7: newSps = Data(bytes: p + s, count: e - s)
            case 8: newPps = Data(bytes: p + s, count: e - s)
            case 1, 5:
                var l = UInt32(e - s).bigEndian
                avcc.append(Data(bytes: &l, count: 4))
                avcc.append(p + s, count: e - s)
            default: break
            }
        }
        if let a = newSps, let b = newPps, a != sps || b != pps || session == nil {
            sps = a; pps = b; makeSession()
        }
        guard let session, let fmt, !avcc.isEmpty else { return }
        var bb: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: avcc.count, flags: 0, blockBufferOut: &bb) == noErr, let bb else { return }
        avcc.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bb, offsetIntoDestination: 0, dataLength: avcc.count) }
        var sb: CMSampleBuffer?
        var size = avcc.count
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: fmt, sampleCount: 1,
                                        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                                        sampleSizeArray: &size, sampleBufferOut: &sb) == noErr, let sb else { return }
        let st = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sb, flags: [], infoFlagsOut: nil) { [weak self] status, _, img, _, _ in
            if status == noErr, let img { self?.onFrame?(img) }
        }
        if st == kVTInvalidSessionErr { makeSession() }
    }

    private func makeSession() {
        if let s = session { VTDecompressionSessionInvalidate(s) }
        session = nil
        var fd: CMVideoFormatDescription?
        let st: OSStatus = sps.withUnsafeBytes { s in
            pps.withUnsafeBytes { q in
                let ptrs: [UnsafePointer<UInt8>] = [s.bindMemory(to: UInt8.self).baseAddress!, q.bindMemory(to: UInt8.self).baseAddress!]
                let sizes = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: 2,
                                                                           parameterSetPointers: ptrs, parameterSetSizes: sizes,
                                                                           nalUnitHeaderLength: 4, formatDescriptionOut: &fd)
            }
        }
        guard st == noErr, let fd else { Log.w("format desc error \(st)"); return }
        fmt = fd
        let attrs: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                    kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
        var s: VTDecompressionSession?
        let r = VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: fd, decoderSpecification: nil,
                                             imageBufferAttributes: attrs as CFDictionary, outputCallback: nil, decompressionSessionOut: &s)
        if r == noErr, let s {
            VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            session = s
            let d = CMVideoFormatDescriptionGetDimensions(fd)
            Log.w("decoder ready \(d.width)x\(d.height)")
        } else { Log.w("VT session error \(r)") }
    }
}

// MARK: - AAC-ELD audio (AirPlay mirroring sound)
final class AirAudio {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let inFmt: AVAudioFormat
    private let outFmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private var conv: AVAudioConverter?
    private var started = false
    private var queued = 0
    private let lock = NSLock()
    var volume: Float = 1 { didSet { node.volume = volume } }

    init() {
        var asbd = AudioStreamBasicDescription(mSampleRate: 44100, mFormatID: kAudioFormatMPEG4AAC_ELD, mFormatFlags: 0,
                                               mBytesPerPacket: 0, mFramesPerPacket: 480, mBytesPerFrame: 0,
                                               mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0)
        inFmt = AVAudioFormat(streamDescription: &asbd)!
        inFmt.magicCookie = Data([0xf8, 0xe8, 0x50, 0x00])
        conv = AVAudioConverter(from: inFmt, to: outFmt)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: outFmt)
    }

    func push(_ p: UnsafePointer<UInt8>, _ len: Int, ct: Int32) {
        guard ct == 8, let conv else { return }
        lock.lock(); defer { lock.unlock() }
        if !started { do { try engine.start(); node.play(); started = true } catch { Log.w("audio start \(error)"); return } }
        if queued > 12 { return } // keep latency low
        let cb = AVAudioCompressedBuffer(format: inFmt, packetCapacity: 1, maximumPacketSize: max(len, 2048))
        memcpy(cb.data, p, len)
        cb.byteLength = UInt32(len); cb.packetCount = 1
        cb.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(len))
        guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: 1024) else { return }
        var given = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return cb
        }
        guard out.frameLength > 0 else { return }
        queued += 1
        node.scheduleBuffer(out) { [weak self] in self?.lock.lock(); self?.queued -= 1; self?.lock.unlock() }
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        if started { node.stop(); engine.stop(); started = false; queued = 0 }
        conv?.reset()
    }
}

// MARK: - Output folders (App Store edition is sandboxed: Pictures/Movies only)
enum Out {
    static func dir(movies: Bool) -> URL {
        #if MAS
        let home = URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir))
        let d = home.appendingPathComponent(movies ? "Movies/Vitrin Mirror" : "Pictures/Vitrin Mirror")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
        #else
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        #endif
    }
}

// MARK: - Recorder (framed video: device frame + app name, transparent background)
final class Recorder {
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var t0: CFTimeInterval = 0
    private let q = DispatchQueue(label: "rec")
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private var body: CIImage?, mask: CIImage?, overlay: CIImage?
    private var innerR = CGRect.zero, outSize = CGSize.zero
    private(set) var url: URL?
    private(set) var startedAt: Date?
    var style: FrameStyle = .black
    var isRecording: Bool { writer != nil || pendingStart }
    private var pendingStart = false

    func start() {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        url = Out.dir(movies: true).appendingPathComponent("Vitrin Mirror Recording \(df.string(from: Date())).mov")
        q.sync { writer = nil; t0 = 0; pendingStart = true }
        startedAt = Date()
    }

    private func layer(_ size: CGSize, _ draw: (CGContext) -> Void, gray: Bool = false) -> CIImage? {
        let cs = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(c)
        return c.makeImage().map { CIImage(cgImage: $0) }
    }

    private func prepare(src: CGSize) {
        let o = Geo.outer(for: src, style: style)
        outSize = CGSize(width: CGFloat(Int(o.width) & ~1), height: CGFloat(Int(o.height) & ~1))
        let r = CGRect(origin: .zero, size: outSize)
        innerR = style == .none ? r : Geo.inner(r, style)
        let irad = Geo.innerRadius(r, style)
        body = layer(outSize) { Geo.drawBody($0, r, self.style) }
        mask = layer(outSize, { c in
            c.setFillColor(gray: 0, alpha: 1); c.fill(r)
            c.addPath(CGPath(roundedRect: self.innerR, cornerWidth: irad, cornerHeight: irad, transform: nil))
            c.setFillColor(gray: 1, alpha: 1); c.fillPath()
        }, gray: true)
        overlay = layer(outSize) { Geo.drawIsland($0, r, self.style); Geo.drawBrand($0, r, self.style) }
    }

    func append(_ pb: CVPixelBuffer) {
        q.async { [self] in
            if pendingStart {
                pendingStart = false
                guard let url else { return }
                prepare(src: CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)))
                guard let wr = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
                var inp = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevcWithAlpha,
                                                                                 AVVideoWidthKey: Int(outSize.width), AVVideoHeightKey: Int(outSize.height)])
                if !wr.canAdd(inp) {
                    inp = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(outSize.width), AVVideoHeightKey: Int(outSize.height)])
                }
                inp.expectsMediaDataInRealTime = true
                wr.add(inp)
                adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: inp, sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: Int(outSize.width), kCVPixelBufferHeightKey as String: Int(outSize.height),
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
                wr.startWriting(); wr.startSession(atSourceTime: .zero)
                writer = wr; input = inp; t0 = CACurrentMediaTime()
            }
            guard let input, let adaptor, writer != nil, input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool,
                  let body, let mask, let overlay else { return }
            var out: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return }
            // video scaled (aspect fill) into the screen area
            let v = CIImage(cvPixelBuffer: pb)
            let sc = max(innerR.width / v.extent.width, innerR.height / v.extent.height)
            let vw = v.extent.width * sc, vh = v.extent.height * sc
            let placed = v.transformed(by: CGAffineTransform(scaleX: sc, y: sc))
                .transformed(by: CGAffineTransform(translationX: innerR.midX - vw / 2, y: innerR.midY - vh / 2))
            let masked = placed.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask])
            let img = overlay.composited(over: masked.composited(over: body))
            ci.render(img, to: out, bounds: CGRect(origin: .zero, size: outSize), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            adaptor.append(out, withPresentationTime: CMTime(seconds: CACurrentMediaTime() - t0, preferredTimescale: 600))
        }
    }

    func stop(_ done: @escaping (URL?) -> Void) {
        startedAt = nil
        q.async { [self] in
            pendingStart = false
            guard let writer, let input else { DispatchQueue.main.async { done(nil) }; return }
            input.markAsFinished()
            let u = url
            writer.finishWriting { DispatchQueue.main.async { done(u) } }
            self.writer = nil; self.input = nil; self.adaptor = nil
        }
    }
}

// MARK: - Mirror window
final class MirrorWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let view: BezelView
    var style: FrameStyle = .black
    var longSide: CGFloat = { let v = UserDefaults.standard.double(forKey: "longSide"); return v > 100 ? CGFloat(v) : 720 }() {
        didSet { UserDefaults.standard.set(Double(longSide), forKey: "longSide") }
    }
    private var videoSize = CGSize(width: 1170, height: 2532)
    private let lock = NSLock()
    private var last: CVPixelBuffer?
    let recorder = Recorder()
    var title: String = "iPhone" { didSet { window.title = title } }

    override init() {
        let o = Geo.outer(for: videoSize, style: .black)
        let sz = NSSize(width: o.width / o.height * 720, height: 720)
        window = KeyWindow(contentRect: NSRect(origin: .zero, size: sz), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        view = BezelView(frame: NSRect(origin: .zero, size: sz))
        super.init()
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.delegate = self
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        view.onResize = { [weak self] l in self?.longSide = l }
        // bought Pro while locked → video comes back right away
        licObs = NotificationCenter.default.addObserver(forName: License.changed, object: nil, queue: .main) { [weak self] _ in
            if License.shared.hasLicense { self?.limitHit = false }
        }
        applySize(animate: false)
        window.center()
    }

    func present() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }

    /// call from any thread
    private var lastPush: CFTimeInterval = 0
    private var limitHit = false
    /// main thread: the free minutes ran out (App stops recording and shows the Pro window)
    var onLocked: (() -> Void)?
    private var licObs: NSObjectProtocol?

    func push(_ pb: CVPixelBuffer) {
        if Updater.shared.blocked { return }    // forced update: no picture until updated
        let now = CACurrentMediaTime()
        let L = License.shared
        if !L.hasLicense {
            if limitHit { return }
            if L.locked {
                limitHit = true
                noVideo("Your \(Int(License.freeMinutes)) free minutes are used up.\n\nGet Vitrin Mirror Pro\nfor unlimited mirroring.", keepSession: true)
                DispatchQueue.main.async { [self] in onLocked?() }
                return
            }
            if lastPush > 0 { let d = now - lastPush; if d > 0 && d < 2 { L.addFreeUse(d) } }
            lastPush = now
        }
        lock.lock(); last = pb; lock.unlock()
        recorder.append(pb)
        let sz = CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        DispatchQueue.main.async { [self] in
            if !view.hasVideo { view.hasVideo = true }
            if sz != videoSize { videoSize = sz; view.videoSize = sz; applySize(animate: true) }
            view.show(pb)
        }
    }

    func noVideo(_ msg: String, keepSession: Bool = false) {
        lastPush = 0
        if !keepSession { limitHit = false }
        DispatchQueue.main.async { [self] in view.hasVideo = false; view.setMessage(msg) }
    }

    func applySize(animate: Bool) {
        view.style = style
        let o = Geo.outer(for: videoSize, style: style)
        let s = longSide / max(o.width, o.height)
        let target = NSSize(width: (o.width * s).rounded(), height: (o.height * s).rounded() + BezelView.header)
        var f = window.frame
        let c = NSPoint(x: f.midX, y: f.midY)
        f.size = target
        f.origin = NSPoint(x: c.x - target.width / 2, y: c.y - target.height / 2)
        if let scr = window.screen?.visibleFrame {
            f.origin.x = min(max(f.origin.x, scr.minX), scr.maxX - f.width)
            f.origin.y = min(max(f.origin.y, scr.minY), scr.maxY - f.height)
        }
        window.setFrame(f, display: true, animate: animate)
    }

    func lastImage() -> CGImage? {
        lock.lock(); let pb = last; lock.unlock()
        guard let pb else { return nil }
        let ci = CIImage(cvPixelBuffer: pb)
        return CIContext().createCGImage(ci, from: ci.extent)
    }
}

// MARK: - Device sources
struct DeviceItem {
    enum Kind { case wired(AVCaptureDevice), airplay }
    var kind: Kind
    var name: String
    var status: String
    var available: Bool
}

#if !MAS
// MARK: - C callbacks
private func ctxApp(_ c: UnsafeMutableRawPointer?) -> App { Unmanaged<App>.fromOpaque(c!).takeUnretainedValue() }
private let cVideo: bz_video_cb = { ctx, data, len, _ in
    guard let data else { return }
    ctxApp(ctx).airVideo(data, Int(len))
}
private let cAudio: bz_audio_cb = { ctx, data, len, ct in
    guard let data else { return }
    ctxApp(ctx).airAudio.push(data, Int(len), ct: ct)
}
private let cEvent: bz_event_cb = { ctx, e, a, b, t in
    let s = t.map { String(cString: $0) } ?? ""
    ctxApp(ctx).airEvent(Int(e), Int(a), Int(b), s)
}

#endif

// MARK: - Welcome window UI pieces
final class Card: NSView {
    var onClick: (() -> Void)?
    private var hover = false { didSet { needsDisplay = true } }
    init(frame: NSRect, symbol: String, title: String) {
        super.init(frame: frame)
        let badge = NSView(frame: NSRect(x: 20, y: frame.height - 54, width: 34, height: 34))
        badge.wantsLayer = true
        badge.layer?.backgroundColor = App.teal.withAlphaComponent(0.14).cgColor
        badge.layer?.cornerRadius = 10
        let ic = NSImageView(frame: badge.bounds.insetBy(dx: 7, dy: 7))
        ic.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        ic.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
        ic.contentTintColor = App.teal
        badge.addSubview(ic)
        addSubview(badge)
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 17, weight: .bold)
        t.frame = NSRect(x: 64, y: frame.height - 47, width: frame.width - 80, height: 22)
        addSubview(t)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 16, yRadius: 16)
        NSColor.controlBackgroundColor.setFill(); p.fill()
        (hover ? App.teal : NSColor.separatorColor).setStroke(); p.lineWidth = hover ? 2 : 1; p.stroke()
    }
    override func mouseEntered(with e: NSEvent) { hover = true }
    override func mouseExited(with e: NSEvent) { hover = false }
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { onClick?() } }
}

final class Pill: NSView {
    private let dot = NSView(), label = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = frame.height / 2
        dot.wantsLayer = true; dot.layer?.cornerRadius = 4
        dot.frame = NSRect(x: 12, y: (frame.height - 8) / 2, width: 8, height: 8)
        label.font = .systemFont(ofSize: 12, weight: .semibold); label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 26, y: (frame.height - 16) / 2, width: frame.width - 36, height: 16)
        addSubview(dot); addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ text: String, color: NSColor) {
        label.stringValue = text; label.textColor = color.blended(withFraction: 0.25, of: .labelColor) ?? color
        dot.layer?.backgroundColor = color.cgColor
        layer?.backgroundColor = color.withAlphaComponent(0.12).cgColor
    }
}

final class ClosureTarget: NSObject {
    let f: () -> Void
    init(_ f: @escaping () -> Void) { self.f = f }
    @objc func fire() { f() }
    private static var key = 0
    static func make(_ owner: NSObject, _ f: @escaping () -> Void) -> ClosureTarget {
        let t = ClosureTarget(f)
        objc_setAssociatedObject(owner, &key, t, .OBJC_ASSOCIATION_RETAIN)
        return t
    }
}

// MARK: - App
final class App: NSObject, NSApplicationDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    var welcome: NSWindow!
    let mirror = MirrorWindow()
    let decoder = H264Decoder()
    let airAudio = AirAudio()
    let session = AVCaptureSession()
    var input: AVCaptureDeviceInput?
    var wiredDevice: AVCaptureDevice?
    let dataOut = AVCaptureVideoDataOutput()
    let capQ = DispatchQueue(label: "cap")
    var airClient: String?          // name of connected iPhone
    var airMirroring = false
    var airReady = false
    var airError: String?
    var lastWiredIDs: [String] = []
    var recordItem: NSMenuItem!
    var topItem: NSMenuItem!

    func applicationWillFinishLaunching(_ n: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:with:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }
    @objc func handleURL(_ e: NSAppleEventDescriptor, with r: NSAppleEventDescriptor) {
        guard let s = e.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let u = URLComponents(string: s) else { return }
        if u.host == "activate", let k = u.queryItems?.first(where: { $0.name == "key" })?.value { LicenseWindow.shared.show(prefill: k) }
        else { LicenseWindow.shared.show() }
    }
    @objc func openLicense() {
        #if MAS
        PaywallWindow.shared.show()
        #else
        LicenseWindow.shared.show()
        #endif
    }
    @objc func buyPro() { openLicense() }

    func applicationDidFinishLaunching(_ n: Notification) {
        License.shared.revalidate()
        Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { _ in License.shared.revalidate() }
        NotificationCenter.default.addObserver(forName: License.changed, object: nil, queue: .main) { [weak self] _ in self?.updatePlanBadge() }
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = Self.makeIcon(512)
        Updater.shared.onBlock = { [weak self] in
            guard let self else { return }
            if self.mirror.recorder.isRecording { self.toggleRecord() }
            self.mirror.window.orderOut(nil)
        }
        Updater.shared.start()
        enableScreenDevices()
        buildMenu()
        buildWelcome()
        decoder.onFrame = { [weak self] pb in self?.mirror.push(pb) }
        mirror.view.onShot = { [weak self] in self?.screenshot() }
        #if !MAS
        mirror.view.onControl = { [weak self] in self?.toggleControl() }
        NotificationCenter.default.addObserver(forName: PhoneControl.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let on = PhoneControl.shared.isOn
            if self.mirror.view.controlling != on { self.mirror.view.controlling = on }
        }
        #endif
        mirror.onLocked = { [weak self] in
            guard let self else { return }
            if self.mirror.recorder.isRecording { self.toggleRecord() }
            NotificationCenter.default.post(name: License.changed, object: nil)
            self.openLicense()
        }
        mirror.view.onRecord = { [weak self] in self?.toggleRecord() }
        mirror.view.onClose = { [weak self] in
            guard let self else { return }
            if self.mirror.recorder.isRecording { self.toggleRecord() }
            self.mirror.window.orderOut(nil)
        }

        session.sessionPreset = .high
        dataOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        dataOut.alwaysDiscardsLateVideoFrames = true
        dataOut.setSampleBufferDelegate(self, queue: capQ)
        if session.canAddOutput(dataOut) { session.addOutput(dataOut) }

        #if MAS
        Store.shared.start()
        #else
        startAirPlay()
        #endif
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(refreshDevices), name: AVCaptureDevice.wasConnectedNotification, object: nil)
        nc.addObserver(self, selector: #selector(refreshDevices), name: AVCaptureDevice.wasDisconnectedNotification, object: nil)
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshDevices() }
        refreshDevices()
        welcome.center(); welcome.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if ProcessInfo.processInfo.environment["VM_SNAPSHOT_WINDOW"] == "Vitrin Mirror Pro" { openLicense() }
        if ProcessInfo.processInfo.environment["VM_CONGRATS"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Congrats.show(on: NSApp.windows.first { $0.title == "Vitrin Mirror Pro" }) } }
        if let demo = ProcessInfo.processInfo.environment["VM_DEMO_IMAGE"], let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: demo) as CFURL, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, img.width, img.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary, &pb)
            if let pb {
                CVPixelBufferLockBaseAddress(pb, [])
                let c = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                c?.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                CVPixelBufferUnlockBaseAddress(pb, [])
                mirror.title = "iPhone"; mirror.present(); mirror.push(pb)
                if let secs = Double(ProcessInfo.processInfo.environment["VM_DEMO_RECORD"] ?? "") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.screenshot(); self.toggleRecord()
                        var n = 0
                        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { t in
                            self.mirror.push(pb); n += 1
                            if Double(n) > secs * 30 { t.invalidate(); self.toggleRecord() }
                        }
                    }
                }
            }
        }
        if let out = ProcessInfo.processInfo.environment["VM_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(ProcessInfo.processInfo.environment["VM_SNAPSHOT_DELAY"] ?? "") ?? 1.5)) {
                var target = self.welcome!
                if let t = ProcessInfo.processInfo.environment["VM_SNAPSHOT_WINDOW"], let w = NSApp.windows.first(where: { $0.title == t }) { target = w }
                guard let v = target.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(1) }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                exit(0)
            }
        }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { if !f { showWelcome() }; return true }
    func applicationWillTerminate(_ n: Notification) {
        #if !MAS
        bz_airplay_stop()
        #endif
    }

    // MARK: AirPlay
    func startAirPlay() {
        let ud = UserDefaults.standard
        var mac = ud.string(forKey: "airplayMAC") ?? ""
        if mac.isEmpty {
            var b = (0..<6).map { _ in UInt8.random(in: 0...255) }
            b[0] = (b[0] & 0xfc) | 0x02
            mac = b.map { String(format: "%02x", $0) }.joined(separator: ":")
            ud.set(mac, forKey: "airplayMAC")
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VitrinMirror")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let key = dir.appendingPathComponent("airplay.pem").path
        #if MAS
        let r: Int32 = -100; _ = key; _ = mac
        #else
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let r = bz_airplay_start(receiverName, mac, key, 1920, 1920, 60, ctx, cVideo, cAudio, cEvent)
        #endif
        airReady = r == 0
        defer { rebuildDeviceList() }
        if r != 0 { airError = "AirPlay error \(r)" }
        Log.w("airplay start = \(r) name=\(receiverName) mac=\(mac)")
    }
    var receiverName: String { UserDefaults.standard.string(forKey: "receiverName") ?? "Vitrin Mirror" }

    func airVideo(_ p: UnsafePointer<UInt8>, _ len: Int) {
        if wiredDevice != nil { return }
        decoder.decode(p, len)
    }

    func airEvent(_ e: Int, _ a: Int, _ b: Int, _ s: String) {
        switch e {
        case 9: Log.w("[\(a)] \(s)")
        case 1:
            let parts = s.split(separator: "|", omittingEmptySubsequences: false)
            Log.w("client \(s)")
            DispatchQueue.main.async { self.airClient = parts.first.map(String.init) ?? "iPhone"; self.rebuildDeviceList() }
        case 2:
            Log.w("mirror started")
            DispatchQueue.main.async {
                self.airMirroring = true
                if self.wiredDevice == nil {
                    self.mirror.title = self.airClient ?? "iPhone"
                    self.mirror.present()
                }
                self.rebuildDeviceList()
            }
        case 3:
            Log.w("mirror stopped (\(s) \(a))")
            DispatchQueue.main.async {
                guard self.airMirroring || self.airClient != nil else { return }
                self.airMirroring = false; self.airClient = nil
                self.decoder.reset(); self.airAudio.stop()
                if self.wiredDevice == nil { self.mirror.noVideo("Mirroring stopped.\n\nOn your iPhone: Control Center ›\nScreen Mirroring › \(self.receiverName)") }
                self.rebuildDeviceList()
            }
        case 4: Log.w("video size \(a)x\(b) \(s)")
        case 5:
            let db = Float(a) / 100
            airAudio.volume = db <= -144 ? 0 : powf(10, db / 20)
        case 6: Log.w("pin \(s)")
        default: break
        }
    }

    // MARK: Wired (cable) capture
    func enableScreenDevices() {
        var p = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
                                          mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                          mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var allow: UInt32 = 1
        CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &p, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow)
    }
    func wiredDevices() -> [AVCaptureDevice] {
        let ds = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
        return ds.devices.filter { $0.modelID.contains("iOS") || $0.manufacturer.contains("Apple") }
    }
    @objc func refreshDevices() {
        let ids = wiredDevices().map(\.uniqueID)
        if let w = wiredDevice, !ids.contains(w.uniqueID) { stopWired() }
        if ids != lastWiredIDs { lastWiredIDs = ids; rebuildDeviceList() }
    }
    func startWired(_ d: AVCaptureDevice) {
        let go = {
            self.session.beginConfiguration()
            if let i = self.input { self.session.removeInput(i) }
            if let i = try? AVCaptureDeviceInput(device: d), self.session.canAddInput(i) { self.session.addInput(i); self.input = i; self.wiredDevice = d }
            self.session.commitConfiguration()
            if !self.session.isRunning { self.capQ.async { self.session.startRunning() } }
            self.mirror.title = d.localizedName
            self.mirror.noVideo("Connecting to \(d.localizedName)…\nUnlock your iPhone.")
            self.mirror.present()
            self.rebuildDeviceList()
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: go()
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { if ok { go() } } }
        default:
            alert("Camera access needed", "macOS shows a cable-connected iPhone as a camera. Allow Vitrin Mirror in System Settings › Privacy & Security › Camera.")
        }
    }
    func stopWired() {
        session.beginConfiguration()
        if let i = input { session.removeInput(i) }
        session.commitConfiguration()
        input = nil; wiredDevice = nil
        mirror.noVideo("iPhone disconnected.")
        rebuildDeviceList()
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        mirror.push(pb)
    }

    // MARK: Welcome window (own design: teal header + two connection cards)
    static var waitText: String {
        #if MAS
        return "Waiting for iPhone…\n\nConnect your iPhone with a cable,\nunlock it and tap “Trust”."
        #else
        let n = UserDefaults.standard.string(forKey: "receiverName") ?? "Vitrin Mirror"
        return "Waiting for iPhone…\n\nOn your iPhone: Control Center ›\nScreen Mirroring › \(n)\n\nor connect it with a cable."
        #endif
    }
    static let teal = NSColor(srgbRed: 0.04, green: 0.72, blue: 0.70, alpha: 1)
    var wirelessPill: Pill!
    var cablePill: Pill!
    let cableList = NSStackView()
    var cableHint: NSTextField!

    func buildWelcome() {
        let W: CGFloat = 720, H: CGFloat = 470
        welcome = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        welcome.titlebarAppearsTransparent = true
        welcome.titleVisibility = .hidden
        welcome.isMovableByWindowBackground = true
        welcome.isReleasedWhenClosed = false
        welcome.standardWindowButton(.zoomButton)?.isHidden = true
        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // header band
        let header = NSView(frame: NSRect(x: 0, y: H - 150, width: W, height: 150))
        header.wantsLayer = true
        let g = CAGradientLayer()
        g.colors = [Self.teal.cgColor, NSColor(srgbRed: 0.02, green: 0.48, blue: 0.52, alpha: 1).cgColor]
        g.startPoint = CGPoint(x: 0, y: 1); g.endPoint = CGPoint(x: 1, y: 0); g.frame = header.bounds
        header.layer?.addSublayer(g)
        root.addSubview(header)
        let icon = NSImageView(frame: NSRect(x: 36, y: 30, width: 84, height: 84))
        icon.image = Self.makeIcon(168)
        header.addSubview(icon)
        let title = NSTextField(labelWithString: "Vitrin Mirror")
        title.font = .systemFont(ofSize: 30, weight: .heavy); title.textColor = .white
        title.frame = NSRect(x: 138, y: 70, width: 400, height: 38)
        header.addSubview(title)
        let sub = NSTextField(labelWithString: {
            #if MAS
            return "Your iPhone, live on your Mac — in a beautiful device frame."
            #else
            return "Your iPhone, live on your Mac — wireless or with a cable."
            #endif
        }())
        sub.font = .systemFont(ofSize: 14, weight: .medium); sub.textColor = NSColor(white: 1, alpha: 0.85)
        sub.frame = NSRect(x: 140, y: 46, width: 520, height: 20)
        header.addSubview(sub)
        let ver = NSTextField(labelWithString: "v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"))
        ver.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold); ver.textColor = NSColor(white: 1, alpha: 0.7)
        ver.alignment = .right
        ver.frame = NSRect(x: W - 120, y: 14, width: 96, height: 16)
        header.addSubview(ver)
        planBadge.bezelStyle = .rounded; planBadge.controlSize = .regular
        planBadge.frame = NSRect(x: W - 190, y: 104, width: 166, height: 28)
        planBadge.target = self; planBadge.action = #selector(openLicense)
        header.addSubview(planBadge)
        updatePlanBadge()

        // cards
        let cw: CGFloat = (W - 36 * 2 - 20) / 2, ch: CGFloat = 212, cy: CGFloat = 86
        #if MAS
        let wireless = Card(frame: NSRect(x: 36, y: cy, width: cw, height: ch), symbol: "photo.on.rectangle", title: "Screenshots")
        wireless.onClick = { [weak self] in self?.frameScreenshot() }
        let steps = ["Take screenshots on your iPhone or iPad", "Copy them to this Mac", "Click here to put them in a frame"]
        #else
        let wireless = Card(frame: NSRect(x: 36, y: cy, width: cw, height: ch), symbol: "dot.radiowaves.left.and.right", title: "Wireless")
        wireless.onClick = { [weak self] in guard let self else { return }; if self.airMirroring { self.mirror.present() } else { self.showAirPlayHelp() } }
        let steps = ["Same Wi-Fi on iPhone and Mac", "Control Center › Screen Mirroring", "Choose “\(receiverName)”"]
        #endif
        root.addSubview(wireless)
        for (i, s) in steps.enumerated() {
            let num = NSTextField(labelWithString: "\(i + 1)")
            num.font = .systemFont(ofSize: 11, weight: .bold); num.textColor = .white; num.alignment = .center
            num.wantsLayer = true; num.layer?.backgroundColor = Self.teal.cgColor; num.layer?.cornerRadius = 9
            num.frame = NSRect(x: 20, y: ch - 92 - CGFloat(i) * 28, width: 18, height: 18)
            let l = NSTextField(labelWithString: s)
            l.font = .systemFont(ofSize: 13); l.textColor = .labelColor; l.lineBreakMode = .byTruncatingTail
            l.frame = NSRect(x: 46, y: ch - 92 - CGFloat(i) * 28, width: cw - 60, height: 18)
            wireless.addSubview(num); wireless.addSubview(l)
        }
        wirelessPill = Pill(frame: NSRect(x: 20, y: 18, width: cw - 40, height: 26))
        wireless.addSubview(wirelessPill)

        let cable = Card(frame: NSRect(x: 36 + cw + 20, y: cy, width: cw, height: ch), symbol: "cable.connector.horizontal", title: "USB Cable")
        cable.onClick = { [weak self] in guard let self else { return }; if let d = self.wiredDevices().first { self.startWired(d) } }
        root.addSubview(cable)
        cableHint = NSTextField(wrappingLabelWithString: "Connect your iPhone with a cable, unlock it and tap “Trust”. It shows up here.")
        cableHint.font = .systemFont(ofSize: 13); cableHint.textColor = .secondaryLabelColor
        cableHint.frame = NSRect(x: 20, y: ch - 140, width: cw - 40, height: 64)
        cable.addSubview(cableHint)
        cableList.orientation = .vertical; cableList.alignment = .leading; cableList.spacing = 6
        cableList.frame = NSRect(x: 16, y: 56, width: cw - 32, height: ch - 120)
        cable.addSubview(cableList)
        cablePill = Pill(frame: NSRect(x: 20, y: 18, width: cw - 40, height: 26))
        cable.addSubview(cablePill)

        // bottom bar
        let frameBtn = NSButton(title: "Frame a Screenshot…", image: NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)!, target: self, action: #selector(frameScreenshot))
        frameBtn.imagePosition = .imageLeading; frameBtn.bezelStyle = .rounded; frameBtn.controlSize = .large
        frameBtn.frame = NSRect(x: 32, y: 26, width: 200, height: 36)
        root.addSubview(frameBtn)
        let open = NSButton(title: "Open Mirror Window", target: self, action: #selector(mirrorPhone))
        open.bezelStyle = .rounded; open.controlSize = .large; open.bezelColor = Self.teal; open.keyEquivalent = "\r"
        open.frame = NSRect(x: W - 232, y: 26, width: 200, height: 36)
        root.addSubview(open)

        welcome.contentView = root
        rebuildDeviceList()
    }

    let planBadge = NSButton(title: "", target: nil, action: nil)
    func updatePlanBadge() {
        let L = License.shared, pro = L.hasLicense
        planBadge.title = pro ? "★  " + L.planLabel : (L.locked ? "Locked · Buy Pro" : "Free · \(L.freeLeftText) left · Buy")
        planBadge.contentTintColor = pro ? .systemGreen : nil
        planBadge.bezelColor = pro ? nil : NSColor.white
    }

    func rebuildDeviceList() {
        guard welcome != nil, wirelessPill != nil else { return }
        #if MAS
        wirelessPill.set("PNG with transparent background", color: Self.teal)
        #else
        if let c = airClient {
            wirelessPill.set(airMirroring ? "Mirroring · \(c)" : "Connecting · \(c)", color: .systemGreen)
        } else if airReady {
            wirelessPill.set("Ready — waiting for iPhone", color: Self.teal)
        } else {
            wirelessPill.set(airError ?? "Not available", color: .systemGray)
        }
        #endif
        cableList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let devs = wiredDevices()
        cableHint.isHidden = !devs.isEmpty
        for d in devs {
            let on = wiredDevice?.uniqueID == d.uniqueID
            let b = NSButton(title: (on ? "●  " : "▶︎  ") + d.localizedName, target: nil, action: nil)
            b.bezelStyle = .recessed; b.showsBorderOnlyWhileMouseInside = true
            b.font = .systemFont(ofSize: 13, weight: .semibold)
            b.contentTintColor = on ? .systemGreen : Self.teal
            let dev = d
            b.target = ClosureTarget.make(b) { [weak self] in self?.startWired(dev) }
            b.action = #selector(ClosureTarget.fire)
            cableList.addArrangedSubview(b)
        }
        if wiredDevice != nil { cablePill.set("Mirroring · \(wiredDevice!.localizedName)", color: .systemGreen) }
        else if !devs.isEmpty { cablePill.set("\(devs.count) iPhone connected — click to start", color: Self.teal) }
        else { cablePill.set("No cable device", color: .systemGray) }
    }

    func showWelcome() { welcome.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    func showMirror() { mirror.present() }
    #if !MAS
    @objc func openControl() { ControlWindow.shared.show() }
    /// toolbar hand button: turn control on/off (opens setup when needed)
    func toggleControl() {
        let c = PhoneControl.shared
        if c.isOn { mirror.view.controlling.toggle(); return }
        ControlWindow.shared.show()
    }
    #endif

    // MARK: Actions
    @objc func mirrorPhone() {
        if let d = wiredDevices().first { startWired(d); return }
        if airMirroring { mirror.present(); return }
        mirror.title = "iPhone"
        mirror.noVideo(Self.waitText)
        mirror.present()
    }
    func showAirPlayHelp() {
        alert("Mirror wirelessly", "1. Make sure iPhone and Mac are on the same Wi-Fi.\n2. On iPhone open Control Center.\n3. Tap Screen Mirroring and choose “\(receiverName)”.\n\nThe screen appears here automatically.")
    }
    func mirrorTV() {
        alert("Apple TV / Vision Pro", "Mirroring Apple TV or Vision Pro is not available in this version yet.")
    }
    @objc func frameScreenshot() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]; p.allowsMultipleSelection = true
        p.message = "Choose iPhone or iPad screenshots to put in a device frame"
        guard p.runModal() == .OK else { return }
        var outs: [URL] = []
        for u in p.urls {
            guard let src = CGImageSourceCreateWithURL(u as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let f = Geo.framed(img, style: mirror.style == .none ? .black : mirror.style) else { continue }
            #if MAS
            let out = Out.dir(movies: false).appendingPathComponent(u.deletingPathExtension().lastPathComponent + " framed.png")
            #else
            let out = u.deletingPathExtension().appendingPathExtension("framed.png")
            #endif
            if write(f, to: out) { outs.append(out) }
        }
        if !outs.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(outs) }
    }
    @discardableResult func write(_ img: CGImage, to u: URL) -> Bool {
        guard let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(d, img, nil)
        return CGImageDestinationFinalize(d)
    }
    @objc func screenshot() {
        guard let img = mirror.lastImage(), let f = Geo.framed(img, style: mirror.style) else { NSSound.beep(); return }
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let u = Out.dir(movies: false).appendingPathComponent("Vitrin Mirror Screenshot \(df.string(from: Date())).png")
        write(f, to: u)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: f, size: .zero)])
        NSSound(named: "Grab")?.play()
    }
    var recTimer: Timer?
    @objc func toggleRecord() {
        if mirror.recorder.isRecording || recordItem.title == "Stop Recording" {
            recTimer?.invalidate(); recTimer = nil
            mirror.view.setRecording(false)
            mirror.recorder.stop { u in
                self.recordItem.title = "Start Recording"
                if let u { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            }
            return
        }
        guard mirror.view.hasVideo else { NSSound.beep(); return }
        mirror.recorder.style = mirror.style
        mirror.recorder.start()
        recordItem.title = "Stop Recording"
        mirror.view.setRecording(true)
        recTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let t = self.mirror.recorder.startedAt else { return }
            self.mirror.view.setRecording(true, elapsed: Date().timeIntervalSince(t))
        }
    }
    @objc func toggleTop(_ s: NSMenuItem) {
        s.state = s.state == .on ? .off : .on
        mirror.window.level = s.state == .on ? .floating : .normal
    }
    @objc func setStyle(_ s: NSMenuItem) {
        guard let st = s.representedObject as? FrameStyle else { return }
        mirror.style = st
        s.menu?.items.filter { $0.representedObject is FrameStyle }.forEach { $0.state = ($0 === s) ? .on : .off }
        mirror.applySize(animate: true)
    }
    @objc func setSize(_ s: NSMenuItem) {
        mirror.longSide = CGFloat(s.tag)
        s.menu?.items.filter { $0.tag >= 300 }.forEach { $0.state = ($0 === s) ? .on : .off }
        mirror.applySize(animate: true)
    }
    @objc func openWelcome() { showWelcome() }
    @objc func renameReceiver() {
        let a = NSAlert(); a.messageText = "Wireless name"; a.informativeText = "This name appears in Screen Mirroring on your iPhone."
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); tf.stringValue = receiverName
        a.accessoryView = tf; a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let n = tf.stringValue.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != receiverName else { return }
        UserDefaults.standard.set(n, forKey: "receiverName")
        #if !MAS
        bz_airplay_stop(); startAirPlay()
        #endif
        rebuildDeviceList()
    }
    func alert(_ t: String, _ m: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = m; a.runModal()
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let am = NSMenu(); appItem.submenu = am
        am.addItem(withTitle: "About Vitrin Mirror", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let upd = NSMenuItem(title: "Check for Updates…", action: #selector(Updater.checkNow), keyEquivalent: ""); upd.target = Updater.shared; am.addItem(upd)
        am.addItem(.separator())
        let lic = NSMenuItem(title: "Vitrin Mirror Pro…", action: #selector(openLicense), keyEquivalent: "l"); lic.target = self; am.addItem(lic)
        #if !MAS
        let buy = NSMenuItem(title: "Buy Pro…", action: #selector(buyPro), keyEquivalent: ""); buy.target = self; am.addItem(buy)
        #endif
        am.addItem(.separator())
        #if !MAS
        let rn = NSMenuItem(title: "Wireless Name…", action: #selector(renameReceiver), keyEquivalent: ""); rn.target = self; am.addItem(rn)
        let ctl = NSMenuItem(title: "iPhone Control (Developer)…", action: #selector(openControl), keyEquivalent: "k"); ctl.keyEquivalentModifierMask = [.command, .option]; ctl.target = self; am.addItem(ctl)
        #endif
        am.addItem(.separator())
        am.addItem(withTitle: "Hide Vitrin Mirror", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        am.addItem(withTitle: "Quit Vitrin Mirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let fm = NSMenu(title: "File"); fileItem.submenu = fm
        let w = NSMenuItem(title: "Welcome Window", action: #selector(openWelcome), keyEquivalent: "0"); w.target = self; fm.addItem(w)
        let m = NSMenuItem(title: "Mirror iPhone or iPad…", action: #selector(mirrorPhone), keyEquivalent: "n"); m.target = self; fm.addItem(m)
        let fr = NSMenuItem(title: "Frame a Screenshot…", action: #selector(frameScreenshot), keyEquivalent: "o"); fr.target = self; fm.addItem(fr)
        fm.addItem(.separator())
        let ss = NSMenuItem(title: "Take Screenshot", action: #selector(screenshot), keyEquivalent: "s"); ss.target = self; fm.addItem(ss)
        recordItem = NSMenuItem(title: "Start Recording", action: #selector(toggleRecord), keyEquivalent: "r"); recordItem.target = self; fm.addItem(recordItem)
        fm.addItem(.separator())
        fm.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let vm = NSMenu(title: "View"); viewItem.submenu = vm
        topItem = NSMenuItem(title: "Float on Top", action: #selector(toggleTop(_:)), keyEquivalent: "t"); topItem.state = .on; topItem.target = self; vm.addItem(topItem)
        vm.addItem(.separator())
        for st in FrameStyle.allCases {
            let it = NSMenuItem(title: st == .none ? st.rawValue : "Frame: \(st.rawValue)", action: #selector(setStyle(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = st; it.state = st == .black ? .on : .off; vm.addItem(it)
        }
        vm.addItem(.separator())
        for (i, (t, px)) in [("Small", 480), ("Medium", 720), ("Large", 900), ("Extra Large", 1100)].enumerated() {
            let it = NSMenuItem(title: "Size: \(t)", action: #selector(setSize(_:)), keyEquivalent: "\(i + 1)")
            it.tag = px; it.target = self; it.state = px == 720 ? .on : .off; vm.addItem(it)
        }
        let winItem = NSMenuItem(); main.addItem(winItem)
        let wm = NSMenu(title: "Window"); winItem.submenu = wm
        wm.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = wm
        NSApp.mainMenu = main
    }

    static func makeIcon(_ s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { r in
            let u = r.width / 512
            // squircle, teal gradient
            let bg = NSBezierPath(roundedRect: r.insetBy(dx: 24 * u, dy: 24 * u), xRadius: 112 * u, yRadius: 112 * u)
            NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.82, blue: 0.78, alpha: 1), NSColor(srgbRed: 0.02, green: 0.42, blue: 0.47, alpha: 1)])!.draw(in: bg, angle: -60)
            // soft light top
            NSGraphicsContext.saveGraphicsState(); bg.addClip()
            NSColor(white: 1, alpha: 0.10).setFill()
            NSBezierPath(ovalIn: NSRect(x: -60 * u, y: 300 * u, width: 640 * u, height: 360 * u)).fill()
            NSGraphicsContext.restoreGraphicsState()
            // reflection (mirrored ghost phone)
            let ghost = NSBezierPath(roundedRect: NSRect(x: 236 * u, y: 128 * u, width: 150 * u, height: 270 * u), xRadius: 36 * u, yRadius: 36 * u)
            NSColor(white: 1, alpha: 0.28).setFill(); ghost.fill()
            // main phone outline
            let ph = NSBezierPath(roundedRect: NSRect(x: 136 * u, y: 104 * u, width: 160 * u, height: 296 * u), xRadius: 40 * u, yRadius: 40 * u)
            NSColor.white.setFill(); ph.fill()
            let scr = NSBezierPath(roundedRect: NSRect(x: 152 * u, y: 120 * u, width: 128 * u, height: 264 * u), xRadius: 28 * u, yRadius: 28 * u)
            NSGradient(colors: [NSColor(srgbRed: 0.85, green: 0.98, blue: 0.97, alpha: 1), NSColor(srgbRed: 0.55, green: 0.90, blue: 0.88, alpha: 1)])!.draw(in: scr, angle: -90)
            // island
            NSColor(srgbRed: 0.02, green: 0.30, blue: 0.33, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 192 * u, y: 356 * u, width: 48 * u, height: 14 * u), xRadius: 7 * u, yRadius: 7 * u).fill()
            // live waves
            NSColor.white.setStroke()
            for (i, rad) in [44.0, 74.0].enumerated() {
                let p = NSBezierPath()
                p.appendArc(withCenter: NSPoint(x: 330 * u, y: 330 * u), radius: CGFloat(rad) * u, startAngle: -20, endAngle: 70)
                p.lineWidth = 16 * u; p.lineCapStyle = .round
                NSColor(white: 1, alpha: i == 0 ? 1 : 0.7).setStroke(); p.stroke()
            }
            return true
        }
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }
/// borderless window that can take keyboard input (typing to the iPhone)
final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

if let i = CommandLine.arguments.firstIndex(of: "--frame"), i + 2 < CommandLine.arguments.count {
    // --frame <in.png> <out.png> [Black|Silver|Titanium]
    let a = CommandLine.arguments
    let st = FrameStyle(rawValue: i + 3 < a.count ? a[i + 3] : "Black") ?? .black
    if let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[i + 1]) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
       let f = Geo.framed(img, style: st), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[i + 2]) as CFURL, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(d, f, nil); CGImageDestinationFinalize(d)
    }
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--export-icon"), i + 1 < CommandLine.arguments.count {
    let img = App.makeIcon(1024)
    var r = NSRect(x: 0, y: 0, width: 1024, height: 1024)
    if let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil) {
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    exit(0)
}
#if !MAS
if let i = CommandLine.arguments.firstIndex(of: "--license-shot"), i + 1 < CommandLine.arguments.count {
    // --license-shot <png>: open the Pro window, wait for the plan prices from the server, save a picture of it, quit
    let out = CommandLine.arguments[i + 1]
    NSApplication.shared.setActivationPolicy(.accessory)
    DispatchQueue.main.async {
        LicenseWindow.shared.show()
        if let m = ProcessInfo.processInfo.environment["VM_SHOT_BUY"] { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { LicenseWindow.shared.testBuy(m) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { LicenseWindow.shared.snapshot(out); exit(0) }
    }
    NSApplication.shared.run()
}
if let i = CommandLine.arguments.firstIndex(of: "--license-test"), i + 1 < CommandLine.arguments.count {
    // --license-test <KEY>: activate → validate → deactivate against the live server (real code path)
    let L = License.shared
    L.activate(CommandLine.arguments[i + 1]) { err in
        print("activate:", err ?? "OK", "| hasLicense:", L.hasLicense, "| plan:", L.planLabel)
        L.revalidate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            print("after validate | hasLicense:", L.hasLicense, "| plan:", L.planLabel, "| showsBrand:", L.showsBrand)
            if let o = ProcessInfo.processInfo.environment["VM_FRAME_OUT"], let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: "/tmp/ph1.png") as CFURL, nil),
               let img = CGImageSourceCreateImageAtIndex(src, 0, nil), let f = Geo.framed(img, style: .black),
               let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: o) as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, f, nil); CGImageDestinationFinalize(d) }
            L.deactivate { print("after deactivate | hasLicense:", L.hasLicense); exit(0) }
        }
    }
    RunLoop.main.run()
}
#endif
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
