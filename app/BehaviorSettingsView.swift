import SwiftUI

struct BehaviorSettingsView: View {
    let config: Config
    let onSave: (Config) -> Void

    private var layerNames: [String] {
        var names = Set(config.settings.layerActivation.keys)
        for mode in config.modes.values {
            for action in mode.bindings.values {
                if case let .layer(name) = action { names.insert(name) }
            }
        }
        return names.sorted()
    }

    var body: some View {
        Form {
            universalControlSection
            twoFingerSection
            ringSection
            selectSection
            smartBackSection
            appSwitchSection
            layerSection
        }
        .formStyle(.grouped)
    }

    private var universalControlSection: some View {
        Section {
            Toggle(
                "Route mouse and keyboard through Universal Control",
                isOn: setting(\.universalControlInputEnabled))
            LabeledContent("Helper") {
                Text(virtualHIDStatus)
                    .foregroundStyle(VirtualHIDInput.shared.isReady ? .green : .secondary)
            }
        } header: {
            Text("Cross-Device Input")
        } footer: {
            Text("Optional. Requires Karabiner-Elements. Install once with tools/install-virtualhid-helper.sh; when unavailable, input stays local on this Mac.")
        }
    }

    private var virtualHIDStatus: String {
        if VirtualHIDInput.shared.isReady { return "Connected" }
        if FileManager.default.fileExists(atPath: VirtualHIDInput.socketPath) {
            return "Installed, not connected"
        }
        return "Not installed"
    }

    private var twoFingerSection: some View {
        Section("Two-Finger Gestures") {
            settingSlider(
                "Tap maximum time",
                value: setting(\.gestures.twoFingerTapMaxDuration),
                range: 0.15...1.2,
                format: "%.2fs")
            settingSlider(
                "Tap movement tolerance",
                value: setting(\.gestures.twoFingerTapMaxDistance),
                range: 0.02...0.25,
                format: "%.3f")
            settingSlider(
                "Swipe maximum time",
                value: setting(\.gestures.twoFingerSwipeMaxDuration),
                range: 0.2...1.5,
                format: "%.2fs")
            settingSlider(
                "Swipe minimum distance",
                value: setting(\.gestures.twoFingerSwipeMinDistance),
                range: 0.04...0.35,
                format: "%.3f")
        }
    }

    private var ringSection: some View {
        Section {
            Toggle("Enable dwell-to-switch apps",
                   isOn: setting(\.gestures.ringAppSwitch.enabled))
            settingSlider(
                "Dwell time",
                value: setting(\.gestures.ringAppSwitch.dwellDuration),
                range: 0.15...1.0,
                format: "%.2fs")
            settingSlider(
                "Dwell movement tolerance",
                value: setting(\.gestures.ringAppSwitch.dwellMoveTolerance),
                range: 0.01...0.15,
                format: "%.3f")
            settingSlider(
                "Selection step distance",
                value: setting(\.gestures.ringAppSwitch.stepDistance),
                range: 12...80,
                format: "%.0f px")
            settingSlider(
                "Remote Desktop step interval",
                value: setting(\.gestures.ringAppSwitch.remoteStepInterval),
                range: 0...0.5,
                format: "%.2fs")
        } header: {
            Text("Outer Ring App Switch")
        } footer: {
            Text("Immediate rotation still scrolls. Holding still for the dwell time enters app switching.")
        }
    }

    private var selectSection: some View {
        Section {
            Toggle("Hold Select for sticky drag", isOn: setting(\.selectHold.enabled))
            settingSlider(
                "Drag hold time",
                value: setting(\.selectHold.threshold),
                range: 0.2...1.5,
                format: "%.2fs")
        } header: {
            Text("Center Button")
        }
    }

    private var smartBackSection: some View {
        Section {
            LabeledContent("Editable control") {
                TextField("delete", text: actionKeys(\.smartBack.editableAction))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            LabeledContent("Non-editable control") {
                TextField("cmd+[", text: actionKeys(\.smartBack.nonEditableAction))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            LabeledContent("Editable AX roles") {
                TextField("AXTextField, AXTextArea",
                          text: stringList(\.smartBack.editableRoles))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 250)
            }
        } header: {
            Text("Smart Back")
        } footer: {
            Text("Key combinations use config syntax such as delete, cmd+[, or ctrl+w.")
        }
    }

    private var appSwitchSection: some View {
        Section {
            profileRow("Mac", key: "default")
            profileRow("Microsoft Remote Desktop", key: "com.microsoft.rdc.macos")
        } header: {
            Text("App Switch Profiles")
        } footer: {
            Text("The active profile is captured when the ring dwell begins and stays fixed until release.")
        }
    }

    @ViewBuilder private var layerSection: some View {
        if !layerNames.isEmpty {
            Section("Layer Activation") {
                ForEach(layerNames, id: \.self) { name in
                    Picker(name, selection: layerActivation(name)) {
                        Text("Momentary").tag(LayerActivation.momentary)
                        Text("Toggle").tag(LayerActivation.toggle)
                        Text("Both").tag(LayerActivation.both)
                    }
                }
            }
        }
    }

    private func profileRow(_ title: String, key: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium))
            HStack {
                Picker("Modifier", selection: profileModifier(key)) {
                    Text("Command").tag("cmd")
                    Text("Option / Alt").tag("opt")
                }
                Picker("Reverse", selection: profileReverseModifier(key)) {
                    Text("Shift").tag("shift")
                    Text("None").tag("none")
                    Text("Control").tag("ctrl")
                    Text("Option").tag("opt")
                    Text("Command").tag("cmd")
                }
                Spacer()
                Text("Delay")
                TextField("0.00", value: profileStepInterval(key), format: .number.precision(.fractionLength(2)))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                Text("s").foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
        }
        .padding(.vertical, 2)
    }

    private func setting<T>(_ path: WritableKeyPath<Config.Settings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: path] },
            set: { value in
                onSave(config.withSettingsUpdated { $0[keyPath: path] = value })
            })
    }

    private func actionKeys(_ path: WritableKeyPath<Config.Settings, Action>) -> Binding<String> {
        Binding(
            get: {
                guard case let .keystroke(keys) = config.settings[keyPath: path] else { return "" }
                return keys
            },
            set: { keys in
                onSave(config.withSettingsUpdated {
                    $0[keyPath: path] = .keystroke(keys: keys)
                })
            })
    }

    private func stringList(_ path: WritableKeyPath<Config.Settings, [String]>) -> Binding<String> {
        Binding(
            get: { config.settings[keyPath: path].joined(separator: ", ") },
            set: { value in
                let items = value.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                onSave(config.withSettingsUpdated { $0[keyPath: path] = items })
            })
    }

    private func profile(_ key: String) -> AppSwitchProfile {
        config.settings.appSwitchProfiles[key]
            ?? AppSwitchProfile.defaults[key]
            ?? AppSwitchProfile.defaults["default"]!
    }

    private func updateProfile(_ key: String, _ update: (inout AppSwitchProfile) -> Void) {
        onSave(config.withSettingsUpdated {
            var value = $0.appSwitchProfiles[key]
                ?? AppSwitchProfile.defaults[key]
                ?? AppSwitchProfile.defaults["default"]!
            update(&value)
            $0.appSwitchProfiles[key] = value
        })
    }

    private func profileModifier(_ key: String) -> Binding<String> {
        Binding(get: { profile(key).modifier },
                set: { value in updateProfile(key) { $0.modifier = value } })
    }

    private func profileReverseModifier(_ key: String) -> Binding<String> {
        Binding(get: { profile(key).reverseModifier },
                set: { value in updateProfile(key) { $0.reverseModifier = value } })
    }

    private func profileStepInterval(_ key: String) -> Binding<Double> {
        Binding(get: { profile(key).stepInterval },
                set: { value in updateProfile(key) { $0.stepInterval = max(0, value) } })
    }

    private func layerActivation(_ name: String) -> Binding<LayerActivation> {
        Binding(
            get: { config.settings.layerActivation[name] ?? .both },
            set: { value in
                onSave(config.withSettingsUpdated { $0.layerActivation[name] = value })
            })
    }

    private func settingSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
        .padding(.vertical, 2)
    }
}
