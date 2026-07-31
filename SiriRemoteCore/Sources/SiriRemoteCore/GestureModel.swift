import Foundation

public struct GestureSettings: Codable, Equatable {
    public var twoFingerTapMaxDuration: Double
    public var twoFingerTapMaxDistance: Double
    public var twoFingerSwipeMaxDuration: Double
    public var twoFingerSwipeMinDistance: Double
    public var ringAppSwitch: RingAppSwitchSettings

    public static let `default` = GestureSettings(
        twoFingerTapMaxDuration: 0.6,
        twoFingerTapMaxDistance: 0.12,
        twoFingerSwipeMaxDuration: 0.8,
        twoFingerSwipeMinDistance: 0.12,
        ringAppSwitch: .default
    )

    public init(
        twoFingerTapMaxDuration: Double,
        twoFingerTapMaxDistance: Double,
        twoFingerSwipeMaxDuration: Double,
        twoFingerSwipeMinDistance: Double,
        ringAppSwitch: RingAppSwitchSettings
    ) {
        self.twoFingerTapMaxDuration = twoFingerTapMaxDuration
        self.twoFingerTapMaxDistance = twoFingerTapMaxDistance
        self.twoFingerSwipeMaxDuration = twoFingerSwipeMaxDuration
        self.twoFingerSwipeMinDistance = twoFingerSwipeMinDistance
        self.ringAppSwitch = ringAppSwitch
    }

    private enum CodingKeys: String, CodingKey {
        case twoFingerTapMaxDuration, twoFingerTapMaxDistance
        case twoFingerSwipeMaxDuration, twoFingerSwipeMinDistance, ringAppSwitch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        twoFingerTapMaxDuration = try c.decodeIfPresent(
            Double.self, forKey: .twoFingerTapMaxDuration) ?? d.twoFingerTapMaxDuration
        twoFingerTapMaxDistance = try c.decodeIfPresent(
            Double.self, forKey: .twoFingerTapMaxDistance) ?? d.twoFingerTapMaxDistance
        twoFingerSwipeMaxDuration = try c.decodeIfPresent(
            Double.self, forKey: .twoFingerSwipeMaxDuration) ?? d.twoFingerSwipeMaxDuration
        twoFingerSwipeMinDistance = try c.decodeIfPresent(
            Double.self, forKey: .twoFingerSwipeMinDistance) ?? d.twoFingerSwipeMinDistance
        ringAppSwitch = try c.decodeIfPresent(
            RingAppSwitchSettings.self, forKey: .ringAppSwitch) ?? .default
    }
}

public struct RingAppSwitchSettings: Codable, Equatable {
    public var enabled: Bool
    public var dwellDuration: Double
    public var dwellMoveTolerance: Double
    public var stepDistance: Double
    public var remoteStepInterval: Double

    public static let `default` = RingAppSwitchSettings(
        enabled: true,
        dwellDuration: 0.3,
        dwellMoveTolerance: 0.06,
        stepDistance: 36,
        remoteStepInterval: 0.18
    )

    public init(
        enabled: Bool,
        dwellDuration: Double,
        dwellMoveTolerance: Double,
        stepDistance: Double,
        remoteStepInterval: Double
    ) {
        self.enabled = enabled
        self.dwellDuration = dwellDuration
        self.dwellMoveTolerance = dwellMoveTolerance
        self.stepDistance = stepDistance
        self.remoteStepInterval = remoteStepInterval
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, dwellDuration, dwellMoveTolerance, stepDistance, remoteStepInterval
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        dwellDuration = try c.decodeIfPresent(Double.self, forKey: .dwellDuration)
            ?? d.dwellDuration
        dwellMoveTolerance = try c.decodeIfPresent(Double.self, forKey: .dwellMoveTolerance)
            ?? d.dwellMoveTolerance
        stepDistance = try c.decodeIfPresent(Double.self, forKey: .stepDistance) ?? d.stepDistance
        remoteStepInterval = try c.decodeIfPresent(Double.self, forKey: .remoteStepInterval)
            ?? d.remoteStepInterval
    }
}

public struct SelectHoldSettings: Codable, Equatable {
    public var enabled: Bool
    public var threshold: Double

    public static let `default` = SelectHoldSettings(enabled: true, threshold: 0.5)

    public init(enabled: Bool, threshold: Double) {
        self.enabled = enabled
        self.threshold = threshold
    }

    private enum CodingKeys: String, CodingKey { case enabled, threshold }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        threshold = try c.decodeIfPresent(Double.self, forKey: .threshold) ?? 0.5
    }
}

public struct SmartBackSettings: Codable, Equatable {
    public var editableAction: Action
    public var nonEditableAction: Action
    public var editableRoles: [String]

    public static let `default` = SmartBackSettings(
        editableAction: .keystroke(keys: "delete"),
        nonEditableAction: .keystroke(keys: "cmd+["),
        editableRoles: ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    )

    public init(editableAction: Action, nonEditableAction: Action, editableRoles: [String]) {
        self.editableAction = editableAction
        self.nonEditableAction = nonEditableAction
        self.editableRoles = editableRoles
    }

    private enum CodingKeys: String, CodingKey {
        case editableAction, nonEditableAction, editableRoles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        editableAction = try c.decodeIfPresent(Action.self, forKey: .editableAction)
            ?? d.editableAction
        nonEditableAction = try c.decodeIfPresent(Action.self, forKey: .nonEditableAction)
            ?? d.nonEditableAction
        editableRoles = try c.decodeIfPresent([String].self, forKey: .editableRoles)
            ?? d.editableRoles
    }
}

public struct AppSwitchProfile: Codable, Equatable {
    public var modifier: String
    public var reverseModifier: String
    public var stepInterval: Double

    public static let defaults = [
        "default": AppSwitchProfile(modifier: "cmd", reverseModifier: "shift", stepInterval: 0),
        "com.microsoft.rdc.macos": AppSwitchProfile(
            modifier: "opt", reverseModifier: "shift", stepInterval: 0.18)
    ]

    public init(modifier: String, reverseModifier: String, stepInterval: Double) {
        self.modifier = modifier
        self.reverseModifier = reverseModifier
        self.stepInterval = stepInterval
    }

    private enum CodingKeys: String, CodingKey { case modifier, reverseModifier, stepInterval }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        modifier = try c.decodeIfPresent(String.self, forKey: .modifier) ?? "cmd"
        reverseModifier = try c.decodeIfPresent(String.self, forKey: .reverseModifier) ?? "shift"
        stepInterval = try c.decodeIfPresent(Double.self, forKey: .stepInterval) ?? 0
    }
}

public enum LayerActivation: String, Codable, Equatable {
    case momentary
    case toggle
    case both
}

public enum TwoFingerGesture: Equatable {
    case tap
    case swipe(SwipeAxisDirection)
}

public enum SwipeAxisDirection: String, Equatable {
    case up, down, left, right
}

public enum GestureClassifier {
    public static func twoFinger(
        duration: Double,
        dx: Double,
        dy: Double,
        settings: GestureSettings
    ) -> TwoFingerGesture? {
        let distance = hypot(dx, dy)
        if duration < settings.twoFingerSwipeMaxDuration,
           distance > settings.twoFingerSwipeMinDistance {
            if abs(dx) >= abs(dy) {
                return .swipe(dx > 0 ? .right : .left)
            }
            return .swipe(dy > 0 ? .up : .down)
        }
        if duration < settings.twoFingerTapMaxDuration,
           distance < settings.twoFingerTapMaxDistance {
            return .tap
        }
        return nil
    }

    public static func smartBackIsEditable(
        role: String?,
        editableAttribute: Bool,
        settings: SmartBackSettings
    ) -> Bool {
        editableAttribute || role.map(settings.editableRoles.contains) == true
    }

    public static func selectStartsDrag(
        duration: Double,
        settings: SelectHoldSettings
    ) -> Bool {
        settings.enabled && duration >= settings.threshold
    }
}
