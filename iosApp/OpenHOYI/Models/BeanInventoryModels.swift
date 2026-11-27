import Foundation
import CryptoKit

// MARK: - Bean Inventory (Aligned with upstream :bean-core/Inventory.kt & 08 Bean Spec)

struct CoffeeBean: Codable, Equatable, Hashable {
    var id: String
    var name: String
    var roaster: String = ""
}

struct CoffeeBeanBatch: Identifiable, Codable, Equatable {
    var id: String
    var bean: CoffeeBean
    var initialMg: Int64
    var purchasedOn: Date? = nil
    var roastedOn: Date? = nil
    var openedOn: Date? = nil
    var notes: String = ""
}

enum BeanEventKind: String, Codable {
    case add = "ADD"
    case consume = "CONSUME"
    case adjust = "ADJUST"

    var title: String {
        switch self {
        case .add: return "入库"
        case .consume: return "用豆"
        case .adjust: return "调整"
        }
    }
}

struct BeanInventoryEvent: Identifiable, Codable, Equatable {
    var id: String { eventId }
    var eventId: String
    var batchId: String
    var kind: BeanEventKind
    var deltaMg: Int64
    var balanceMg: Int64
    var reason: String? = nil
    var createdAt: Date = Date()
    var batchSnapshot: CoffeeBeanBatch? = nil
}

struct BeanBatchBalance: Identifiable, Equatable {
    var id: String { batch.id }
    var batch: CoffeeBeanBatch
    var balanceMg: Int64

    var balanceGrams: Double { Double(balanceMg) / 1000.0 }
    var initialGrams: Double { Double(batch.initialMg) / 1000.0 }
    var remainingRatio: Double {
        guard batch.initialMg > 0 else { return 0 }
        return min(max(Double(balanceMg) / Double(batch.initialMg), 0), 1)
    }
}

/// Two-step dose selection: saving a draft does NOT deduct stock; explicit confirmation deducts once via idempotent eventId.
struct PendingBeanDose: Codable, Equatable {
    var eventId: String = UUID().uuidString
    var batchId: String
    var beanName: String
    var doseMg: Int64
    var confirmed: Bool = false
    var confirmedAt: Date? = nil
}

struct BeanInventoryEnvelope: Codable {
    var version: Int = 1
    var events: [BeanInventoryEvent]
    var sha256: String
}

enum BeanInventoryError: LocalizedError {
    case invalidInput(String)
    case insufficientStock
    case duplicateConflict
    case corruptedLedger(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let m): return m
        case .insufficientStock: return "当前批次余量不足，拒绝扣减库存"
        case .duplicateConflict: return "相同事件 ID 参数不一致，已拒绝重复写入"
        case .corruptedLedger(let m): return "豆子库存流水校验失败：\(m)"
        }
    }
}

/// Integer-milligram append-only ledger with SHA-256 verification and idempotent event replay.
final class BeanInventoryEngine {
    private(set) var batches: [BeanBatchBalance] = []
    private(set) var events: [BeanInventoryEvent] = []
    private(set) var corruptionWarning: String? = nil

    func load(from url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            batches = []
            events = []
            corruptionWarning = nil
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let env = try decoder.decode(BeanInventoryEnvelope.self, from: data)
            let expectedHash = Self.computeHash(events: env.events)
            guard expectedHash == env.sha256 else {
                throw BeanInventoryError.corruptedLedger("SHA-256 校验不匹配，保留原文件不覆盖")
            }
            let replayed = try Self.replay(events: env.events)
            events = env.events
            batches = replayed
            corruptionWarning = nil
        } catch {
            corruptionWarning = error.localizedDescription
        }
    }

    func addBatch(
        eventId: String = UUID().uuidString,
        beanName: String,
        roaster: String,
        initialGrams: Double,
        purchasedOn: Date?,
        roastedOn: Date?,
        openedOn: Date?,
        notes: String,
        existingBeanId: String? = nil,
        storageURL: URL
    ) throws -> BeanInventoryEvent {
        guard corruptionWarning == nil else {
            throw BeanInventoryError.corruptedLedger(corruptionWarning!)
        }
        let cleanName = beanName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRoaster = roaster.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw BeanInventoryError.invalidInput("请填写豆名") }
        let mg = Int64((initialGrams * 1000.0).rounded())
        guard mg > 0 else { throw BeanInventoryError.invalidInput("入库克重必须大于 0") }

        let matchedBeanId = existingBeanId ?? batches.first(where: {
            $0.batch.bean.name.caseInsensitiveCompare(cleanName) == .orderedSame &&
            $0.batch.bean.roaster.caseInsensitiveCompare(cleanRoaster) == .orderedSame
        })?.batch.bean.id ?? "bean-\(UUID().uuidString.prefix(8))"

        let batch = CoffeeBeanBatch(
            id: "batch-\(UUID().uuidString.prefix(8))",
            bean: CoffeeBean(id: matchedBeanId, name: cleanName, roaster: cleanRoaster),
            initialMg: mg,
            purchasedOn: purchasedOn,
            roastedOn: roastedOn,
            openedOn: openedOn,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let event = BeanInventoryEvent(
            eventId: eventId,
            batchId: batch.id,
            kind: .add,
            deltaMg: mg,
            balanceMg: mg,
            reason: nil,
            createdAt: Date(),
            batchSnapshot: batch
        )
        return try commit(event: event, storageURL: storageURL)
    }

    func consume(eventId: String, batchId: String, amountMg: Int64, storageURL: URL) throws -> BeanInventoryEvent {
        guard corruptionWarning == nil else {
            throw BeanInventoryError.corruptedLedger(corruptionWarning!)
        }
        guard amountMg > 0 else { throw BeanInventoryError.invalidInput("用豆克重必须大于 0") }
        if let existing = events.first(where: { $0.eventId == eventId }) {
            if existing.batchId == batchId && existing.kind == .consume && existing.deltaMg == -amountMg {
                return existing
            }
            throw BeanInventoryError.duplicateConflict
        }
        guard let current = batches.first(where: { $0.batch.id == batchId }) else {
            throw BeanInventoryError.invalidInput("未找到对应豆子批次")
        }
        let nextBalance = current.balanceMg - amountMg
        guard nextBalance >= 0 else { throw BeanInventoryError.insufficientStock }
        let event = BeanInventoryEvent(
            eventId: eventId,
            batchId: batchId,
            kind: .consume,
            deltaMg: -amountMg,
            balanceMg: nextBalance,
            reason: nil,
            createdAt: Date(),
            batchSnapshot: nil
        )
        return try commit(event: event, storageURL: storageURL)
    }

    func adjust(eventId: String = UUID().uuidString, batchId: String, deltaMg: Int64, reason: String, storageURL: URL) throws -> BeanInventoryEvent {
        guard corruptionWarning == nil else {
            throw BeanInventoryError.corruptedLedger(corruptionWarning!)
        }
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard deltaMg != 0 else { throw BeanInventoryError.invalidInput("调整量不能为 0") }
        guard !cleanReason.isEmpty else { throw BeanInventoryError.invalidInput("库存调整必须填写原因") }
        guard let current = batches.first(where: { $0.batch.id == batchId }) else {
            throw BeanInventoryError.invalidInput("未找到对应豆子批次")
        }
        let nextBalance = current.balanceMg + deltaMg
        guard nextBalance >= 0 else { throw BeanInventoryError.insufficientStock }
        let event = BeanInventoryEvent(
            eventId: eventId,
            batchId: batchId,
            kind: .adjust,
            deltaMg: deltaMg,
            balanceMg: nextBalance,
            reason: cleanReason,
            createdAt: Date(),
            batchSnapshot: nil
        )
        return try commit(event: event, storageURL: storageURL)
    }

    func exportJSON() -> Data? {
        let env = BeanInventoryEnvelope(events: events, sha256: Self.computeHash(events: events))
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try? enc.encode(env)
    }

    static func validateEventsInMemory(_ events: [BeanInventoryEvent]) throws -> [BeanBatchBalance] {
        try replay(events: events)
    }

    static func hashEvents(_ events: [BeanInventoryEvent]) -> String {
        computeHash(events: events)
    }

    private func commit(event: BeanInventoryEvent, storageURL: URL) throws -> BeanInventoryEvent {
        let candidateEvents = events + [event]
        let nextBatches = try Self.replay(events: candidateEvents)
        let env = BeanInventoryEnvelope(events: candidateEvents, sha256: Self.computeHash(events: candidateEvents))
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(env)
        try data.write(to: storageURL, options: .atomic)
        events = candidateEvents
        batches = nextBatches
        return event
    }

    private static func replay(events: [BeanInventoryEvent]) throws -> [BeanBatchBalance] {
        var map: [String: BeanBatchBalance] = [:]
        var order: [String] = []
        var seenEventIds = Set<String>()
        for ev in events {
            guard !seenEventIds.contains(ev.eventId) else {
                throw BeanInventoryError.corruptedLedger("重复事件 ID: \(ev.eventId)")
            }
            seenEventIds.insert(ev.eventId)
            switch ev.kind {
            case .add:
                guard let snap = ev.batchSnapshot, snap.initialMg > 0, ev.deltaMg == snap.initialMg, ev.balanceMg == snap.initialMg else {
                    throw BeanInventoryError.corruptedLedger("入库记录损坏: \(ev.eventId)")
                }
                map[snap.id] = BeanBatchBalance(batch: snap, balanceMg: snap.initialMg)
                order.append(snap.id)
            case .consume, .adjust:
                guard var cur = map[ev.batchId] else {
                    throw BeanInventoryError.corruptedLedger("未知批次: \(ev.batchId)")
                }
                let next = cur.balanceMg + ev.deltaMg
                guard next >= 0 && next == ev.balanceMg else {
                    throw BeanInventoryError.corruptedLedger("余量不一致: \(ev.eventId)")
                }
                cur.balanceMg = next
                map[ev.batchId] = cur
            }
        }
        return order.reversed().compactMap { map[$0] }
    }

    private static func computeHash(events: [BeanInventoryEvent]) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let bytes = (try? enc.encode(events)) ?? Data()
        let digest = SHA256.hash(data: bytes)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
