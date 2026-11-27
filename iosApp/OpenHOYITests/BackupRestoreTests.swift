import XCTest
@testable import OpenHOYI

// Backup / restore validation: corrupt or tampered input must be rejected before ANY live state changes.
final class BackupRestoreTests: XCTestCase {
    private let factoryIds: Set<String> = (1...100).map { String(format: "factory-v3-%03d", $0) }.reduce(into: Set<String>()) { $0.insert($1) }

    private func curve(_ id: String = "draft-" + UUID().uuidString.lowercased(), name: String = "Test") -> HoyiCurve {
        HoyiCurve(id: id, isFactory: false, category: .medium, name: name, tips: "", flowMl: 60, weightTenthsGram: 360,
                  weightCompensationTenthsGram: 0, preinfusionSeconds: 3, temperatureC: 92, pressureLogic: false,
                  variableFlowLogic: false, firstSegmentFlowMode: false, segmentCount: 2, targets: [90, 60, 0, 0],
                  segmentFlowMl: [20, 40, 0, 0], firstDurationSeconds: 5)
    }

    private func encode(_ doc: FullAppBackupDocument) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(doc)
    }

    private func signed(_ doc: FullAppBackupDocument) throws -> FullAppBackupDocument {
        var d = doc
        d.sha256 = try BackupRestoreValidator.computeCanonicalSha256(for: doc)
        return d
    }

    private func baseDoc(curves: [HoyiCurve], slots: [String]? = nil, history: [ExtractionRecord] = [], beans: [BeanInventoryEvent]? = nil) -> FullAppBackupDocument {
        FullAppBackupDocument(customCurves: curves,
                              quickSlotIds: slots ?? [curves.first?.id ?? "factory-v3-001", "factory-v3-002", "factory-v3-003", "factory-v3-004", "factory-v3-005"],
                              history: history, beanEvents: beans, appearance: AppAppearanceSettings(), sha256: "")
    }

    private func shot(_ id: String) -> ExtractionRecord {
        ExtractionRecord(id: id, curveId: "factory-v3-001", curveName: "x", durationSec: 25, peakPressureBar: 9, avgTempC: 92,
                         totalWaterMl: 40, finalWeightG: 36, samples: [ExtractionSample(elapsedSec: 1, pressureBar: 3, brewTempC: 92, machineFlowMlS: 2, totalWaterMl: 2, scaleWeightG: 0, scaleFlowGS: 0)])
    }

    private func event(balance: Int64) -> BeanInventoryEvent {
        let batch = CoffeeBeanBatch(id: "batch-a", bean: CoffeeBean(id: "bean-a", name: "Test Bean", roaster: "R"), initialMg: 1000)
        return BeanInventoryEvent(eventId: "e1", batchId: "batch-a", kind: .add, deltaMg: 1000, balanceMg: balance, batchSnapshot: batch)
    }

    func testValidBackupPassesAndRoundTrips() throws {
        let c = curve()
        let data = try encode(try signed(baseDoc(curves: [c], history: [shot("s1")], beans: [event(balance: 1000)])))
        let staged = try BackupRestoreValidator.validateNativeBackup(data: data, factoryCurveIds: factoryIds)
        XCTAssertEqual(staged.customCurves, [c])
        XCTAssertEqual(staged.history.count, 1)
        XCTAssertEqual(staged.replayedBatches?.first?.balanceMg, 1000)
        XCTAssertNotNil(staged.beanEnvelopeData)
    }

    func testTamperedContentIsRejectedByChecksum() throws {
        let c = curve()
        var doc = try signed(baseDoc(curves: [c]))
        doc.customCurves[0].name = "Tampered"
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(doc), factoryCurveIds: factoryIds)) {
            XCTAssertEqual($0 as? BackupValidationError, .checksumMismatch)
        }
    }

    func testMissingChecksumIsRejected() throws {
        let doc = baseDoc(curves: [curve()]) // sha256 == ""
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(doc), factoryCurveIds: factoryIds)) {
            XCTAssertEqual($0 as? BackupValidationError, .checksumMismatch)
        }
    }

    func testWrongFormatAndVersionAreRejected() throws {
        var doc = baseDoc(curves: [curve()])
        doc.format = "SOMETHING_ELSE"
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(doc)), factoryCurveIds: factoryIds))
        var v2 = baseDoc(curves: [curve()])
        v2.version = 2
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(v2)), factoryCurveIds: factoryIds))
    }

    func testInvalidQuickSlotReferenceIsRejected() throws {
        let doc = baseDoc(curves: [curve()], slots: ["missing", "factory-v3-002", "factory-v3-003", "factory-v3-004", "factory-v3-005"])
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(doc)), factoryCurveIds: factoryIds)) {
            XCTAssertEqual($0 as? BackupValidationError, .invalidQuickSlots)
        }
    }

    func testInvalidCurveRangeAndFactoryIdCollisionAreRejected() throws {
        var bad = curve()
        bad.temperatureC = 140
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(baseDoc(curves: [bad]))), factoryCurveIds: factoryIds))
        let collide = curve("factory-v3-001")
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(baseDoc(curves: [collide]))), factoryCurveIds: factoryIds))
    }

    func testDuplicateShotIdsAreRejected() throws {
        let doc = baseDoc(curves: [curve()], history: [shot("dup"), shot("dup")])
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(doc)), factoryCurveIds: factoryIds)) {
            XCTAssertEqual($0 as? BackupValidationError, .invalidShotHistory)
        }
    }

    func testInvalidBeanLedgerIsRejected() throws {
        let doc = baseDoc(curves: [curve()], beans: [event(balance: 999)]) // balance does not match the add event
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: try encode(try signed(doc)), factoryCurveIds: factoryIds)) {
            guard case .invalidBeanLedger = $0 as? BackupValidationError else { return XCTFail("expected invalidBeanLedger") }
        }
    }

    func testOversizedFileIsRejected() {
        let big = Data(count: BackupRestoreValidator.maxBytes + 1)
        XCTAssertThrowsError(try BackupRestoreValidator.validateNativeBackup(data: big, factoryCurveIds: factoryIds)) {
            XCTAssertEqual($0 as? BackupValidationError, .oversizedFile)
        }
    }

    // MARK: HOYI_BACKUP (legacy Codex export) structural validation

    private func legacyJSON(curves: Int, beanName: String = "Bean", historyVersion: Int = 1) -> Data {
        let list: [[String: Any]] = (0..<curves).map { ["name": "C\($0)", "temp": 92, "seg": 3, "flow": 60] }
        let payload: [String: Any] = ["beans": [["id": "b1", "name": beanName, "roaster": "", "variety": "", "grind": "", "extractionTime": "", "notes": ""]],
                                      "curves": ["list": list, "categories": [String: String](), "factoryVersion": 5],
                                      "history": ["version": historyVersion, "items": [Any]()],
                                      "preferences": ["appbg": true, "lang": "en"]]
        let root: [String: Any] = ["format": "HOYI_BACKUP", "version": 1, "createdAt": "2026-01-01T00:00:00.000Z", "payload": payload, "checksum": "00000000"]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    func testLegacyHoyiBackupValidAndInvalid() throws {
        let ok = try BackupRestoreValidator.validateLegacyHoyiBackup(data: legacyJSON(curves: 5))
        XCTAssertEqual(ok.legacyCurves.curves.count, 5)
        XCTAssertEqual(ok.importedBeans.first?.name, "Bean")
        XCTAssertEqual(ok.darkMode, true)
        XCTAssertEqual(ok.language, .en)
        XCTAssertThrowsError(try BackupRestoreValidator.validateLegacyHoyiBackup(data: legacyJSON(curves: 3)))      // fewer than 5 curve slots
        XCTAssertThrowsError(try BackupRestoreValidator.validateLegacyHoyiBackup(data: legacyJSON(curves: 5, beanName: " ")))
        XCTAssertThrowsError(try BackupRestoreValidator.validateLegacyHoyiBackup(data: legacyJSON(curves: 5, historyVersion: 2)))
    }

    // MARK: Store level: a failed import must leave live data and unknown-write records untouched

    @MainActor
    func testFailedImportLeavesExistingDataAndUnknownWritesUntouched() throws {
        let store = OpenHoyiStore()
        let mine = curve(name: "Mine")
        store.customCurves = [mine]
        store.quickSlotIds = [mine.id, "factory-v3-002", "factory-v3-003", "factory-v3-004", "factory-v3-005"]
        store.history = [shot("keep")]
        store.appearance.language = .en
        store.pendingMachineWrites = [PendingMachineWrite(kind: "brewTemp", summary: "unknown", deviceId: "d", state: .unknown)]
        store.pendingMachineWrites = []

        var incoming = try signed(baseDoc(curves: [curve(name: "Incoming")]))
        incoming.customCurves[0].name = "Tampered after signing"
        XCTAssertFalse(store.importLegacyOrBackupData(try encode(incoming)))
        XCTAssertEqual(store.customCurves, [mine])
        XCTAssertEqual(store.history.map(\.id), ["keep"])
        XCTAssertEqual(store.appearance.language, .en)

        var badLedger = try signed(baseDoc(curves: [curve(name: "Incoming")], beans: [event(balance: 5)]))
        badLedger = try signed(badLedger)
        let beforeBatches = store.beanBatches
        XCTAssertFalse(store.importLegacyOrBackupData(try encode(badLedger)))
        XCTAssertEqual(store.customCurves, [mine])
        XCTAssertEqual(store.beanBatches, beforeBatches)

        // An unconfirmed machine write blocks even a perfectly valid restore and stays recorded.
        store.pendingMachineWrites = [PendingMachineWrite(kind: "brewTemp", summary: "unknown", deviceId: "d", state: .unknown)]
        let valid = try encode(try signed(baseDoc(curves: [curve(name: "Valid")])))
        XCTAssertFalse(store.importLegacyOrBackupData(valid))
        XCTAssertEqual(store.customCurves, [mine])
        XCTAssertEqual(store.pendingMachineWrites.count, 1)
        store.pendingMachineWrites = []

        XCTAssertTrue(store.importLegacyOrBackupData(valid))
        XCTAssertEqual(store.customCurves.map(\.name), ["Valid"])
    }
}
