import AppKit
import QuartzCore

final class RDPVoiceBridge: NSObject, NSWindowDelegate {
    var onFinished: (() -> Void)?

    private var panel: NSPanel?
    private var textView: NSTextView?
    private var targetApp: NSRunningApplication?
    private var target: Target?
    private var fnDown: Keys.HeldKey?
    private var fnStartWork: DispatchWorkItem?
    private var completionTimer: Timer?
    private var releasedAt: CFTimeInterval?
    private var lastText = ""
    private var lastChangeAt: CFTimeInterval = 0

    private static let remoteBundleIDs: Set<String> = [
        "com.microsoft.rdc.macos",
        "com.microsoft.rdc.mac"
    ]

    private enum Target {
        case windows(NSRunningApplication)
        case iPad(NSRunningApplication)

        var app: NSRunningApplication {
            switch self {
            case .windows(let app), .iPad(let app): return app
            }
        }

        var title: String {
            switch self {
            case .windows: return "Voice Input → Windows"
            case .iPad: return "Voice Input → iPad"
            }
        }
    }

    func begin() -> Bool {
        guard panel == nil, let target = Self.remoteTarget() else { return false }

        self.target = target
        targetApp = target.app
        let (panel, textView) = makePanel(title: target.title)
        self.panel = panel
        self.textView = textView
        lastText = ""
        lastChangeAt = CACurrentMediaTime()
        releasedAt = nil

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
        releasedAt = CACurrentMediaTime()
        startCompletionTimer()
    }

    func cancel() {
        guard panel != nil else { return }
        fnStartWork?.cancel()
        fnStartWork = nil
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
        onFinished?()
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSPanel === panel else { return }
        cancel()
    }

    private func makePanel(title: String) -> (NSPanel, NSTextView) {
        let size = NSSize(width: 500, height: 190)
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

        let icon = NSImageView(frame: NSRect(x: 28, y: 116, width: 32, height: 32))
        icon.image = NSImage(
            systemSymbolName: "mic.fill",
            accessibilityDescription: "Voice input"
        )?.withSymbolConfiguration(.init(pointSize: 22, weight: .semibold))
        icon.contentTintColor = .controlAccentColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        container.addSubview(icon)

        let heading = NSTextField(labelWithString: title)
        heading.frame = NSRect(x: 72, y: 132, width: 396, height: 22)
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        heading.textColor = .labelColor
        heading.lineBreakMode = .byTruncatingTail
        container.addSubview(heading)

        let hint = NSTextField(labelWithString: "Speak now, then release Fn to paste automatically")
        hint.frame = NSRect(x: 72, y: 111, width: 396, height: 18)
        hint.font = .systemFont(ofSize: 12.5, weight: .regular)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingTail
        container.addSubview(hint)

        let scroll = NSScrollView(frame: NSRect(x: 24, y: 20, width: 452, height: 78))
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

        let textView = NSTextView(frame: scroll.bounds)
        textView.font = .systemFont(ofSize: 17)
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 10, height: 9)
        scroll.documentView = textView
        container.addSubview(scroll)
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
            deliver(clean)
        } else if now - releasedAt >= 5 {
            timer.invalidate()
            completionTimer = nil
            if clean.isEmpty {
                cancel()
            } else {
                deliver(clean)
            }
        }
    }

    private func deliver(_ text: String) {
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
            case .windows: routingDelay = 0.12
            case .iPad: routingDelay = 0.8
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + routingDelay) {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier
                        == app.processIdentifier else {
                    NSLog("[siriRemote] RDP voice delivery cancelled: target is not frontmost")
                    self?.onFinished?()
                    return
                }
                switch target {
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

    private static func remoteTarget() -> Target? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier
        else { return nil }
        if bundleID == "com.apple.universalcontrol" {
            return .iPad(app)
        }
        return remoteBundleIDs.contains(bundleID) ? .windows(app) : nil
    }
}
