//
//  AppWatcher.swift
//  HyperVibe (config engine integration)
//
//  Tracks the frontmost application and reports a stable identifier so the
//  config engine can switch modes per-app.
//

import AppKit

final class AppWatcher {
    private let onChange: (String) -> Void
    private var token: NSObjectProtocol?

    init(onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        if let app = NSWorkspace.shared.frontmostApplication,
           let id = Self.identifier(for: app) {
            onChange(id)
        }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let app, let id = Self.identifier(for: app) {
                self?.onChange(id)
            }
        }
    }

    private static func identifier(for app: NSRunningApplication) -> String? {
        app.bundleIdentifier
            ?? app.executableURL?.lastPathComponent
            ?? app.localizedName
    }

    deinit {
        if let token = token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }
}
