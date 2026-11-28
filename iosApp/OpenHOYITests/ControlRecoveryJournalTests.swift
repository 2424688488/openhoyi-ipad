import XCTest
@testable import OpenHOYI

final class ControlRecoveryJournalTests: XCTestCase {
    private let device = "12345678-90ab-cdef-1234-567890abcdef"
    private let intentID = "abcdefab-1234-5678-90ab-cdef12345678"
    private enum Failure: Error { case diskFull, inaccessible }

    private func withFile(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try body(directory.appendingPathComponent("control-recovery.json"))
    }

    private func snapshot(slot: Int? = 7) -> ControlRecoverySnapshot {
        let shot = RecoveredShotIntent(id: intentID, deviceId: device, slot: slot,
                                      createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        return ControlRecoverySnapshot(shot: shot)
    }

    func testAbsentFileIsEmptyWithoutCreatingAFile() throws {
        try withFile { url in
            XCTAssertEqual(try ControlRecoveryJournal(url: url).load(), ControlRecoverySnapshot())
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testValidSnapshotRoundTripsAndCanonicalizesDeviceIdentity() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            var record = snapshot()
            record.writes = [PendingMachineWrite(id: intentID, kind: "brewTemp", summary: "Temperature",
                deviceId: device, createdAt: Date(timeIntervalSince1970: 1_700_000_000), state: .writing)]
            try journal.save(record)
            let restored = try journal.load()
            XCTAssertEqual(restored.shot?.deviceId, device.uppercased())
            XCTAssertEqual(restored.shot?.id, intentID.uppercased())
            XCTAssertEqual(restored.writes.first?.deviceId, device.uppercased())
            XCTAssertEqual(restored.writes.first?.id, intentID.uppercased())
            XCTAssertEqual(restored.writes.first?.state, .writing)
            XCTAssertEqual(restored.shot, record.shot)
        }
    }

    func testCorruptExistingFileThrowsAndPreservesItsBytes() throws {
        try withFile { url in
            let bytes = Data("{not json".utf8)
            try bytes.write(to: url)
            XCTAssertThrowsError(try ControlRecoveryJournal(url: url).load())
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testExistingUnreadableFileIsNotTreatedAsEmpty() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            try journal.save(snapshot())
            let before = try Data(contentsOf: url)
            let inaccessible = ControlRecoveryJournal(url: url, readData: { _ in throw Failure.inaccessible })
            XCTAssertThrowsError(try inaccessible.load())
            XCTAssertEqual(try Data(contentsOf: url), before)
        }
    }

    func testInvalidUUIDsAreRejectedOnSaveAndLoad() throws {
        try withFile { url in
            for invalid in ["coffee", "AA:BB:CC:DD:EE:FF", " \(device)", "{\(device)}"] {
                var record = snapshot()
                record.shot?.deviceId = invalid
                var writerWasCalled = false
                let journal = ControlRecoveryJournal(url: url, writeData: { _, _ in writerWasCalled = true })
                XCTAssertThrowsError(try journal.save(record))
                XCTAssertFalse(writerWasCalled)
                try JSONEncoder().encode(record).write(to: url)
                XCTAssertThrowsError(try ControlRecoveryJournal(url: url).load())
            }
            var invalidIntent = snapshot()
            invalidIntent.shot?.id = "not-an-intent-uuid"
            XCTAssertThrowsError(try ControlRecoveryJournal(url: url).save(invalidIntent))
        }
    }

    func testOnlySupportedSlotsOrPassiveNilAreAccepted() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            for slot in [1, 2, 3, 4, 5, 7] {
                try journal.save(snapshot(slot: slot))
                XCTAssertEqual(try journal.load().shot?.slot, slot)
            }
            try journal.save(snapshot(slot: nil))
            XCTAssertNil(try journal.load().shot?.slot)
            for invalid in [-1, 0, 6, 8] {
                let record = snapshot(slot: invalid)
                XCTAssertThrowsError(try journal.save(record))
                try JSONEncoder().encode(record).write(to: url)
                XCTAssertThrowsError(try journal.load())
            }
        }
    }

    func testFailedWriteLeavesPreviousDurableSnapshotIntact() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            let original = snapshot(slot: 2)
            try journal.save(original)
            let before = try Data(contentsOf: url)
            let failing = ControlRecoveryJournal(url: url, writeData: { _, _ in throw Failure.diskFull })
            XCTAssertThrowsError(try failing.save(snapshot(slot: 3)))
            XCTAssertThrowsError(try failing.save(ControlRecoverySnapshot()))
            XCTAssertEqual(try Data(contentsOf: url), before)
            XCTAssertEqual(try journal.load(), original)
        }
    }

    func testUnsupportedSchemaAndInvalidWriteRecordsAreRejected() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            var record = snapshot()
            record.schemaVersion = 2
            try JSONEncoder().encode(record).write(to: url)
            XCTAssertThrowsError(try journal.load())
            record.schemaVersion = 1
            let write = PendingMachineWrite(id: intentID, kind: "brewTemp", summary: "Temperature", deviceId: device)
            record.writes = [write, write]
            XCTAssertThrowsError(try journal.save(record))
            record.writes = [write]
            record.writes[0].deviceId = "coffee"
            XCTAssertThrowsError(try journal.save(record))
        }
    }

    @MainActor
    func testStoreRestoresPendingShotAndBlocksANewStart() throws {
        try withFile { url in
            let journal = ControlRecoveryJournal(url: url)
            let original = snapshot(slot: 2)
            try journal.save(original)
            let store = OpenHoyiStore(controlRecoveryJournal: journal)
            XCTAssertEqual(store.pendingShotIntent, original.shot)
            // Isolate the recovery gate from connection, telemetry and bean-dose gates.
            store.demoModeEnabled = true
            store.pendingBeanDose = nil
            store.extractionState = "IDLE"
            let curve = HoyiCurve(id: "recovery-test", isFactory: false, category: .medium,
                name: "Test", tips: "", flowMl: 60, weightTenthsGram: 360,
                weightCompensationTenthsGram: 0, preinfusionSeconds: 3, temperatureC: 92,
                pressureLogic: false, variableFlowLogic: false, firstSegmentFlowMode: false,
                segmentCount: 2, targets: [90, 60, 0, 0], segmentFlowMl: [20, 40, 0, 0],
                firstDurationSeconds: 5)
            XCTAssertNotNil(store.startBlockReason(curve: curve, useWeightMode: false))
            store.pendingShotIntent = nil
            store.pendingMachineWrites = []
            store.controlRecoveryReadFailed = false
            XCTAssertNil(store.startBlockReason(curve: curve, useWeightMode: false))
        }
    }

    @MainActor
    func testStoreFailedCommitRetainsPendingShotAndBlocksControl() throws {
        try withFile { url in
            let original = snapshot(slot: 2)
            let durable = ControlRecoveryJournal(url: url)
            try durable.save(original)
            let before = try Data(contentsOf: url)
            let failing = ControlRecoveryJournal(url: url, writeData: { _, _ in throw Failure.diskFull })
            let store = OpenHoyiStore(controlRecoveryJournal: failing)
            XCTAssertEqual(store.pendingShotIntent, original.shot)
            let previousWrites = store.pendingMachineWrites
            XCTAssertFalse(store.commitControlRecovery(shot: nil, writes: []))
            XCTAssertEqual(store.pendingShotIntent, original.shot)
            XCTAssertEqual(store.pendingMachineWrites, previousWrites)
            XCTAssertTrue(store.controlRecoveryReadFailed)
            XCTAssertTrue(store.hasUnresolvedMachineWrite)
            XCTAssertEqual(try Data(contentsOf: url), before)
            XCTAssertEqual(try durable.load(), original)
        }
    }
}
