import AdaptiveCorrectionCore
import Foundation

enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    case missingOption(String)
    case unknownRule(String)

    var description: String {
        switch self {
        case .usage(let message), .missingOption(let message), .unknownRule(let message):
            return message
        }
    }
}

struct Arguments {
    let command: String
    let options: [String: String]

    init(_ values: [String]) throws {
        guard let command = values.first else {
            throw CLIError.usage(Self.help)
        }
        self.command = command

        var parsed: [String: String] = [:]
        var index = 1
        while index < values.count {
            let key = values[index]
            guard key.hasPrefix("--"), index + 1 < values.count else {
                throw CLIError.usage("Invalid option: \(key)\n\n\(Self.help)")
            }
            parsed[String(key.dropFirst(2))] = values[index + 1]
            index += 2
        }
        options = parsed
    }

    func required(_ name: String) throws -> String {
        guard let value = options[name] else {
            throw CLIError.missingOption("Missing --\(name)\n\n\(Self.help)")
        }
        return value
    }

    static let help = """
    Adaptive dictation correction POC

      adaptive-correction learn --original TEXT --edited TEXT [--store PATH]
      adaptive-correction apply --text TEXT [--store PATH]
      adaptive-correction inspect [--store PATH]
      adaptive-correction reject --id RULE_ID [--store PATH]

    Default store: ~/.siri-remote-forge/adaptive-corrections.json
    """
}

func defaultStoreURL() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".siri-remote-forge", isDirectory: true)
        .appendingPathComponent("adaptive-corrections.json")
}

func printCandidate(_ candidate: CorrectionCandidate) {
    print(
        "  [\(candidate.ruleID)] \"\(candidate.wrong)\" -> \"\(candidate.corrected)\""
            + " at \(candidate.range.lowerBound)..<\(candidate.range.upperBound)"
            + " confidence=\(String(format: "%.2f", candidate.confidence))"
            + " context=\(candidate.matchedContextSides)/\(candidate.requiredContextSides)"
    )
}

do {
    let arguments = try Arguments(Array(CommandLine.arguments.dropFirst()))
    let storeURL = arguments.options["store"].map {
        URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath)
    } ?? defaultStoreURL()
    let store = CorrectionStore(fileURL: storeURL)
    let engine = CorrectionEngine(memory: try store.load())

    switch arguments.command {
    case "learn":
        let result = engine.learn(
            original: try arguments.required("original"),
            edited: try arguments.required("edited")
        )
        try store.save(engine.memory)
        for rule in result.learnedRules {
            print(
                "Learned [\(rule.id)] \"\(rule.wrong)\" -> \"\(rule.corrected)\""
                    + " confirmations=\(rule.confirmationCount)"
                    + " confidence=\(String(format: "%.2f", rule.confidence))"
            )
        }
        if !result.ignoredInsertionSpans.isEmpty {
            print("Ignored \(result.ignoredInsertionSpans.count) pure insertion span(s); the POC requires a wrong-text anchor.")
        }
        if result.learnedRules.isEmpty && result.ignoredInsertionSpans.isEmpty {
            print("No differences found.")
        }

    case "apply":
        let result = engine.apply(to: try arguments.required("text"))
        if result.applied.isEmpty {
            print("Applied: none")
        } else {
            print("Applied:")
            result.applied.forEach(printCandidate)
        }
        if !result.suggestions.isEmpty {
            print("Suggestions:")
            result.suggestions.forEach(printCandidate)
        }
        print("Result: \(result.correctedText)")
        try store.save(engine.memory)

    case "inspect":
        if FileManager.default.fileExists(atPath: storeURL.path) {
            print(try String(contentsOf: storeURL, encoding: .utf8))
        } else {
            print("{\n  \"rules\" : [],\n  \"schemaVersion\" : 1\n}")
        }

    case "reject":
        let ruleID = try arguments.required("id")
        guard let rule = engine.reject(ruleID: ruleID) else {
            throw CLIError.unknownRule("Unknown rule ID: \(ruleID)")
        }
        try store.save(engine.memory)
        print(
            "Disabled [\(rule.id)] rejections=\(rule.rejectionCount)"
                + " confidence=\(String(format: "%.2f", rule.confidence))"
        )

    default:
        throw CLIError.usage("Unknown command: \(arguments.command)\n\n\(Arguments.help)")
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(2)
}
