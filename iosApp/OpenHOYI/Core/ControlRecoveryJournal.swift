import Foundation

private func canonicalRecoveryUUID(_ value: String) -> String? {
    guard let uuid = UUID(uuidString: value),
          uuid.uuidString.caseInsensitiveCompare(value) == .orderedSame else { return nil }
    return uuid.uuidString
}

struct RecoveredShotIntent: Codable, Equatable {
    var id: String
    var deviceId: String
    var slot: Int?
    var createdAt: Date

    init(id: String = UUID().uuidString, deviceId: String, slot: Int?, createdAt: Date = Date()) {
        self.id = canonicalRecoveryUUID(id) ?? id
        self.deviceId = canonicalRecoveryUUID(deviceId) ?? deviceId
        self.slot = slot
        self.createdAt = createdAt
    }
}

struct ControlRecoverySnapshot: Codable, Equatable {
    var schemaVersion: Int = 1
    var shot: RecoveredShotIntent?
    var writes: [PendingMachineWrite]

    init(shot: RecoveredShotIntent? = nil, writes: [PendingMachineWrite] = []) {
        self.shot = shot
        self.writes = writes
    }
}

enum ControlRecoveryJournalError: Error, Equatable {
    case unsupportedSchema
    case invalidUUID
    case invalidSlot
    case invalidDate
    case duplicateWriteID
    case invalidWriteKind
}

/// Device safety state is separate from preferences and backups. A failed read is not an empty log.
/// Callers must retain their previous in-memory barrier unless save returns successfully.
final class ControlRecoveryJournal {
    typealias ReadData = (URL) throws -> Data?
    /// Injected writers have the same atomic-or-unchanged contract as the default Data writer.
    typealias WriteData = (Data, URL) throws -> Void

    let url: URL
    private let readData: ReadData
    private let writeData: WriteData

    init(url: URL, readData: ReadData? = nil, writeData: WriteData? = nil) {
        self.url = url
        self.readData = readData ?? Self.readFile
        self.writeData = writeData ?? Self.writeFile
    }

    func load() throws -> ControlRecoverySnapshot {
        try loadIfPresent() ?? ControlRecoverySnapshot()
    }

    func loadIfPresent() throws -> ControlRecoverySnapshot? {
        guard let bytes = try readData(url) else { return nil }
        let decoded = try JSONDecoder().decode(ControlRecoverySnapshot.self, from: bytes)
        return try validated(decoded)
    }

    func save(_ snapshot: ControlRecoverySnapshot) throws {
        let checked = try validated(snapshot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(checked)
        try writeData(bytes, url)
    }

    private func validated(_ snapshot: ControlRecoverySnapshot) throws -> ControlRecoverySnapshot {
        guard snapshot.schemaVersion == 1 else { throw ControlRecoveryJournalError.unsupportedSchema }
        var checked = snapshot
        if var shot = checked.shot {
            guard let id = canonicalRecoveryUUID(shot.id),
                  let device = canonicalRecoveryUUID(shot.deviceId) else {
                throw ControlRecoveryJournalError.invalidUUID
            }
            if let slot = shot.slot, !(1...5).contains(slot) && slot != 7 {
                throw ControlRecoveryJournalError.invalidSlot
            }
            guard shot.createdAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ControlRecoveryJournalError.invalidDate
            }
            shot.id = id
            shot.deviceId = device
            checked.shot = shot
        }
        var writeIDs = Set<String>()
        checked.writes = try snapshot.writes.map { original in
            var write = original
            guard let id = canonicalRecoveryUUID(write.id),
                  let device = canonicalRecoveryUUID(write.deviceId) else {
                throw ControlRecoveryJournalError.invalidUUID
            }
            guard writeIDs.insert(id).inserted else { throw ControlRecoveryJournalError.duplicateWriteID }
            guard !write.kind.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ControlRecoveryJournalError.invalidWriteKind
            }
            guard write.createdAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ControlRecoveryJournalError.invalidDate
            }
            write.id = id
            write.deviceId = device
            return write
        }
        return checked
    }

    private static func readFile(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch {
            let failure = error as NSError
            if failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError {
                return nil
            }
            throw error
        }
    }

    private static func writeFile(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
