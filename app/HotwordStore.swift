import Foundation
import Combine

struct HotwordMapping: Codable, Equatable, Identifiable {
    var id: UUID
    var recognized: String
    var replacement: String
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        recognized: String = "",
        replacement: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.recognized = recognized
        self.replacement = replacement
        self.isEnabled = isEnabled
    }
}

final class HotwordStore: ObservableObject {
    static let shared = HotwordStore()

    @Published var mappings: [HotwordMapping] {
        didSet { save() }
    }

    private let fileURL: URL

    private init(fileManager: FileManager = .default) {
        fileURL = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".siri-remote-forge/hotwords.json")
        do {
            let data = try Data(contentsOf: fileURL)
            mappings = try JSONDecoder().decode([HotwordMapping].self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            mappings = []
        } catch {
            mappings = []
            NSLog("[siriRemote] failed to load hotwords: \(error)")
        }
    }

    func add() {
        mappings.append(HotwordMapping())
    }

    func remove(id: UUID) {
        mappings.removeAll { $0.id == id }
    }

    func learnVariants(original: String, edited: String) {
        let canonicalHotwords = Set(
            mappings.map(\.replacement).filter { !$0.isEmpty }
        )
        guard !canonicalHotwords.isEmpty else { return }

        let spans = SpanExtractor().extract(original: original, edited: edited)
        for span in spans
        where !span.wrong.isEmpty && canonicalHotwords.contains(span.corrected) {
            guard !mappings.contains(where: {
                $0.recognized == span.wrong && $0.replacement == span.corrected
            }) else { continue }

            if let blankIndex = mappings.firstIndex(where: {
                $0.recognized.isEmpty && $0.replacement == span.corrected
            }) {
                mappings[blankIndex].recognized = span.wrong
            } else {
                mappings.append(
                    HotwordMapping(recognized: span.wrong, replacement: span.corrected)
                )
            }
        }
    }

    func apply(to text: String) -> String {
        let active = mappings
            .filter {
                $0.isEnabled
                    && !$0.recognized.isEmpty
                    && $0.recognized != $0.replacement
            }
            .map { (source: Array($0.recognized), replacement: $0.replacement) }
            .sorted { $0.source.count > $1.source.count }
        guard !active.isEmpty else { return text }

        let input = Array(text)
        var output = ""
        var index = 0
        while index < input.count {
            if let match = active.first(where: { mapping in
                let end = index + mapping.source.count
                return end <= input.count && Array(input[index..<end]) == mapping.source
            }) {
                output += match.replacement
                index += match.source.count
            } else {
                output.append(input[index])
                index += 1
            }
        }
        return output
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(mappings).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("[siriRemote] failed to save hotwords: \(error)")
        }
    }
}
