import Foundation

/// Запись журнала доказательств. Пишется одновременно в память (для UI)
/// и в персистентный JSON Lines файл (Event Ledger).
struct EvidenceEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let kind: String
    let detail: String
    var task: String?

    init(kind: String, detail: String, task: String? = nil) {
        self.id = UUID()
        self.timestamp = Date()
        self.kind = kind
        self.detail = detail
        self.task = task
    }
}

/// Персистентный журнал доказательств: append-only JSON Lines в Documents.
///
/// Каждая строка файла — самодостаточный JSON-объект события. Это первая
/// реализация Event Ledger контура Oracle: события переживают перезапуск
/// приложения, а после холодного старта колбэк не становится событием-сиротой.
final class EventLedger {
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileName: String = "evidence-ledger.jsonl") {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = docs.appendingPathComponent(fileName)
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    func append(_ event: EvidenceEvent) {
        guard let line = try? encoder.encode(event),
              let json = String(data: line, encoding: .utf8), !json.isEmpty else { return }
        guard let payload = (json + "\n").data(using: .utf8) else { return }

        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        _ = try? handle.write(contentsOf: payload)
    }

    func readLast(_ maxEvents: Int = 300) -> [EvidenceEvent] {
        guard let data = FileManager.default.contents(atPath: fileURL.path),
              let text = String(data: data, encoding: .utf8) else { return [] }
        let events = text
            .split(separator: "\n")
            .compactMap { line in try? decoder.decode(EvidenceEvent.self, from: Data(line.utf8)) }
        return Array(events.suffix(maxEvents))
    }

    func clear() {
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
    }
}
