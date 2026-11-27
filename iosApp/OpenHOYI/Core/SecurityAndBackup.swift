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

// MARK: - Multimodal AI Attachment Processor (Aligned with AiAttachment.kt, AiAttachmentConversation.kt & AiDocumentOcr.kt)

struct PreparedAiAttachment: Identifiable, Equatable {
    enum Kind: String, Equatable { case imageJpeg, text, pdfDocument }
    let id: String
    let safeName: String
    let kind: Kind
    let data: Data
    var extractedText: String? = nil

    var summaryLabel: String {
        switch kind {
        case .imageJpeg: return "🖼 \(safeName) (\(max(1, data.count / 1024)) KB)"
        case .text: return "📄 \(safeName)"
        case .pdfDocument: return "📑 \(safeName)"
        }
    }
}

enum AiAttachmentProcessor {
    static let maxAttachments = 3
    static let maxSourceImageBytes = 20 * 1024 * 1024
    static let maxNormalizedJpegBytes = 1024 * 1024
    static let maxTextBytes = 128 * 1024
    static let maxPdfBytes = 10 * 1024 * 1024
    static let maxImageEdge: CGFloat = 3200

    static func sanitizeName(_ raw: String, fallbackExt: String) -> String {
        let leaf = (raw as NSString).lastPathComponent
        let base = ((leaf as NSString).deletingPathExtension)
            .unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .prefix(64)
        let cleanBase = String(String.UnicodeScalarView(base)).trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleanBase.isEmpty ? "attachment" : cleanBase) + "." + fallbackExt
    }

    /// Re-renders image to strip EXIF/GPS metadata, clamps edge <= 3200px, and binary-searches JPEG <= 1 MiB.
    static func prepareImage(rawData: Data, filename: String) throws -> PreparedAiAttachment {
        guard !rawData.isEmpty, rawData.count <= maxSourceImageBytes else {
            throw NSError(domain: "OpenHOYI.AI", code: 1, userInfo: [NSLocalizedDescriptionKey: "图片大小需在 20 MB 以内"])
        }
        guard let image = UIImage(data: rawData), image.size.width > 0, image.size.height > 0 else {
            throw NSError(domain: "OpenHOYI.AI", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法解码该图片格式"])
        }

        var targetSize = image.size
        let maxSide = max(targetSize.width, targetSize.height)
        if maxSide > maxImageEdge {
            let ratio = maxImageEdge / maxSide
            targetSize = CGSize(width: floor(targetSize.width * ratio), height: floor(targetSize.height * ratio))
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: targetSize, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        var bestJpeg: Data? = nil
        var low: CGFloat = 0.25
        var high: CGFloat = 0.95
        for _ in 0..<6 {
            let mid = (low + high) / 2.0
            if let candidate = normalized.jpegData(compressionQuality: mid), candidate.count <= maxNormalizedJpegBytes {
                bestJpeg = candidate
                low = mid + 0.02
            } else {
                high = mid - 0.02
            }
        }
        if bestJpeg == nil {
            bestJpeg = normalized.jpegData(compressionQuality: 0.2)
        }
        guard let jpeg = bestJpeg, jpeg.count >= 3, jpeg.count <= maxNormalizedJpegBytes,
              jpeg[0] == 0xFF, jpeg[1] == 0xD8, jpeg[2] == 0xFF else {
            throw NSError(domain: "OpenHOYI.AI", code: 3, userInfo: [NSLocalizedDescriptionKey: "图片压缩后仍超过 1 MB 限制，请裁剪后重试"])
        }

        return PreparedAiAttachment(
            id: UUID().uuidString.lowercased(),
            safeName: sanitizeName(filename, fallbackExt: "jpg"),
            kind: .imageJpeg,
            data: jpeg
        )
    }

    static func prepareText(rawData: Data, filename: String, ext: String) throws -> PreparedAiAttachment {
        guard !rawData.isEmpty, rawData.count <= maxTextBytes else {
            throw NSError(domain: "OpenHOYI.AI", code: 4, userInfo: [NSLocalizedDescriptionKey: "文本附件需在 128 KB 以内"])
        }
        guard var text = String(data: rawData, encoding: .utf8) else {
            throw NSError(domain: "OpenHOYI.AI", code: 5, userInfo: [NSLocalizedDescriptionKey: "附件须为 UTF-8 纯文本或 JSON"])
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "OpenHOYI.AI", code: 6, userInfo: [NSLocalizedDescriptionKey: "文本附件内容为空"])
        }
        // Reject bidi override characters per upstream AiAttachmentPolicy.validateText
        let forbidden: Set<UnicodeScalar> = ["\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{061C}", "\u{200E}", "\u{200F}"]
        if text.unicodeScalars.contains(where: { forbidden.contains($0) }) {
            throw NSError(domain: "OpenHOYI.AI", code: 7, userInfo: [NSLocalizedDescriptionKey: "文本含有不支持的控制字符"])
        }
        return PreparedAiAttachment(
            id: UUID().uuidString.lowercased(),
            safeName: sanitizeName(filename, fallbackExt: ext),
            kind: .text,
            data: Data(text.utf8),
            extractedText: text
        )
    }

    static func preparePdf(rawData: Data, filename: String) throws -> PreparedAiAttachment {
        guard rawData.count >= 5, rawData.count <= maxPdfBytes,
              String(data: rawData.prefix(5), encoding: .ascii) == "%PDF-" else {
            throw NSError(domain: "OpenHOYI.AI", code: 8, userInfo: [NSLocalizedDescriptionKey: "不是有效的 PDF 文档（上限 10 MB）"])
        }
        var localExtracted: String? = nil
        if let pdf = PDFDocument(data: rawData) {
            var pagesText = ""
            for i in 0..<min(pdf.pageCount, 30) {
                if let p = pdf.page(at: i)?.string, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pagesText += "[Page \(i + 1)]\n\(p)\n\n"
                }
            }
            if !pagesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                localExtracted = String(pagesText.prefix(100_000))
            }
        }
        return PreparedAiAttachment(
            id: UUID().uuidString.lowercased(),
            safeName: sanitizeName(filename, fallbackExt: "pdf"),
            kind: .pdfDocument,
            data: rawData,
            extractedText: localExtracted
        )
    }

    /// Calls DeepSeek OCR endpoint (`https://api.deepseek.com/v1/tools/ocr`) when a PDF has no embedded text layer.
    static func recognizePdfViaDeepSeekOcr(attachment: PreparedAiAttachment, apiKey: String) async throws -> String {
        guard let url = URL(string: "https://api.deepseek.com/v1/tools/ocr") else { throw URLError(.badURL) }
        let boundary = "OpenHOYI" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"purpose\"\r\n\r\ntext_recognition\r\n".utf8))
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"document.pdf\"\r\nContent-Type: application/pdf\r\n\r\n".utf8))
        body.append(attachment.data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.httpBody = body

        let (respData, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DeepSeek.OCR", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "PDF 文字识别未完成 (HTTP \(http.statusCode))"])
        }
        guard let obj = try JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let pages = obj["pages"] as? [[String: Any]] else {
            throw NSError(domain: "DeepSeek.OCR", code: -1, userInfo: [NSLocalizedDescriptionKey: "OCR 响应解析失败"])
        }
        let joined = pages.enumerated().map { idx, page in
            "[OCR page \(idx + 1)]\n\((page["text"] as? String) ?? "")"
        }.joined(separator: "\n\n")
        return String(joined.prefix(120_000))
    }
}
