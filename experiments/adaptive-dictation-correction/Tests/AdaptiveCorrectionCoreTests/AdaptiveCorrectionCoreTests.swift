import Foundation
import XCTest
@testable import AdaptiveCorrectionCore

final class AdaptiveCorrectionCoreTests: XCTestCase {
    func testExtractsMinimalMixedLanguageSpanAndContext() {
        let spans = SpanExtractor().extract(
            original: "部署到妹儿分支",
            edited: "部署到 main 分支"
        )

        XCTAssertEqual(spans.count, 1)
        XCTAssertEqual(spans[0].wrong, "妹儿")
        XCTAssertEqual(spans[0].corrected, " main ")
        XCTAssertEqual(spans[0].context, CorrectionContext(left: "部署到", right: "分支"))
        XCTAssertEqual(spans[0].originalRange, 3..<5)
    }

    func testExtractsSeparateCorrectionSpans() {
        let spans = SpanExtractor(contextLength: 3).extract(
            original: "打开旧版然后关闭测试",
            edited: "打开新版然后关闭演示"
        )

        XCTAssertEqual(spans.map(\.wrong), ["旧", "测试"])
        XCTAssertEqual(spans.map(\.corrected), ["新", "演示"])
    }

    func testRequiresRepeatedConfirmationBeforeContextualAutomaticCorrection() {
        let engine = CorrectionEngine()
        let first = engine.learn(
            original: "部署到妹儿分支",
            edited: "部署到 main 分支"
        )

        let initial = engine.apply(to: "请部署到妹儿分支")
        XCTAssertEqual(initial.correctedText, "请部署到妹儿分支")
        XCTAssertEqual(initial.applied.count, 0)
        XCTAssertEqual(initial.suggestions.map(\.ruleID), first.learnedRules.map(\.id))

        engine.learn(original: "部署到妹儿分支", edited: "部署到 main 分支")
        let confirmed = engine.apply(to: "请部署到妹儿分支")
        XCTAssertEqual(confirmed.correctedText, "请部署到 main 分支")
        XCTAssertEqual(confirmed.applied.count, 1)
        XCTAssertTrue(confirmed.suggestions.isEmpty)
    }

    func testContextMismatchPreventsFalsePositive() {
        let engine = CorrectionEngine()
        engine.learn(original: "部署到妹妹分支", edited: "部署到 main 分支")
        engine.learn(original: "部署到妹妹分支", edited: "部署到 main 分支")

        let result = engine.apply(to: "这是我妹妹，她喜欢写代码")

        XCTAssertEqual(result.correctedText, "这是我妹妹，她喜欢写代码")
        XCTAssertTrue(result.applied.isEmpty)
        XCTAssertTrue(result.suggestions.isEmpty)
    }

    func testAmbiguousConfirmedCandidatesAreSuggestionsNotForced() {
        let engine = CorrectionEngine()
        for _ in 0..<2 {
            engine.learn(original: "部署到妹儿分支", edited: "部署到 main 分支")
            engine.learn(original: "部署到妹儿分支", edited: "部署到 mail 分支")
        }

        let result = engine.apply(to: "部署到妹儿分支")

        XCTAssertEqual(result.correctedText, "部署到妹儿分支")
        XCTAssertTrue(result.applied.isEmpty)
        XCTAssertEqual(Set(result.suggestions.map(\.corrected)), Set([" main ", " mail "]))
    }

    func testPersistenceRoundTripIsHumanReadableJSON() throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".test-artifacts", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("memory.json")
        let store = CorrectionStore(fileURL: fileURL)
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = CorrectionEngine(now: { timestamp })
        engine.learn(original: "部署到妹儿分支", edited: "部署到 main 分支")

        try store.save(engine.memory)
        let loaded = try store.load()
        let raw = try String(contentsOf: fileURL, encoding: .utf8)

        XCTAssertEqual(loaded, engine.memory)
        XCTAssertTrue(raw.contains("\"wrong\" : \"妹儿\""))
        XCTAssertTrue(raw.contains("\"contexts\""))
    }

    func testNegativeFeedbackDisablesAutomaticCorrectionAndLowersConfidence() {
        let engine = CorrectionEngine()
        engine.learn(original: "部署到妹儿分支", edited: "部署到 main 分支")
        let learned = engine.learn(original: "部署到妹儿分支", edited: "部署到 main 分支")
        let before = learned.learnedRules[0]
        XCTAssertEqual(engine.apply(to: "部署到妹儿分支").correctedText, "部署到 main 分支")

        let rejected = engine.reject(ruleID: before.id)
        let after = engine.apply(to: "部署到妹儿分支")

        XCTAssertNotNil(rejected)
        XCTAssertLessThan(rejected!.confidence, before.confidence)
        XCTAssertFalse(rejected!.isEnabled)
        XCTAssertEqual(after.correctedText, "部署到妹儿分支")
        XCTAssertTrue(after.applied.isEmpty)
        XCTAssertTrue(after.suggestions.isEmpty)
    }
}
