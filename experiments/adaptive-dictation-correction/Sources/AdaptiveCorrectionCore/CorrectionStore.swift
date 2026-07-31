import Foundation

public enum CorrectionStoreError: Error {
    case unsupportedSchemaVersion(Int)
}

public final class CorrectionStore {
    public let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    public func load() throws -> CorrectionMemory {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return CorrectionMemory()
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: value) {
                return date
            }
            let basic = ISO8601DateFormatter()
            guard let date = basic.date(from: value) else {
                throw DecodingError.dataCorruptedError(
                    in: try decoder.singleValueContainer(),
                    debugDescription: "Invalid ISO-8601 date: \(value)"
                )
            }
            return date
        }
        let memory = try decoder.decode(CorrectionMemory.self, from: data)
        guard memory.schemaVersion == 1 else {
            throw CorrectionStoreError.unsupportedSchemaVersion(memory.schemaVersion)
        }
        return memory
    }

    public func save(_ memory: CorrectionMemory) throws {
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(memory)
        try data.write(to: fileURL, options: .atomic)
    }
}
