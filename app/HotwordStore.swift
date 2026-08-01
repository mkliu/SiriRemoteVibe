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
    struct Application {
        let text: String
        let replacementRanges: [NSRange]
    }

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
        applyWithRanges(to: text).text
    }

    func applyWithRanges(to text: String) -> Application {
        let active = mappings
            .filter {
                $0.isEnabled
                    && !$0.recognized.isEmpty
                    && $0.recognized != $0.replacement
            }
            .map {
                (
                    source: $0.recognized,
                    characters: Array($0.recognized),
                    replacement: $0.replacement
                )
            }
            .sorted { $0.characters.count > $1.characters.count }
        guard !active.isEmpty else {
            return Application(text: text, replacementRanges: [])
        }

        let input = Array(text)
        var output = ""
        var replacementRanges: [NSRange] = []
        var index = 0
        while index < input.count {
            if let match = active.first(where: { mapping in
                let end = index + mapping.characters.count
                guard end <= input.count else { return false }
                return String(input[index..<end]).compare(
                    mapping.source,
                    options: [.caseInsensitive],
                    locale: Locale(identifier: "en_US_POSIX")
                ) == .orderedSame
            }) {
                let location = output.utf16.count
                output += match.replacement
                replacementRanges.append(
                    NSRange(location: location, length: match.replacement.utf16.count)
                )
                index += match.characters.count
            } else {
                output.append(input[index])
                index += 1
            }
        }
        return Application(text: output, replacementRanges: replacementRanges)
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
