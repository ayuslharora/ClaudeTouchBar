import AppKit

/// A standard macOS Touch Bar button (system shape, font and press effect).
final class Pill: NSButton {
    private let handler: () -> Void

    /// The words on the button. Changes in place.
    var label = "" {
        didSet {
            attributedTitle = NSAttributedString(string: label, attributes: [
                .font: Theme.font(13), .foregroundColor: Theme.ivory])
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
    let voice = Voice()
    let suggest = Suggest()
    private var wordKeys: [Pill] = []
    private var wordsWidth: NSLayoutConstraint!
    private var replyWidth: NSLayoutConstraint!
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
    private static let normal = ["mascot", "mic", "status", "flex", "limits"]
    private static let typing = ["mascot", "mic", "words", "flex", "limits"]
    private static let replying = ["mascot", "mic", "reply", "flex", "limits"]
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
        ticker.translatesAutoresizingMaskIntoConstraints = false
        ticker.isHidden = true
        status.addSubview(ticker)
        NSLayoutConstraint.activate([
            ticker.leadingAnchor.constraint(equalTo: status.leadingAnchor), ticker.trailingAnchor.constraint(equalTo: status.trailingAnchor),
            ticker.topAnchor.constraint(equalTo: status.topAnchor), ticker.bottomAnchor.constraint(equalTo: status.bottomAnchor),
        ])
        wordKeys = (0..<3).map { i in Pill("") { [unowned self] in suggest.accept(i) } }
        let words = NSStackView(views: wordKeys)
        words.spacing = 8
        words.distribution = .fillEqually
        wordsWidth = words.widthAnchor.constraint(equalToConstant: Bar.wide)
        wordsWidth.isActive = true
        views["words"] = words
        reply = Pill("") { [unowned self] in sendReply() }
        reply.lineBreakMode = .byTruncatingTail
        replyWidth = reply.widthAnchor.constraint(lessThanOrEqualToConstant: Bar.wide)
        replyWidth.isActive = true
        views["reply"] = reply
        model.onReplyTaken = { [unowned self] in replyTaken(in: $0) }
        voice.maySend = { [unowned self] in self.model.current?.state != .permission }
        views["mascot"] = mascot; views["status"] = status; views["ask"] = ask
        mic = Pill("", width: 56) { [unowned self] in voice.toggle() }
        mic.imagePosition = .imageOnly
        mic.setAccessibilityLabel("Talk to Claude")
        paintMic()
        views["mic"] = mic
        ring = Pill("", width: Limits.size.width) { [unowned self] in
            detailsUntil = Date() < detailsUntil ? .distantPast : Date().addingTimeInterval(6)    // tap again to close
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
            if closeVisible { status.width = Bar.narrow; wordsWidth.constant = Bar.narrow; replyWidth.constant = Bar.narrow }
            touchBar.escapeKeyReplacementItemIdentifier = closeVisible ? nil : Bar.blank
            if !closeVisible { status.width = Bar.wide; wordsWidth.constant = Bar.wide; replyWidth.constant = Bar.wide }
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
        if Date() < detailsUntil && voice.message == nil { status.text = limits.details }
        // Waiting for you: the recap, if there is one, glides through the free space.
        let recap = s?.state == .idle || s?.state == .done ? s?.recap : nil
        let gliding = recap != nil && mood != .done && voice.message == nil && Date() >= detailsUntil && !noticing
        if gliding { status.text = NSAttributedString() }
        if ticker.text != recap { ticker.text = recap }
        if ticker.isHidden == gliding { ticker.isHidden = !gliding }
        ask.text = Theme.line(text, color: Theme.ivory)

        suggest.tidy()
        suggest.micOn = voice.message != nil
        if s?.state == .permission { suggest.reset() }
        let words = suggest.words
        if !words.isEmpty {
            for (i, k) in wordKeys.enumerated() {
                let word = i < words.count ? words[i] : ""
                if k.label != word { k.label = word }
                if k.isHidden != word.isEmpty { k.isHidden = word.isEmpty }
            }
        }
        // Claude Code's suggested reply, until the recap takes over.
        let offer = recap == nil && voice.message == nil && Date() >= detailsUntil && !noticing ? model.offer?.text : nil
        if let offer, reply.label != offer + "  ⏎" { reply.label = offer + "  ⏎" }
        let wanted = s?.state == .permission ? (model.canAnswer ? Bar.permission : Bar.asking)
            : !words.isEmpty && Date() >= detailsUntil ? Bar.typing
            : offer != nil ? Bar.replying : Bar.normal
        if wanted != layout {
            layout = wanted
            touchBar.defaultItemIdentifiers = Bar.identifiers(wanted)
        }
    }

}
