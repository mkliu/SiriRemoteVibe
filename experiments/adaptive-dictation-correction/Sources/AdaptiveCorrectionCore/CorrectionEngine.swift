import Foundation

public protocol CorrectionCandidateRanking {
    func rank(_ candidates: [CorrectionCandidate], in text: String) -> [CorrectionCandidate]
}

public struct DeterministicCandidateRanker: CorrectionCandidateRanking {
    public init() {}

    public func rank(_ candidates: [CorrectionCandidate], in text: String) -> [CorrectionCandidate] {
        candidates.sorted {
            if $0.hasFullContextMatch != $1.hasFullContextMatch {
                return $0.hasFullContextMatch
            }
            let leftRatio = $0.requiredContextSides == 0
                ? 0
                : $0.matchedContextSides * $1.requiredContextSides
            let rightRatio = $1.requiredContextSides == 0
                ? 0
                : $1.matchedContextSides * $0.requiredContextSides
            if leftRatio != rightRatio {
                return leftRatio > rightRatio
            }
            if $0.matchedContextSides != $1.matchedContextSides {
                return $0.matchedContextSides > $1.matchedContextSides
            }
            if $0.confidence != $1.confidence {
                return $0.confidence > $1.confidence
            }
            if $0.confirmationCount != $1.confirmationCount {
                return $0.confirmationCount > $1.confirmationCount
            }
            if $0.corrected != $1.corrected {
                return $0.corrected < $1.corrected
            }
            return $0.ruleID < $1.ruleID
        }
    }
}

public final class CorrectionEngine {
    public private(set) var memory: CorrectionMemory
    public let automaticConfirmationThreshold: Int
    public let automaticConfidenceThreshold: Double

    private let spanExtractor: SpanExtractor
    private let ranker: CorrectionCandidateRanking
    private let now: () -> Date

    public init(
        memory: CorrectionMemory = CorrectionMemory(),
        spanExtractor: SpanExtractor = SpanExtractor(),
        ranker: CorrectionCandidateRanking = DeterministicCandidateRanker(),
        automaticConfirmationThreshold: Int = 2,
        automaticConfidenceThreshold: Double = 0.75,
        now: @escaping () -> Date = Date.init
    ) {
        self.memory = memory
        self.spanExtractor = spanExtractor
        self.ranker = ranker
        self.automaticConfirmationThreshold = automaticConfirmationThreshold
        self.automaticConfidenceThreshold = automaticConfidenceThreshold
        self.now = now
    }

    @discardableResult
    public func learn(original: String, edited: String) -> LearningResult {
        let spans = spanExtractor.extract(original: original, edited: edited)
        var learned: [CorrectionRule] = []
        var ignored: [CorrectionSpan] = []

        for span in spans {
            guard !span.wrong.isEmpty else {
                ignored.append(span)
                continue
            }

            if let index = memory.rules.firstIndex(where: {
                $0.wrong == span.wrong && $0.corrected == span.corrected
            }) {
                var rule = memory.rules[index]
                rule.confirmationCount += 1
                if !rule.contexts.contains(span.context) {
                    rule.contexts.append(span.context)
                }
                rule.confidence = CorrectionRule.calculateConfidence(
                    confirmations: rule.confirmationCount,
                    rejections: rule.rejectionCount
                )
                if rule.confirmationCount >= rule.rejectionCount + automaticConfirmationThreshold {
                    rule.isEnabled = true
                }
                rule.updatedAt = now()
                memory.rules[index] = rule
                learned.append(rule)
            } else {
                let timestamp = now()
                let rule = CorrectionRule(
                    wrong: span.wrong,
                    corrected: span.corrected,
                    contexts: [span.context],
                    createdAt: timestamp,
                    updatedAt: timestamp
                )
                memory.rules.append(rule)
                learned.append(rule)
            }
        }

        return LearningResult(learnedRules: learned, ignoredInsertionSpans: ignored)
    }

    @discardableResult
    public func reject(ruleID: String) -> CorrectionRule? {
        guard let index = memory.rules.firstIndex(where: { $0.id == ruleID }) else {
            return nil
        }

        var rule = memory.rules[index]
        rule.rejectionCount += 1
        rule.confidence = CorrectionRule.calculateConfidence(
            confirmations: rule.confirmationCount,
            rejections: rule.rejectionCount
        )
        rule.isEnabled = false
        rule.updatedAt = now()
        memory.rules[index] = rule
        return rule
    }

    public func apply(to text: String) -> ApplicationResult {
        let characters = Array(text)
        let groupedCandidates = candidates(in: characters, text: text)
        var proposed: [CorrectionCandidate] = []
        var suggestions: [CorrectionCandidate] = []

        for group in groupedCandidates {
            let ranked = ranker.rank(group, in: text)
            let fullContextMatches = ranked.filter(\.hasFullContextMatch)
            if fullContextMatches.count == 1,
               fullContextMatches[0].confirmationCount >= automaticConfirmationThreshold,
               fullContextMatches[0].confidence >= automaticConfidenceThreshold {
                proposed.append(fullContextMatches[0])
            } else {
                suggestions.append(contentsOf: ranked)
            }
        }

        var overlappingCandidates = Set<CandidateKey>()
        for leftIndex in proposed.indices {
            for rightIndex in proposed.indices where rightIndex > leftIndex {
                if proposed[leftIndex].range.overlaps(proposed[rightIndex].range) {
                    overlappingCandidates.insert(CandidateKey(proposed[leftIndex]))
                    overlappingCandidates.insert(CandidateKey(proposed[rightIndex]))
                }
            }
        }

        let applied = proposed.filter { !overlappingCandidates.contains(CandidateKey($0)) }
        suggestions.append(contentsOf: proposed.filter { overlappingCandidates.contains(CandidateKey($0)) })

        var correctedCharacters = characters
        for candidate in applied.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            correctedCharacters.replaceSubrange(candidate.range, with: Array(candidate.corrected))
            if let index = memory.rules.firstIndex(where: { $0.id == candidate.ruleID }) {
                memory.rules[index].lastAppliedAt = now()
                memory.rules[index].updatedAt = now()
            }
        }

        return ApplicationResult(
            originalText: text,
            correctedText: String(correctedCharacters),
            applied: applied.sorted { $0.range.lowerBound < $1.range.lowerBound },
            suggestions: ranker.rank(suggestions, in: text)
        )
    }

    private func candidates(in text: [Character], text originalText: String) -> [[CorrectionCandidate]] {
        var byRange: [RangeKey: [CorrectionCandidate]] = [:]

        for rule in memory.rules where rule.isEnabled && !rule.wrong.isEmpty {
            let wrong = Array(rule.wrong)
            guard wrong.count <= text.count else {
                continue
            }

            for start in 0...(text.count - wrong.count) {
                let end = start + wrong.count
                guard Array(text[start..<end]) == wrong else {
                    continue
                }

                let contextMatch = bestContextMatch(
                    contexts: rule.contexts,
                    text: text,
                    range: start..<end
                )
                guard contextMatch.matched > 0 || contextMatch.required == 0 else {
                    continue
                }

                let candidate = CorrectionCandidate(
                    ruleID: rule.id,
                    wrong: rule.wrong,
                    corrected: rule.corrected,
                    range: start..<end,
                    confidence: rule.confidence,
                    confirmationCount: rule.confirmationCount,
                    matchedContextSides: contextMatch.matched,
                    requiredContextSides: contextMatch.required
                )
                byRange[RangeKey(start: start, end: end), default: []].append(candidate)
            }
        }

        return byRange
            .sorted {
                if $0.key.start != $1.key.start {
                    return $0.key.start < $1.key.start
                }
                return $0.key.end < $1.key.end
            }
            .map(\.value)
    }

    private func bestContextMatch(
        contexts: [CorrectionContext],
        text: [Character],
        range: Range<Int>
    ) -> (matched: Int, required: Int) {
        var best: (matched: Int, required: Int)?

        for context in contexts {
            let left = Array(context.left)
            let right = Array(context.right)
            let required = (left.isEmpty ? 0 : 1) + (right.isEmpty ? 0 : 1)
            var matched = 0

            if !left.isEmpty,
               range.lowerBound >= left.count,
               Array(text[(range.lowerBound - left.count)..<range.lowerBound]) == left {
                matched += 1
            }
            if !right.isEmpty,
               range.upperBound + right.count <= text.count,
               Array(text[range.upperBound..<(range.upperBound + right.count)]) == right {
                matched += 1
            }

            let isFull = required > 0 && matched == required
            let bestIsFull = best.map { $0.required > 0 && $0.matched == $0.required } ?? false
            if best == nil
                || (isFull && !bestIsFull)
                || (isFull == bestIsFull && matched > best!.matched)
                || (isFull == bestIsFull && matched == best!.matched && required < best!.required) {
                best = (matched, required)
            }
        }

        return best ?? (0, 0)
    }
}

private struct RangeKey: Hashable {
    var start: Int
    var end: Int
}

private struct CandidateKey: Hashable {
    var ruleID: String
    var start: Int
    var end: Int

    init(_ candidate: CorrectionCandidate) {
        ruleID = candidate.ruleID
        start = candidate.range.lowerBound
        end = candidate.range.upperBound
    }
}
