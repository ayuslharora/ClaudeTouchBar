import AppKit

/// A standard macOS Touch Bar button (system shape, font and press effect).
final class Pill: NSButton {
    private let handler: () -> Void

    /// The words on the button. Changes in place.
    var label = "" {
        didSet {
            // Always one line: a second one would be cut off by the edge of the bar.
            let line = NSMutableParagraphStyle()
            line.lineBreakMode = .byTruncatingTail
            line.alignment = .center
            attributedTitle = NSAttributedString(
                string: label.split(whereSeparator: \.isNewline).joined(separator: " "),
                attributes: [.font: Theme.font(13), .foregroundColor: Theme.ivory, .paragraphStyle: line])
        }
    }

    init(_ title: String, tint: NSColor = Theme.surface, width: CGFloat? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        defer { label = title }
        bezelStyle = .rounded
        bezelColor = tint
        target = self
        action = #selector(fire)
        if let width { widthAnchor.constraint(equalToConstant: width).isActive = true }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

/// One line of text, drawn directly: a standard label can swap the font for the system one
/// on the Touch Bar.
final class TextLine: NSView {
    var text = NSAttributedString() {
        didSet { if text != oldValue { needsDisplay = true; setAccessibilityLabel(text.string) } }
    }

    private lazy var widthRule = widthAnchor.constraint(equalToConstant: 0)
    var width: CGFloat {
        get { widthRule.constant }
        set { widthRule.constant = newValue; needsDisplay = true }
    }

    init(width: CGFloat) {
        super.init(frame: .zero)
        widthRule.constant = width
        widthRule.isActive = true
        heightAnchor.constraint(equalToConstant: 30).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        let h = ceil(text.size().height)
        text.draw(with: NSRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// Up to three words, sharing the width equally with a gap between them. Placed by hand, in
/// one step, so a new set never overlaps or keeps the widths of the one before it.
final class WordKeys: NSView {
    private static let gap: CGFloat = 8
    private let keys: [Pill]

    var words: [String] = [] {
        didSet {
            guard words != oldValue else { return }
            for (i, k) in keys.enumerated() {
                k.isHidden = i >= words.count
                if i < words.count { k.label = words[i] }
            }
            place()
        }
    }

    init(accept: @escaping (Int) -> Void) {
        keys = (0..<3).map { i in Pill("") { accept(i) } }
        super.init(frame: .zero)
        for k in keys { k.isHidden = true; addSubview(k) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func place() {
        guard !words.isEmpty, bounds.width > 0 else { return }
        let n = CGFloat(min(words.count, keys.count)), step = (bounds.width + WordKeys.gap) / n
        for (i, k) in keys.enumerated() where !k.isHidden {
            let x = (step * CGFloat(i)).rounded()
            let end = (step * CGFloat(i + 1)).rounded() - WordKeys.gap
            k.frame = k.frame(forAlignmentRect: NSRect(x: x, y: 0, width: end - x, height: bounds.height))
        }
    }

    override func layout() { super.layout(); place() }
}

/// The exact limits, which slide out of the ring at the right, or Claude Today, which slides out from
/// behind the mascot at the left. Each goes back the same way when it closes.
final class Drawer: NSView {
    private static let opening = 0.42, closing = 0.28
    private let strip = CALayer(), edge = CAGradientLayer()
    private var waiting = false                 // to slide out once this view is in the bar
    private var closedAt = Date.distantPast
    private(set) var isOpen = false
    /// Still on the bar, though maybe on its way back into the ring.
    var isShowing: Bool { isOpen || Date() < closedAt }

    var text = NSAttributedString() {
        didSet { if text != oldValue { draw() } }
    }

    /// Shown instead of the text.
    var picture: NSImage? { didSet { if picture !== oldValue { draw() } } }
    private let fromLeft: Bool
    private var away: CGFloat { fromLeft ? -bounds.width : bounds.width }

    init(fromLeft: Bool = false) {
        self.fromLeft = fromLeft
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        strip.anchorPoint = .zero
        strip.isHidden = true
        layer?.addSublayer(strip)
        edge.startPoint = CGPoint(x: 0, y: 0.5); edge.endPoint = CGPoint(x: 1, y: 0.5)
        edge.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        edge.locations = [0, 0.96, 1]
        layer?.mask = edge
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        waiting = true
        setAccessibilityElement(true)
        slideOut()
    }

    /// `atOnce` when something else needs the space now.
    func close(atOnce: Bool = false) {
        if isOpen {
            isOpen = false
            waiting = false
            setAccessibilityElement(false)
            if !atOnce, window != nil, !still {
                closedAt = Date().addingTimeInterval(Drawer.closing)
                move(to: away, in: Drawer.closing, .easeIn)
                return
            }
        } else if !atOnce || !isShowing { return }
        closedAt = .distantPast
        hide()
    }

    /// Called often: puts the text away once it is back in the ring.
    func tidy() { if !isShowing, !strip.isHidden { hide() } }

    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func hide() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.removeAllAnimations()
        strip.isHidden = true
        CATransaction.commit()
    }

    private func slideOut() {
        guard waiting, window != nil, bounds.width > 0 else { return }
        waiting = false
        let from = strip.isHidden ? away : strip.presentation()?.position.x ?? away
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.isHidden = false
        CATransaction.commit()
        move(from: from, to: 0, in: still ? 0 : Drawer.opening, .init(controlPoints: 0.16, 1, 0.3, 1))
    }

    private func move(from: CGFloat? = nil, to x: CGFloat, in time: Double, _ curve: CAMediaTimingFunction) {
        let start = from ?? strip.presentation()?.position.x ?? strip.position.x
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.position.x = x
        CATransaction.commit()
        strip.removeAllAnimations()
        guard time > 0 else { return }
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = start; slide.toValue = x
        slide.duration = time
        slide.timingFunction = curve
        strip.add(slide, forKey: "slide")
    }
    private func move(to x: CGFloat, in time: Double, _ name: CAMediaTimingFunctionName) {
        move(to: x, in: time, CAMediaTimingFunction(name: name))
    }

    private func draw() {
        setAccessibilityLabel(text.string)
        guard picture != nil || text.length > 0, bounds.height > 0 else { return }
        let size = text.size(), text = text
        let image = picture ?? NSImage(size: NSSize(width: ceil(size.width), height: bounds.height), flipped: false) { r in
            text.draw(at: NSPoint(x: 0, y: (r.height - size.height) / 2)); return true
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.contentsScale = 2
        strip.contents = image.layerContents(forContentsScale: 2)
        strip.bounds.size = image.size
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        guard edge.frame != bounds else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        edge.frame = bounds
        CATransaction.commit()
        draw()
        slideOut()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        slideOut()
    }
}

/// The Touch Bar. Normal: mascot · mic · status · limits.
/// When Claude suggests a reply: mascot · mic · the reply, tap to send · limits.
/// While you type to Claude: mascot · mic · three words · limits.
/// When Claude needs permission: mascot · what it wants · Allow / Always / Reject.
/// The same without the buttons, while it isn't certain that they would reach that session.
final class Bar: NSObject, NSTouchBarDelegate {
    /// Fired when the user swipes left-to-right on the bar.
    var onSwipeRight: (() -> Void)?
    let model: Model

    private let mascot = NSImageView()
    private let status = TextLine(width: Bar.wide)
    private let ticker = Ticker()
    private let drawer = Drawer()
    private let today = Today(), todayDrawer = Drawer(fromLeft: true)
    private var todayUntil = Date.distantPast
    private var todayDrawn: ([Today.Project], CGFloat)?
    private var tick = 0
    let voice = Voice()
    let suggest = Suggest()
    private var words: WordKeys!
    /// Holds the status, the words and the suggested reply, one at a time. They share one item
    /// because macOS cross-fades items, which drew the old text over the new words.
    private let middle = NSView()
    private var middleWidth: NSLayoutConstraint!
    private let limits = Limits()
    private var ring: Pill!
    private var detailsUntil = Date.distantPast
    private var reply: Pill!
    private var sendingTo: (session: String, since: Date)?      // a tapped reply on its way
    private var notice = "", noticeUntil = Date.distantPast
    private var mic: Pill!
    private var micLit = false
    private let ask = TextLine(width: 300)
    private var views: [String: NSView] = [:]
    private var layout = Bar.normal

    private static let musings = [
        "Thinking…", "Pondering…", "Noodling on it…", "Connecting the dots…",
        "Mulling it over…", "Having an idea…", "Chasing a thought…", "Percolating…",
    ]
    private static let normal = ["mascot", "mic", "middle", "flex", "limits"]
    private static let permission = ["mascot", "ask", "allow", "always", "reject"]
    private static let asking = ["mascot", "ask", "flex", "limits"]

    init(model: Model) {
        self.model = model
        super.init()
        mascot.imageScaling = .scaleNone
        mascot.widthAnchor.constraint(equalToConstant: Custom.canvas.width).isActive = true
        mascot.heightAnchor.constraint(equalToConstant: Custom.canvas.height).isActive = true


        for v in [mascot, status, ask] as [NSView] {
            let pan = NSPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.allowedTouchTypes = .direct
            v.addGestureRecognizer(pan)
        }
        let blank = NSView()
        blank.widthAnchor.constraint(equalToConstant: 1).isActive = true
        views["blank"] = blank
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tappedMascot))
        tap.allowedTouchTypes = .direct
        mascot.addGestureRecognizer(tap)
        mascot.setAccessibilityLabel("Claude today")
        ticker.translatesAutoresizingMaskIntoConstraints = false
        ticker.isHidden = true
        status.addSubview(ticker)
        drawer.translatesAutoresizingMaskIntoConstraints = false
        status.addSubview(drawer)
        todayDrawer.translatesAutoresizingMaskIntoConstraints = false
        status.addSubview(todayDrawer)
        NSLayoutConstraint.activate([
            todayDrawer.leadingAnchor.constraint(equalTo: status.leadingAnchor), todayDrawer.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            todayDrawer.topAnchor.constraint(equalTo: status.topAnchor), todayDrawer.bottomAnchor.constraint(equalTo: status.bottomAnchor),
            drawer.leadingAnchor.constraint(equalTo: status.leadingAnchor), drawer.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            drawer.topAnchor.constraint(equalTo: status.topAnchor), drawer.bottomAnchor.constraint(equalTo: status.bottomAnchor),
            ticker.leadingAnchor.constraint(equalTo: status.leadingAnchor), ticker.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            ticker.topAnchor.constraint(equalTo: status.topAnchor), ticker.bottomAnchor.constraint(equalTo: status.bottomAnchor),
        ])
        words = WordKeys { [unowned self] in suggest.accept($0) }
        reply = Pill("") { [unowned self] in sendReply() }
        middleWidth = middle.widthAnchor.constraint(equalToConstant: Bar.wide)
        middle.heightAnchor.constraint(equalToConstant: 30).isActive = true
        for v in [status, words, reply] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isHidden = v !== status
            middle.addSubview(v)
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: middle.leadingAnchor),
                v.topAnchor.constraint(equalTo: middle.topAnchor), v.bottomAnchor.constraint(equalTo: middle.bottomAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            middleWidth, words.trailingAnchor.constraint(equalTo: middle.trailingAnchor),
            reply.trailingAnchor.constraint(lessThanOrEqualTo: middle.trailingAnchor),
        ])
        reply.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        views["middle"] = middle
        model.onReplyTaken = { [unowned self] in replyTaken(in: $0) }
        voice.maySend = { [unowned self] in self.model.current?.state != .permission }
        views["mascot"] = mascot; views["ask"] = ask
        mic = Pill("", width: 56) { [unowned self] in voice.toggle() }
        mic.imagePosition = .imageOnly
        mic.setAccessibilityLabel("Talk to Claude")
        paintMic()
        views["mic"] = mic
        ring = Pill("", width: Limits.size.width) { [unowned self] in
            detailsUntil = Date() < detailsUntil ? .distantPast : Date().addingTimeInterval(6)    // tap again to close
            todayUntil = .distantPast
            refresh(tick: tick)         // now, not at the next tick
        }
        ring.isBordered = false
        ring.imagePosition = .imageOnly
        ring.setAccessibilityLabel("Plan limits")
        views["limits"] = ring
        views["allow"] = Pill("Allow", tint: Theme.clayDeep, width: 78) { [unowned self] in answer(Keys.returnKey) }
        views["always"] = Pill("Always", width: 78) { [unowned self] in answer(Keys.digit["2"]!) }
        views["reject"] = Pill("Reject", width: 78) { [unowned self] in answer(Keys.escape) }
    }

    /// Only ever for the session in front of you. Checked again now, as you may have just switched.
    private func answer(_ key: CGKeyCode) {
        if model.canAnswer, Detector.mayPress() { Keys.tap(key) }
    }

    private static func identifiers(_ names: [String]) -> [NSTouchBarItem.Identifier] {
        names.map { $0 == "flex" ? .flexibleSpace : .init("ctb.\($0)") }
    }

    lazy var touchBar: NSTouchBar = {
        let bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = Bar.identifiers(Bar.normal)
        bar.escapeKeyReplacementItemIdentifier = Bar.blank
        return bar
    }()

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard let view = views[identifier.rawValue.replacingOccurrences(of: "ctb.", with: "")] else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = view
        return item
    }

    /// Status text width: up to the limit ring, or shorter while the cross takes its place.
    private static let wide: CGFloat = 500, narrow: CGFloat = 450

    /// macOS draws its close cross in the Esc slot. Filling that slot hides it.
    private static let blank = NSTouchBarItem.Identifier("ctb.blank")
    var closeVisible = false {
        didSet {
            // Make room before the cross appears: the Touch Bar drops items that don't fit.
            if closeVisible { status.width = Bar.narrow; middleWidth.constant = Bar.narrow }
            touchBar.escapeKeyReplacementItemIdentifier = closeVisible ? nil : Bar.blank
            if !closeVisible { status.width = Bar.wide; middleWidth.constant = Bar.wide }
        }
    }

    func showLimitDetails() { detailsUntil = Date().addingTimeInterval(6) }

    // MARK: the suggested reply

    /// Right arrow accepts Claude Code's suggestion, and does no harm if the cursor is
    /// somewhere else. Return follows only once that session says the reply is in its box.
    private func sendReply() {
        guard let offer = model.offer, Detector.mayPress() else { return }
        guard Keys.hasAccess else { say("Turn on Accessibility first"); Keys.requestAccess(); return }
        sendingTo = (offer.session, Date())
        Keys.tap(Keys.rightArrow)
    }

    private func replyTaken(in session: String) {
        guard let s = sendingTo, s.session == session, Date().timeIntervalSince(s.since) < 2,
              model.current?.state != .permission, !model.isElsewhere(session), Detector.mayPress() else { return }
        sendingTo = nil
        Keys.tap(Keys.returnKey)
    }

    /// Claude Today for a few seconds. Tap again to close.
    @objc private func tappedMascot() {
        todayUntil = Date() < todayUntil ? .distantPast : Date().addingTimeInterval(8)
        detailsUntil = .distantPast
        refresh(tick: tick)
    }

    private func say(_ text: String) { notice = text; noticeUntil = Date().addingTimeInterval(4) }

    @objc private func panned(_ g: NSPanGestureRecognizer) {
        if g.state == .ended, g.translation(in: g.view).x > 30 { onSwipeRight?() }
    }

    private func paintMic() {
        let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(.init(paletteColors: [micLit ? Theme.ivory : Theme.clay]))
        mic.image = NSImage(systemSymbolName: micLit ? "waveform" : "mic.fill", accessibilityDescription: "Talk to Claude")?
            .withSymbolConfiguration(cfg)
        mic.bezelColor = micLit ? Theme.clayDeep : Theme.surface      // coral while listening
    }

    /// Called ~8 times a second while the bar is up.
    func refresh(tick: Int) {
        self.tick = tick
        let s = model.current
        var mood = Mood.idle
        var text = "Ready"
        var dim = true
        var fact = false             // numbers and notices, not Claude's voice

        if let s {
            let quiet = Date().timeIntervalSince(s.lastEvent)
            switch s.state {
            case .permission: mood = .alert; text = s.detail.isEmpty ? "Claude needs you" : model.canAnswer ? s.detail : "Needs you: \(s.detail)"
            case .thinking where !s.reading && Date().timeIntervalSince(s.lastTool) < 4:
                mood = .working; text = s.label; dim = false      // let the last step linger
            case .thinking:
                // A new thinking phrase every 3 seconds.
                let words = Bar.musings
                mood = .thinking
                text = words[Int(Date().timeIntervalSinceReferenceDate / 3) % words.count]
                dim = false
            case .working: mood = s.reading ? .reading : .working; text = s.label; dim = false
            case .done:
                if quiet < 60 { mood = .done; text = s.label; dim = false } else { text = "Ready" }
            case .idle: text = "Ready"
            }
            if mood == .idle && quiet > 180 { mood = .sleepy; text = "Resting" }
        }

        if s?.state == .permission { voice.stop() }     // the mic makes way for the prompt
        limits.refresh()
        if tick % 8 == 0 || ring.image == nil { ring.image = limits.ring() }
        if let s = sendingTo, Date().timeIntervalSince(s.since) > 1.5 {
            sendingTo = nil
            say("Click in the Claude terminal, then tap again")
        }
        let noticing = Date() < noticeUntil
        if noticing { text = notice; fact = true }
        if let m = voice.message { text = m; fact = true }
        if voice.listening != micLit { micLit = voice.listening; paintMic() }

        mascot.image = Sprite.image(mood: mood, tick: tick)
        let busy = !fact && [.thinking, .reading, .working].contains(mood)
        status.text = Theme.line(text, size: fact ? 12 : 13,
                                                  color: fact || !dim ? Theme.ivory : Theme.stone, busy: busy ? tick / 2 : nil)
        // The exact limits, for a few seconds after a tap on the ring.
        if voice.message != nil || s?.state == .permission { drawer.close(atOnce: true) }
        else if Date() < detailsUntil { drawer.text = limits.details; drawer.open() }
        else { drawer.close() }
        drawer.tidy()
        // Waiting for you: the recap, if there is one, glides through the free space.
        let recap = s?.state == .idle || s?.state == .done ? s?.recap : nil
        // Claude Today, only after a tap on the mascot.
        today.refresh()
        let tapped = Date() < todayUntil
        let mayShow = !today.projects.isEmpty && !drawer.isShowing && voice.message == nil && !noticing && s?.state != .permission
        if mayShow && tapped {
            if todayDrawn.map({ $0.0 != today.projects || $0.1 != status.width }) ?? true {
                todayDrawn = (today.projects, status.width)
                todayDrawer.picture = today.picture(width: status.width - 14)
            }
            todayDrawer.open()
        } else { todayDrawer.close(atOnce: !mayShow) }
        todayDrawer.tidy()
        if tapped && today.projects.isEmpty && !noticing { status.text = Theme.line("No Claude time yet today", size: 12, color: Theme.ivory) }
        let detailed = drawer.isShowing || (tapped && mayShow)
        if detailed || todayDrawer.isShowing { status.text = NSAttributedString() }
        let gliding = recap != nil && mood != .done && voice.message == nil && !detailed && !todayDrawer.isShowing && !noticing
        if gliding { status.text = NSAttributedString() }
        if ticker.text != recap { ticker.text = recap }
        if ticker.isHidden == gliding { ticker.isHidden = !gliding }
        ask.text = Theme.line(text, color: Theme.ivory)

        suggest.tidy()
        suggest.micOn = voice.message != nil
        if s?.state == .permission { suggest.reset() }
        // Claude Code's suggested reply, until the recap takes over.
        let offer = recap == nil && voice.message == nil && !detailed && !noticing ? model.offer?.text : nil
        if let offer, reply.label != offer + "  ⏎" { reply.label = offer + "  ⏎" }
        let shown: NSView = !suggest.words.isEmpty && !detailed ? words : offer != nil ? reply : status
        if shown === words { words.words = suggest.words }
        for v in [status, words, reply] as [NSView] where v.isHidden != (v !== shown) { v.isHidden = v !== shown }
        let wanted = s?.state == .permission ? (model.canAnswer ? Bar.permission : Bar.asking) : Bar.normal
        if wanted != layout {
            layout = wanted
            touchBar.defaultItemIdentifiers = Bar.identifiers(wanted)
        }
    }

}
