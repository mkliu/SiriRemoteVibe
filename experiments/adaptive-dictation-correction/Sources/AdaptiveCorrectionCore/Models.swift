import Foundation

public struct CorrectionContext: Codable, Equatable, Hashable {
    public var left: String
    public var right: String

    public init(left: String, right: String) {
        self.left = left
        self.right = right
    }
}

public struct CorrectionRule: Codable, Equatable, Identifiable {
    public var id: String
    public var wrong: String
    public var corrected: String
    public var contexts: [CorrectionContext]
    public var confirmationCount: Int
    public var rejectionCount: Int
    public var confidence: Double
    public var isEnabled: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var lastAppliedAt: Date?

    public init(
        id: String = UUID().uuidString,
        wrong: String,
        corrected: String,
        contexts: [CorrectionContext],
        confirmationCount: Int = 1,
        rejectionCount: Int = 0,
        confidence: Double? = nil,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastAppliedAt: Date? = nil
    ) {
        self.id = id
        self.wrong = wrong
        self.corrected = corrected
        self.contexts = contexts
        self.confirmationCount = confirmationCount
        self.rejectionCount = rejectionCount
        self.confidence = confidence ?? CorrectionRule.calculateConfidence(
            confirmations: confirmationCount,
            rejections: rejectionCount
        )
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastAppliedAt = lastAppliedAt
    }

    public static func calculateConfidence(confirmations: Int, rejections: Int) -> Double {
        Double(confirmations + 1) / Double(confirmations + rejections + 2)
    }
}

public struct CorrectionMemory: Codable, Equatable {
    public var schemaVersion: Int
    public var rules: [CorrectionRule]

    public init(schemaVersion: Int = 1, rules: [CorrectionRule] = []) {
        self.schemaVersion = schemaVersion
        self.rules = rules
    }
}

public struct CorrectionSpan: Equatable {
    public var wrong: String
    public var corrected: String
    public var context: CorrectionContext
    public var originalRange: Range<Int>

    public init(
        wrong: String,
        corrected: String,
        context: CorrectionContext,
        originalRange: Range<Int>
    ) {
        self.wrong = wrong
        self.corrected = corrected
        self.context = context
        self.originalRange = originalRange
    }
}

public struct LearningResult: Equatable {
    public var learnedRules: [CorrectionRule]
    public var ignoredInsertionSpans: [CorrectionSpan]

    public init(learnedRules: [CorrectionRule], ignoredInsertionSpans: [CorrectionSpan]) {
        self.learnedRules = learnedRules
        self.ignoredInsertionSpans = ignoredInsertionSpans
    }
}

public struct CorrectionCandidate: Equatable {
    public var ruleID: String
    public var wrong: String
    public var corrected: String
    public var range: Range<Int>
    public var confidence: Double
    public var confirmationCount: Int
    public var matchedContextSides: Int
    public var requiredContextSides: Int

    public var hasFullContextMatch: Bool {
        requiredContextSides > 0 && matchedContextSides == requiredContextSides
    }

    public init(
        ruleID: String,
        wrong: String,
        corrected: String,
        range: Range<Int>,
        confidence: Double,
        confirmationCount: Int,
        matchedContextSides: Int,
        requiredContextSides: Int
    ) {
        self.ruleID = ruleID
        self.wrong = wrong
        self.corrected = corrected
        self.range = range
        self.confidence = confidence
        self.confirmationCount = confirmationCount
        self.matchedContextSides = matchedContextSides
        self.requiredContextSides = requiredContextSides
    }
}

public struct ApplicationResult: Equatable {
    public var originalText: String
    public var correctedText: String
    public var applied: [CorrectionCandidate]
    public var suggestions: [CorrectionCandidate]

    public init(
        originalText: String,
        correctedText: String,
        applied: [CorrectionCandidate],
        suggestions: [CorrectionCandidate]
    ) {
        self.originalText = originalText
        self.correctedText = correctedText
        self.applied = applied
        self.suggestions = suggestions
    }
}
