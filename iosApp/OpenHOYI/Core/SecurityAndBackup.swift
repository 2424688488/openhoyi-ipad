import Foundation
import Security
import CryptoKit
import UIKit
import PDFKit

// MARK: - iOS Keychain Credential Vault (No Plaintext API Keys or BLE Passwords in JSON / Backups)

enum KeychainVault {
    private static let service = "io.openhoyi.ipad.credentials"
    private static var fallbackMemory: [String: String] = [:]

    static func save(account: String, secret: String) {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let up = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if up != errSecSuccess { fallbackMemory[account] = trimmed }
        } else {
            var addQuery = query
            attributes.forEach { addQuery[$0.key] = $0.value }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                fallbackMemory[account] = trimmed
            }
        }
    }

    static func load(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, let str = String(data: data, encoding: .utf8) {
            return str
        }
        return fallbackMemory[account] ?? ""
    }

    static func delete(account: String) {
        fallbackMemory.removeValue(forKey: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Transactional Full Backup & Legacy HOYI_BACKUP Validator

enum BackupValidationError: LocalizedError, Equatable {
    case oversizedFile
    case unsupportedFormatOrVersion(String)
    case checksumMismatch
    case invalidCurveData(String)
    case invalidQuickSlots
    case invalidShotHistory
    case invalidBeanLedger(String)
    case blockedByActiveOperation(String)

    var errorDescription: String? {
        switch self {
        case .oversizedFile:
            return "备份文件超过 20 MB 上限，已拒绝导入"
        case .unsupportedFormatOrVersion(let detail):
            return "不支持的备份格式或版本：\(detail)"
        case .checksumMismatch:
            return "备份文件校验和不匹配（已损坏或被修改），原数据保持不变"
        case .invalidCurveData(let detail):
            return "备份中的自定义配方参数无效（\(detail)），原数据保持不变"
        case .invalidQuickSlots:
            return "备份中的首页 5 快捷槽位引用无效，原数据保持不变"
        case .invalidShotHistory:
            return "备份中的萃取历史记录存在无效字段或重复 ID，原数据保持不变"
        case .invalidBeanLedger(let detail):
            return "备份中的咖啡豆库存流水校验失败（\(detail)），原数据保持不变"
        case .blockedByActiveOperation(let detail):
            return detail
        }
    }
}

struct ValidatedNativeBackup {
    let customCurves: [HoyiCurve]
    let quickSlotIds: [String]
    let history: [ExtractionRecord]
    let beanEvents: [BeanInventoryEvent]?
    let replayedBatches: [BeanBatchBalance]?
    let beanEnvelopeData: Data?
    let appearance: AppAppearanceSettings
}

struct ValidatedLegacyHoyiBackup {
    let legacyCurves: LegacyCurveBundle
    let legacyShots: [LegacyShotRecord]
    let importedBeans: [(name: String, roaster: String, notes: String)]
    let darkMode: Bool?
    let language: AppLanguage?
    let brewSoundEnabled: Bool?
}

enum BackupRestoreValidator {
    static let maxBytes = 20 * 1024 * 1024

    static func computeCanonicalSha256(for doc: FullAppBackupDocument) throws -> String {
        var stripped = doc
        stripped.sha256 = ""
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let bytes = try enc.encode(stripped)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// Validates 100% of OPENHOYI_IPAD_BACKUP in memory before any live store field or file is mutated.
    static func validateNativeBackup(data: Data, factoryCurveIds: Set<String>) throws -> ValidatedNativeBackup {
        guard data.count <= maxBytes else { throw BackupValidationError.oversizedFile }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let backup = try dec.decode(FullAppBackupDocument.self, from: data)

        guard backup.format == "OPENHOYI_IPAD_BACKUP" else {
            throw BackupValidationError.unsupportedFormatOrVersion(backup.format)
        }
        guard backup.version == 1 else {
            throw BackupValidationError.unsupportedFormatOrVersion("version=\(backup.version)")
        }

        let expectedSha = try computeCanonicalSha256(for: backup)
        guard !backup.sha256.isEmpty, backup.sha256.lowercased() == expectedSha else {
            throw BackupValidationError.checksumMismatch
        }

        // Validate all custom curves
        var customIds = Set<String>()
        for c in backup.customCurves {
            let trimmedName = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.isFactory || trimmedName.isEmpty || trimmedName.count > 100 {
                throw BackupValidationError.invalidCurveData(c.id)
            }
            if factoryCurveIds.contains(c.id) || !customIds.insert(c.id).inserted {
                throw BackupValidationError.invalidCurveData("重复或冲突 ID: \(c.id)")
            }
            if !(75...105).contains(c.temperatureC) || !(1...4).contains(c.segmentCount) {
                throw BackupValidationError.invalidCurveData("\(trimmedName) 温度或分段越界")
            }
            if c.variableFlowLogic && c.segmentCount < 2 {
                throw BackupValidationError.invalidCurveData("\(trimmedName) 变流至少需要 2 段")
            }
            if c.targets.count != 4 || c.segmentFlowMl.count != 4 || c.flowMl <= 0 || !(0...2000).contains(c.weightTenthsGram) {
                throw BackupValidationError.invalidCurveData("\(trimmedName) 目标数组或水量越界")
            }
        }

        let validAllCurveIds = factoryCurveIds.union(customIds)
        guard backup.quickSlotIds.count == 5,
              backup.quickSlotIds.allSatisfy({ validAllCurveIds.contains($0) }) else {
            throw BackupValidationError.invalidQuickSlots
        }

        var shotIds = Set<String>()
        for shot in backup.history {
            if shot.id.isEmpty || !shotIds.insert(shot.id).inserted || shot.durationSec < 0 {
                throw BackupValidationError.invalidShotHistory
            }
            if shot.samples.contains(where: { $0.elapsedSec < 0 || !$0.pressureBar.isFinite || !$0.brewTempC.isFinite }) {
                throw BackupValidationError.invalidShotHistory
            }
        }

        var replayedBatches: [BeanBatchBalance]? = nil
        var encodedBeanEnvelope: Data? = nil
        if let bev = backup.beanEvents {
            do {
                let batches = try BeanInventoryEngine.validateEventsInMemory(bev)
                replayedBatches = batches
                let env = BeanInventoryEnvelope(events: bev, sha256: BeanInventoryEngine.hashEvents(bev))
                let enc = JSONEncoder()
                enc.outputFormatting = [.sortedKeys]
                enc.dateEncodingStrategy = .iso8601
                encodedBeanEnvelope = try enc.encode(env)
            } catch {
                throw BackupValidationError.invalidBeanLedger(error.localizedDescription)
            }
        }

        return ValidatedNativeBackup(
            customCurves: backup.customCurves,
            quickSlotIds: backup.quickSlotIds,
            history: backup.history,
            beanEvents: backup.beanEvents,
            replayedBatches: replayedBatches,
            beanEnvelopeData: encodedBeanEnvelope,
            appearance: backup.appearance
        )
    }

    /// Validates Codex `HOYI_BACKUP` (version 1) from `hoyi-backup.js` for lossless read-only migration.
    static func validateLegacyHoyiBackup(data: Data) throws -> ValidatedLegacyHoyiBackup {
        guard data.count <= maxBytes else { throw BackupValidationError.oversizedFile }
        guard let rawText = String(data: data, encoding: .utf8)?.replacingOccurrences(of: "\u{FEFF}", with: ""),
              let cleanData = rawText.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: cleanData) as? [String: Any],
              (root["format"] as? String) == "HOYI_BACKUP" else {
            throw BackupValidationError.unsupportedFormatOrVersion("非 HOYI_BACKUP")
        }
        guard (root["version"] as? Int) == 1 else {
            throw BackupValidationError.unsupportedFormatOrVersion("HOYI_BACKUP version != 1")
        }
        guard let createdAt = root["createdAt"] as? String, !createdAt.isEmpty,
              let payload = root["payload"] as? [String: Any],
              let curvesObj = payload["curves"] as? [String: Any],
              let curveList = curvesObj["list"] as? [Any], curveList.count >= 5, curveList.count <= 10000,
              let beansArr = payload["beans"] as? [[String: Any]], beansArr.count <= 10000,
              let historyObj = payload["history"] as? [String: Any],
              (historyObj["version"] as? Int) == 1,
              let prefsObj = payload["preferences"] as? [String: Any] else {
            throw BackupValidationError.unsupportedFormatOrVersion("HOYI_BACKUP 字段不完整")
        }

        // Convert curvesObj into LegacyCurveBundle format
        let catLabels = (curvesObj["categories"] as? [String: String]) ?? [:]
        var legacyItems: [LegacyCurveItem] = []
        for (idx, raw) in curveList.enumerated() {
            guard let row = raw as? [String: Any] else {
                throw BackupValidationError.invalidCurveData("曲线项 #\(idx + 1)")
            }
            let isEmptyDock = (row["isEmptyDock"] as? Bool) ?? false
            if !isEmptyDock {
                guard row["temp"] is NSNumber, row["seg"] is NSNumber else {
                    throw BackupValidationError.invalidCurveData("曲线 #\(idx + 1) 缺少 temp/seg")
                }
            }
            let cname = ((row["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            legacyItems.append(
                LegacyCurveItem(
                    index: idx,
                    name: cname.isEmpty ? "槽位 \(idx + 1)" : cname,
                    category: (row["category"] as? String) ?? "",
                    factory: (row["factory"] as? Bool) ?? false,
                    temperatureC: (row["temp"] as? NSNumber)?.intValue,
                    waterMl: (row["flow"] as? NSNumber)?.intValue,
                    weightTenthsGram: (row["weight"] as? NSNumber)?.intValue,
                    segments: (row["seg"] as? NSNumber)?.intValue
                )
            )
        }
        let curveBundle = LegacyCurveBundle(
            factoryVersion: (curvesObj["factoryVersion"] as? NSNumber)?.intValue,
            categoryLabels: catLabels,
            curves: legacyItems
        )

        let historyBytes = try JSONSerialization.data(withJSONObject: historyObj)
        let shots = try LegacyImportCodec.parseLegacyHistory(data: historyBytes)

        var seenBeanIds = Set<String>()
        var parsedBeans: [(name: String, roaster: String, notes: String)] = []
        for b in beansArr {
            guard let bid = b["id"] as? String, !bid.isEmpty, seenBeanIds.insert(bid).inserted,
                  let bname = (b["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !bname.isEmpty else {
                throw BackupValidationError.invalidBeanLedger("HOYI_BACKUP 咖啡豆记录不完整")
            }
            let roaster = (b["roaster"] as? String) ?? ""
            let notes = (b["notes"] as? String) ?? ""
            parsedBeans.append((bname, roaster, notes))
        }

        let dark = prefsObj["appbg"] as? Bool
        let lang: AppLanguage? = {
            guard let l = prefsObj["lang"] as? String else { return nil }
            return l.lowercased().hasPrefix("en") ? .en : .zhHans
        }()
        let sound: Bool? = {
            if let b = prefsObj["brewTips"] as? Bool { return b }
            if let n = prefsObj["brewTips"] as? Int { return n != 0 }
            return nil
        }()

        return ValidatedLegacyHoyiBackup(
            legacyCurves: curveBundle,
            legacyShots: shots,
            importedBeans: parsedBeans,
            darkMode: dark,
            language: lang,
            brewSoundEnabled: sound
        )
    }
}
