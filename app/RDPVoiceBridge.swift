import AppKit
import QuartzCore

private final class VoiceInputTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        let insertsNewline = event.keyCode == 36 || event.keyCode == 76
        let keepsNewline = event.modifierFlags.intersection([.shift, .option, .control]).isEmpty == false
        if insertsNewline, !keepsNewline, !hasMarkedText() {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }
}

final class RDPVoiceBridge: NSObject, NSWindowDelegate {
    var onFinished: (() -> Void)?
    var correctionPreviewDelay: TimeInterval = 0.5

    private var panel: NSPanel?
    private var textView: NSTextView?
    private var targetApp: NSRunningApplication?
    private var target: Target?
    private var fnDown: Keys.HeldKey?
    private var fnStartWork: DispatchWorkItem?
    private var autoSubmitWork: DispatchWorkItem?
    private var completionTimer: Timer?
    private var releasedAt: CFTimeInterval?
    private var lastText = ""
    private var lastChangeAt: CFTimeInterval = 0
    private var recognizedText: String?
    private var editingBaseline: String?
    private var appliedCorrections: [CorrectionCandidate] = []
    private var isReadyToSubmit = false
    private weak var sendButton: NSButton?
    private weak var statusLabel: NSTextField?
    private var lastExternalApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    private let correctionStore: CorrectionStore
    private var correctionEngine: CorrectionEngine

    private static let remoteBundleIDs: Set<String> = [
        "com.microsoft.rdc.macos",
        "com.microsoft.rdc.mac"
    ]

    override init() {
        let store = CorrectionStore(
            fileURL: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".siri-remote-forge/adaptive-corrections.json")
        )
        correctionStore = store
        do {
            correctionEngine = CorrectionEngine(memory: try store.load())
        } catch {
            NSLog("[siriRemote] failed to load adaptive corrections: \(error)")
            correctionEngine = CorrectionEngine()
        }
        super.init()
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.rememberExternalApp(
                notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication
            )
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    private enum Target {
        case mac(NSRunningApplication)
        case windows(NSRunningApplication)
        case iPad(NSRunningApplication)

        var app: NSRunningApplication {
            switch self {
            case .mac(let app), .windows(let app), .iPad(let app): return app
            }
        }

        var title: String {
            switch self {
            case .mac: return "Voice Input"
            case .windows: return "Voice Input → Windows"
            case .iPad: return "Voice Input → iPad"
            }
        }
    }

    func begin() -> Bool {
        guard panel == nil else {
            rmDebug("🗣 voice bridge begin rejected: panel already exists")
            return false
        }
        guard let target = remoteTarget() else {
            let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "<none>"
            rmDebug("🗣 voice bridge begin rejected: no external target (frontmost=\(frontmost))")
            return false
        }

        self.target = target
        targetApp = target.app
        rmDebug("🗣 voice bridge begin target=\(target.app.bundleIdentifier ?? "<unknown>")")
        let (panel, textView) = makePanel(title: target.title)
        self.panel = panel
        self.textView = textView
        lastText = ""
        lastChangeAt = CACurrentMediaTime()
        releasedAt = nil
        autoSubmitWork?.cancel()
        autoSubmitWork = nil
        recognizedText = nil
        editingBaseline = nil
        appliedCorrections = []
        isReadyToSubmit = false

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel != nil else { return }
            self.panel?.makeFirstResponder(self.textView)
            self.fnDown = Keys.holdBegin("fn", route: .local)
        }
        fnStartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        return true
    }

    func end() {
        guard panel != nil else { return }
        fnStartWork?.cancel()
        fnStartWork = nil
        if let fnDown {
            Keys.holdEnd(fnDown)
            self.fnDown = nil
        }
        statusLabel?.stringValue = "Finishing dictation…"
        releasedAt = CACurrentMediaTime()
        startCompletionTimer()
    }

    func submitIfReady() -> Bool {
        guard isReadyToSubmit else { return false }
        submit()
        return true
    }

    func cancel() {
        guard panel != nil else { return }
        let appToRestore = targetApp
        fnStartWork?.cancel()
        fnStartWork = nil
        autoSubmitWork?.cancel()
        autoSubmitWork = nil
        completionTimer?.invalidate()
        completionTimer = nil
        if let fnDown {
            Keys.holdEnd(fnDown)
            self.fnDown = nil
        }
        panel?.orderOut(nil)
        panel = nil
        textView = nil
        targetApp = nil
        target = nil
        releasedAt = nil
        recognizedText = nil
        editingBaseline = nil
        appliedCorrections = []
        isReadyToSubmit = false
        sendButton = nil
        statusLabel = nil
        if let appToRestore, !appToRestore.isTerminated {
            DispatchQueue.main.async {
                _ = appToRestore.activate(options: [.activateAllWindows])
            }
        }
        onFinished?()
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSPanel === panel else { return }
        cancel()
    }

    private func makePanel(title: String) -> (NSPanel, NSTextView) {
        let size = NSSize(width: 420, height: 132)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .utilityWindow
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 18
        container.layer?.cornerCurve = .continuous
        container.layer?.borderWidth = 0.7
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        container.layer?.masksToBounds = true

        let background = NSVisualEffectView(frame: container.bounds)
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.alphaValue = 0.90
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        container.addSubview(background)

        let glassTint = NSView(frame: container.bounds)
        glassTint.wantsLayer = true
        let sheen = CAGradientLayer()
        sheen.frame = glassTint.bounds
        sheen.colors = [
            NSColor.white.withAlphaComponent(0.16).cgColor,
            NSColor.controlAccentColor.withAlphaComponent(0.035).cgColor,
            NSColor.black.withAlphaComponent(0.06).cgColor
        ]
        sheen.locations = [0, 0.48, 1]
        sheen.startPoint = CGPoint(x: 0.15, y: 1)
        sheen.endPoint = CGPoint(x: 0.85, y: 0)
        glassTint.layer?.addSublayer(sheen)
        container.addSubview(glassTint)

        let icon = NSImageView(frame: NSRect(x: 26, y: 49, width: 30, height: 30))
        icon.image = NSImage(
            systemSymbolName: "mic.fill",
            accessibilityDescription: "Voice input"
        )?.withSymbolConfiguration(.init(pointSize: 22, weight: .semibold))
        icon.contentTintColor = .controlAccentColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        container.addSubview(icon)

        let scroll = NSScrollView(frame: NSRect(x: 68, y: 38, width: 286, height: 76))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.backgroundColor = NSColor.windowBackgroundColor
            .withAlphaComponent(0.46).cgColor
        scroll.layer?.cornerRadius = 11
        scroll.layer?.cornerCurve = .continuous
        scroll.layer?.borderWidth = 0.5
        scroll.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        scroll.layer?.masksToBounds = true

        let textView = VoiceInputTextView(frame: scroll.bounds)
        textView.font = .systemFont(ofSize: 17)
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 10, height: 9)
        textView.onSubmit = { [weak self] in self?.submit() }
        textView.onCancel = { [weak self] in self?.cancel() }
        scroll.documentView = textView
        container.addSubview(scroll)

        let send = NSButton(frame: NSRect(x: 366, y: 60, width: 30, height: 30))
        send.image = NSImage(
            systemSymbolName: "arrow.up.circle.fill",
            accessibilityDescription: "Send voice input"
        )?.withSymbolConfiguration(.init(pointSize: 23, weight: .semibold))
        send.contentTintColor = .controlAccentColor
        send.isBordered = false
        send.isEnabled = false
        send.toolTip = "Send (Return)"
        send.target = self
        send.action = #selector(submit)
        container.addSubview(send)
        sendButton = send

        let status = NSTextField(labelWithString: "Listening…")
        status.frame = NSRect(x: 68, y: 12, width: 328, height: 16)
        status.font = .systemFont(ofSize: 11, weight: .medium)
        status.textColor = .secondaryLabelColor
        status.alignment = .center
        container.addSubview(status)
        statusLabel = status
        panel.contentView = container

        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) })
            ?? NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.minY + frame.height * 0.18
            ))
        } else {
            panel.center()
        }
        return (panel, textView)
    }

    private func startCompletionTimer() {
        completionTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            self?.checkForCompletion(timer: timer)
        }
        completionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func checkForCompletion(timer: Timer) {
        guard let textView, let releasedAt else {
            timer.invalidate()
            return
        }
        let now = CACurrentMediaTime()
        let text = textView.string
        if text != lastText {
            lastText = text
            lastChangeAt = now
        }

        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let settled = !clean.isEmpty && !textView.hasMarkedText()
            && now - lastChangeAt >= 0.25
        if settled {
            timer.invalidate()
            completionTimer = nil
            prepareForEditing(clean)
        } else if now - releasedAt >= 5 {
            timer.invalidate()
            completionTimer = nil
            if clean.isEmpty {
                cancel()
            } else {
                prepareForEditing(clean)
            }
        }
    }

    private func prepareForEditing(_ text: String) {
        guard let textView else { return }
        releasedAt = nil
        let hotwordApplication = HotwordStore.shared.applyWithRanges(to: text)
        let result = correctionEngine.apply(to: hotwordApplication.text)
        if result.correctedText != text {
            textView.string = result.correctedText
            let ranges = result.correctedText == hotwordApplication.text
                ? hotwordApplication.replacementRanges
                : [NSRange(location: 0, length: result.correctedText.utf16.count)]
            for range in ranges where NSMaxRange(range) <= textView.string.utf16.count {
                textView.textStorage?.addAttribute(
                    .backgroundColor,
                    value: NSColor.controlAccentColor.withAlphaComponent(0.3),
                    range: range
                )
            }
            textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        }
        statusLabel?.stringValue = result.correctedText == text
            ? "Sending…"
            : "Corrected  ·  Sending…"
        saveCorrectionMemory()
        rmDebug("🗣 voice bridge corrected; showing result before automatic submit")

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel != nil else { return }
            self.autoSubmitWork = nil
            self.deliver(result.correctedText)
        }
        autoSubmitWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(0, correctionPreviewDelay),
            execute: work
        )
    }

    @objc private func submit() {
        guard isReadyToSubmit, let textView else { return }
        let finalText = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty else { return }

        if let recognizedText,
           finalText == recognizedText,
           !appliedCorrections.isEmpty {
            for correction in appliedCorrections {
                correctionEngine.reject(ruleID: correction.ruleID)
            }
        } else if let editingBaseline, finalText != editingBaseline {
            HotwordStore.shared.learnVariants(original: editingBaseline, edited: finalText)
            correctionEngine.learn(original: editingBaseline, edited: finalText)
        }
        saveCorrectionMemory()
        rmDebug("🗣 voice bridge submitted")
        deliver(finalText)
    }

    private func saveCorrectionMemory() {
        do {
            try correctionStore.save(correctionEngine.memory)
        } catch {
            NSLog("[siriRemote] failed to save adaptive corrections: \(error)")
        }
    }

    private func deliver(_ text: String) {
        autoSubmitWork?.cancel()
        autoSubmitWork = nil
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        panel?.orderOut(nil)
        panel = nil
        textView = nil
        releasedAt = nil

        guard let target, let app = targetApp else {
            onFinished?()
            return
        }
        targetApp = nil
        self.target = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard app.activate(options: [.activateAllWindows]) else {
                NSLog("[siriRemote] voice delivery cancelled: target activation failed")
                self?.onFinished?()
                return
            }
            let routingDelay: TimeInterval
            switch target {
            case .mac, .windows: routingDelay = 0.12
            case .iPad: routingDelay = 0.8
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + routingDelay) {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier
                        == app.processIdentifier else {
                    NSLog("[siriRemote] voice delivery cancelled: target is not frontmost")
                    self?.onFinished?()
                    return
                }
                switch target {
                case .mac:
                    Keys.synthesize("cmd+v", route: .local)
                case .windows:
                    Keys.synthesize("ctrl+v", route: .local)
                case .iPad:
                    // The iPad target is itself a Windows Remote session. Command maps to the
                    // Windows key there (opening Start), while Windows paste remains Control+V.
                    guard let combo = KeyMap.parse("ctrl+v"),
                          VirtualHIDInput.shared.synthesize(combo)
                    else {
                        NSLog("[siriRemote] iPad voice delivery cancelled: VirtualHID unavailable")
                        self?.onFinished?()
                        return
                    }
                }
                self?.onFinished?()
            }
        }
    }

    private func rememberExternalApp(_ app: NSRunningApplication?) {
        guard let app,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              !app.isTerminated
        else { return }
        lastExternalApp = app
    }

    private func remoteTarget() -> Target? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        let app: NSRunningApplication?
        if let frontmost,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            app = frontmost
        } else {
            app = frontmostWindowApplication() ?? lastExternalApp
        }
        guard let app, !app.isTerminated else { return nil }
        rememberExternalApp(app)
        if app.bundleIdentifier == "com.apple.universalcontrol" {
            return .iPad(app)
        }
        if let bundleID = app.bundleIdentifier,
           Self.remoteBundleIDs.contains(bundleID) {
            return .windows(app)
        }
        return .mac(app)
    }

    private func frontmostWindowApplication() -> NSRunningApplication? {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        for window in windows {
            guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let owner = window[kCGWindowOwnerPID as String] as? NSNumber
            else { continue }
            let pid = pid_t(owner.int32Value)
            guard pid != ownPID,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  !app.isTerminated
            else { continue }
            return app
        }
        return nil
    }
}
