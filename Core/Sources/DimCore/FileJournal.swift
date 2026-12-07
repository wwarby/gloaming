import Foundation

/// Journal stored as a small JSON file, written atomically. Shared by the
/// app and the watchdog, so it must stay a plain file (not UserDefaults,
/// which caches per process).
public final class FileJournal: RestoreJournal {
    public let url: URL
    private let log: EventLog

    public init(url: URL, log: EventLog = NullLog()) {
        self.url = url
        self.log = log
    }

    /// ~/Library/Application Support/<bundleID>/dim-journal.json
    public static func defaultURL(bundleID: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(bundleID, isDirectory: true).appendingPathComponent("dim-journal.json")
    }

    public func save(_ record: DimRecord) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(record).write(to: url, options: .atomic)
        } catch {
            log.log("journal save failed: \(error)")
        }
    }

    public func load() -> DimRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(DimRecord.self, from: data)
        } catch {
            log.log("journal unreadable, ignoring: \(error)")
            return nil
        }
    }

    public func clear() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            // If removal is refused, an empty file still reads as "no record".
            try? Data().write(to: url, options: .atomic)
            log.log("journal remove failed: \(error)")
        }
    }
}
