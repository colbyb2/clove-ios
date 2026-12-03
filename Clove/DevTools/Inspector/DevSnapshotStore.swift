#if DEBUG
import Foundation

struct DevSnapshot: Identifiable, Equatable {
    let url: URL
    let name: String
    let createdAt: Date
    let byteCount: Int64

    var id: URL { url }
}

enum DevSnapshotError: LocalizedError {
    case nameTaken(String)

    var errorDescription: String? {
        switch self {
        case .nameTaken(let name): "A snapshot named “\(name)” already exists"
        }
    }
}

/// Developer snapshots: production Clove archives saved under Application Support, so they
/// can be restored later with the same code path as a real backup.
enum DevSnapshotStore {
    static let fileExtension = "json"

    /// `Application Support/DevSnapshots`, created on first use.
    static func directory() throws -> URL {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("DevSnapshots", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Snapshots in `directory`, newest first.
    static func list(in directory: URL) throws -> [DevSnapshot] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        return files
            .filter { $0.pathExtension == fileExtension }
            .map { url -> DevSnapshot in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return DevSnapshot(
                    url: url,
                    name: url.deletingPathExtension().lastPathComponent,
                    createdAt: values?.contentModificationDate ?? .distantPast,
                    byteCount: Int64(values?.fileSize ?? 0)
                )
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Writes a production archive as `<sanitized name>.json` in `directory`.
    ///
    /// `createArchiveFile` also stamps the "last backup" date that suppresses the backup tip.
    /// A developer snapshot is not a user backup, so that stamp is put back afterwards.
    @discardableResult
    static func save(named name: String, in directory: URL) throws -> DevSnapshot {
        let destination = directory.appendingPathComponent(sanitizedFileName(for: name))
            .appendingPathExtension(fileExtension)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw DevSnapshotError.nameTaken(name)
        }

        let defaults = UserDefaults.standard
        let previousBackupDate = defaults.object(forKey: TipStore.backupKey)
        let archive = try CloveArchiveManager.shared.createArchiveFile()
        if let previousBackupDate {
            defaults.set(previousBackupDate, forKey: TipStore.backupKey)
        } else {
            defaults.removeObject(forKey: TipStore.backupKey)
        }

        try FileManager.default.moveItem(at: archive, to: destination)
        let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return DevSnapshot(url: destination, name: name, createdAt: Date(), byteCount: Int64(size))
    }

    static func delete(_ snapshot: DevSnapshot) throws {
        try FileManager.default.removeItem(at: snapshot.url)
    }

    /// Letters, digits, spaces, dashes, underscores and dots. Anything else becomes a dash.
    static func sanitizedFileName(for name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_."))
        let characters = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let trimmed = String(characters)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".-")))
        return trimmed.isEmpty ? "snapshot" : trimmed
    }

    /// A starting name for the save prompt, e.g. "Snapshot 2026-12-03 14:05".
    static func defaultName(at date: Date = Date()) -> String {
        "Snapshot " + date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
    }
}
#endif
