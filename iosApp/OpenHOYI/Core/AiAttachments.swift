import Foundation
import UIKit
import CryptoKit

// MARK: - Attachment model & policy (AiAttachment.kt, AiAttachmentDocuments.kt, AiAttachmentVault.kt)

enum AiAttachmentKind: String, Codable, Equatable { case image, text, document, ocrText }

struct AiAttachmentRef: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var mime: String
    var size: Int
    var kind: AiAttachmentKind

    var dictionary: [String: Any] {
        ["id": id, "name": name, "mime": mime, "size": size, "kind": kind.rawValue]
    }

    static func from(dictionary d: [String: Any]) -> AiAttachmentRef? {
        guard let id = d["id"] as? String, let name = d["name"] as? String, let mime = d["mime"] as? String,
              let size = (d["size"] as? NSNumber)?.intValue, let kindRaw = d["kind"] as? String,
              let kind = AiAttachmentKind(rawValue: kindRaw) else { return nil }
        return AiAttachmentRef(id: id, name: name, mime: mime, size: size, kind: kind)
    }
}

struct PreparedAiAttachment: Identifiable, Equatable {
    let ref: AiAttachmentRef
    let data: Data
    var id: String { ref.id }
    var safeName: String { ref.name }
    var kind: AiAttachmentKind { ref.kind }

    var summaryLabel: String {
        switch ref.kind {
        case .image: return "🖼 \(ref.name) (\(max(1, ref.size / 1024)) KB)"
        case .text: return "📄 \(ref.name)"
        case .document: return "📑 \(ref.name) · 待文字识别"
        case .ocrText: return "📑 \(ref.name) · 已识别文字"
        }
    }
}

struct AiAttachmentError: LocalizedError, Equatable {
    enum Problem: String { case count, size, type, image, text, document, unavailable, model }
    let problem: Problem
    var errorDescription: String? {
        switch problem {
        case .count: return "单次最多附带 3 个附件"
        case .size: return "附件大小超出限制（图片原图 ≤20 MB，文本 ≤128 KB，文档 ≤10 MB，合计 ≤20 MB）"
        case .type: return "不支持的附件类型（支持图片、TXT/MD/CSV/JSON、PDF/DOCX/PPTX）"
        case .image: return "无法处理该图片，或压缩后仍超过 1 MB"
        case .text: return "文本须为有效 UTF-8，且不得包含不可见方向控制字符"
        case .document: return "文档格式无效或为旧版 DOC/PPT（仅支持 PDF、DOCX、PPTX）"
        case .unavailable: return "附件读取失败，请重新选择"
        case .model: return "当前模型不支持图片，请切换到 DeepSeek Flash"
        }
    }
}

enum AiAttachmentPolicy {
    static let maxCount = 3
    static let maxSourceImageBytes = 20 * 1024 * 1024
    static let maxImageBytes = 1024 * 1024
    static let maxTextBytes = 128 * 1024
    static let maxExtractedBytes = 1024 * 1024
    static let maxDocumentBytes = 10 * 1024 * 1024
    static let maxTotalBytes = 20 * 1024 * 1024
    static let maxEdge: CGFloat = 3200
    static let pdfMime = "application/pdf"
    static let docxMime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    static let pptxMime = "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    static let textMimes: [String: String] = ["txt": "text/plain", "md": "text/markdown", "csv": "text/csv", "json": "application/json"]
    static let imageExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif"]

    static func safeName(_ raw: String) -> String {
        let leaf = raw.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? raw
        var out = String.UnicodeScalarView()
        for s in leaf.unicodeScalars {
            if out.count >= 96 { break }
            switch s.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate: continue
            default: out.append(s)
            }
        }
        let t = String(out).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "attachment" : t
    }

    static func typedName(_ name: String, ext: String) -> String {
        let base = (safeName(name) as NSString).deletingPathExtension
        return safeName(String(base.prefix(88))) + "." + ext
    }

    /// bidi/format controls and ISO controls (except \n \r \t) are rejected, like AiAttachmentPolicy.validateText.
    static func validateText(_ data: Data, maxBytes: Int = maxTextBytes) throws -> String {
        guard !data.isEmpty, data.count <= maxBytes else { throw AiAttachmentError(problem: .size) }
        guard var text = String(data: data, encoding: .utf8) else { throw AiAttachmentError(problem: .text) }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AiAttachmentError(problem: .text) }
        let forbidden: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x061C, 0x200E, 0x200F]
        for s in text.unicodeScalars {
            if forbidden.contains(s.value) { throw AiAttachmentError(problem: .text) }
            if s.properties.generalCategory == .control, s.value != 0x0A, s.value != 0x0D, s.value != 0x09 {
                throw AiAttachmentError(problem: .text)
            }
        }
        return text
    }

    static func imageSignature(_ b: Data, mime: String) -> Bool {
        let bytes = [UInt8](b.prefix(12))
        switch mime {
        case "image/jpeg": return bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF
        case "image/png": return bytes.count >= 8 && Array(bytes.prefix(8)) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        case "image/webp": return bytes.count >= 12 && String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF" && String(bytes: bytes[8..<12], encoding: .ascii) == "WEBP"
        default: return false
        }
    }
}

// MARK: - Container validation for PDF / DOCX / PPTX (local structure check only; not a renderer)

enum AiOfficeDocuments {
    static func validate(_ data: Data, mime: String) throws {
        guard !data.isEmpty, data.count <= AiAttachmentPolicy.maxDocumentBytes else { throw AiAttachmentError(problem: .size) }
        let ok: Bool
        switch mime {
        case AiAttachmentPolicy.pdfMime:
            let b = [UInt8](data.prefix(8))
            ok = b.count >= 8 && Array(b[0..<5]) == Array("%PDF-".utf8) &&
                (UInt8(ascii: "1")...UInt8(ascii: "2")).contains(b[5]) && b[6] == UInt8(ascii: ".") &&
                (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(b[7])
        case AiAttachmentPolicy.docxMime: ok = officeZip(data, expected: "word/document.xml", forbidden: "ppt/presentation.xml")
        case AiAttachmentPolicy.pptxMime: ok = officeZip(data, expected: "ppt/presentation.xml", forbidden: "word/document.xml")
        default: ok = false
        }
        if !ok { throw AiAttachmentError(problem: .document) }
    }

    struct ZipEntryInfo { let name: String; let compressed: UInt64; let uncompressed: UInt64 }

    /// Reads the central directory only; never inflates content.
    static func centralDirectory(_ data: Data) -> [ZipEntryInfo]? {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> UInt64 { UInt64(bytes[i]) | UInt64(bytes[i + 1]) << 8 | UInt64(bytes[i + 2]) << 16 | UInt64(bytes[i + 3]) << 24 }
        guard bytes.count >= 22 else { return nil }
        var eocd = -1
        var i = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while i >= lowest {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return nil }
        let total = u16(eocd + 10)
        let cdSize = Int(u32(eocd + 12))
        let cdOffset = Int(u32(eocd + 16))
        guard total <= 512, cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= eocd else { return nil }
        var entries: [ZipEntryInfo] = []
        var p = cdOffset
        for _ in 0..<total {
            guard p + 46 <= bytes.count, bytes[p] == 0x50, bytes[p + 1] == 0x4B, bytes[p + 2] == 0x01, bytes[p + 3] == 0x02 else { return nil }
            let comp = u32(p + 20), uncomp = u32(p + 24)
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            guard p + 46 + nameLen <= bytes.count, let name = String(bytes: bytes[(p + 46)..<(p + 46 + nameLen)], encoding: .utf8) else { return nil }
            entries.append(ZipEntryInfo(name: name, compressed: comp, uncompressed: uncomp))
            p += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    static func officeZip(_ data: Data, expected: String, forbidden: String) -> Bool {
        guard let entries = centralDirectory(data) else { return false }
        var names = Set<String>()
        var expanded: UInt64 = 0
        for e in entries {
            let n = e.name
            if n.count > 256 || n.hasPrefix("/") || n.contains("\\") || n.split(separator: "/").contains("..") ||
                n.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) || !names.insert(n).inserted { return false }
            expanded += e.uncompressed
            if expanded > 32 * 1024 * 1024 || expanded > max(UInt64(1024 * 1024), UInt64(data.count) * 200) { return false }
        }
        return names.contains("[Content_Types].xml") && names.contains(expected) && !names.contains(forbidden)
    }
}

// MARK: - Preparation (image re-render, text, documents)

enum AiAttachmentProcessor {
    static var maxAttachments: Int { AiAttachmentPolicy.maxCount }

    static func sanitizeName(_ raw: String, fallbackExt: String) -> String {
        AiAttachmentPolicy.typedName(raw, ext: fallbackExt)
    }

    /// Re-renders to strip EXIF/GPS, clamps the long edge to 3200 px, and searches the highest JPEG quality <= 1 MiB.
    static func prepareImage(rawData: Data, filename: String, existing: [AiAttachmentRef] = []) throws -> PreparedAiAttachment {
        try checkCapacity(existing, adding: 0)
        guard !rawData.isEmpty, rawData.count <= AiAttachmentPolicy.maxSourceImageBytes else { throw AiAttachmentError(problem: .size) }
        guard let image = UIImage(data: rawData), image.size.width > 0, image.size.height > 0,
              image.size.width * image.size.height <= 100_000_000 else { throw AiAttachmentError(problem: .image) }
        var target = image.size
        let longest = max(target.width, target.height)
        if longest > AiAttachmentPolicy.maxEdge {
            let r = AiAttachmentPolicy.maxEdge / longest
            target = CGSize(width: max(1, floor(target.width * r)), height: max(1, floor(target.height * r)))
        }
        var current = target
        for _ in 0..<8 {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let normalized = UIGraphicsImageRenderer(size: current, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: current))
                image.draw(in: CGRect(origin: .zero, size: current))
            }
            if let jpeg = bestQualityJpeg(normalized, minQuality: current.width > 800 ? 0.5 : 0.05) {
                guard AiAttachmentPolicy.imageSignature(jpeg, mime: "image/jpeg") else { throw AiAttachmentError(problem: .image) }
                try checkCapacity(existing, adding: jpeg.count)
                let ref = AiAttachmentRef(id: UUID().uuidString.lowercased(),
                                          name: AiAttachmentPolicy.typedName(filename, ext: "jpg"),
                                          mime: "image/jpeg", size: jpeg.count, kind: .image)
                return PreparedAiAttachment(ref: ref, data: jpeg)
            }
            current = CGSize(width: max(1, floor(current.width * 0.8)), height: max(1, floor(current.height * 0.8)))
        }
        throw AiAttachmentError(problem: .image)
    }

    private static func bestQualityJpeg(_ image: UIImage, minQuality: CGFloat) -> Data? {
        func size(_ q: CGFloat) -> Data? { image.jpegData(compressionQuality: q) }
        if let top = size(1.0), top.count <= AiAttachmentPolicy.maxImageBytes { return top }
        var low = minQuality, high: CGFloat = 0.99
        var best: Data?
        for _ in 0..<7 {
            let mid = (low + high) / 2
            if let d = size(mid), d.count <= AiAttachmentPolicy.maxImageBytes { best = d; low = mid } else { high = mid }
        }
        return best
    }

    static func prepareText(rawData: Data, filename: String, ext: String, existing: [AiAttachmentRef] = []) throws -> PreparedAiAttachment {
        guard let mime = AiAttachmentPolicy.textMimes[ext.lowercased()] else { throw AiAttachmentError(problem: .type) }
        try checkCapacity(existing, adding: 0)
        let text = try AiAttachmentPolicy.validateText(rawData)
        let used = existing.filter { $0.kind == .text }.reduce(0) { $0 + $1.size }
        guard used + rawData.count <= AiAttachmentPolicy.maxTextBytes else { throw AiAttachmentError(problem: .size) }
        try checkCapacity(existing, adding: rawData.count)
        let ref = AiAttachmentRef(id: UUID().uuidString.lowercased(),
                                  name: AiAttachmentPolicy.typedName(filename, ext: ext.lowercased()),
                                  mime: mime, size: rawData.count, kind: .text)
        return PreparedAiAttachment(ref: ref, data: Data(text.utf8))
    }

    static func prepareDocument(rawData: Data, filename: String, ext: String, existing: [AiAttachmentRef] = []) throws -> PreparedAiAttachment {
        let mime: String
        switch ext.lowercased() {
        case "pdf": mime = AiAttachmentPolicy.pdfMime
        case "docx": mime = AiAttachmentPolicy.docxMime
        case "pptx": mime = AiAttachmentPolicy.pptxMime
        case "doc", "ppt": throw AiAttachmentError(problem: .document) // legacy formats are rejected, never converted
        default: throw AiAttachmentError(problem: .type)
        }
        try checkCapacity(existing, adding: 0)
        try AiOfficeDocuments.validate(rawData, mime: mime)
        try checkCapacity(existing, adding: rawData.count)
        let ref = AiAttachmentRef(id: UUID().uuidString.lowercased(),
                                  name: AiAttachmentPolicy.typedName(filename, ext: ext.lowercased()),
                                  mime: mime, size: rawData.count, kind: .document)
        return PreparedAiAttachment(ref: ref, data: rawData)
    }

    /// Routes a picked file to the right preparer by extension.
    static func prepare(rawData: Data, filename: String, existing: [AiAttachmentRef] = []) throws -> PreparedAiAttachment {
        let ext = (filename as NSString).pathExtension.lowercased()
        if AiAttachmentPolicy.imageExts.contains(ext) { return try prepareImage(rawData: rawData, filename: filename, existing: existing) }
        if ["pdf", "docx", "pptx", "doc", "ppt"].contains(ext) { return try prepareDocument(rawData: rawData, filename: filename, ext: ext, existing: existing) }
        return try prepareText(rawData: rawData, filename: filename, ext: ext, existing: existing)
    }

    private static func checkCapacity(_ existing: [AiAttachmentRef], adding bytes: Int) throws {
        if existing.count >= AiAttachmentPolicy.maxCount { throw AiAttachmentError(problem: .count) }
        if existing.reduce(0, { $0 + $1.size }) + bytes > AiAttachmentPolicy.maxTotalBytes { throw AiAttachmentError(problem: .size) }
    }
}

// MARK: - Encrypted attachment vault (AES-GCM, key in Keychain, excluded from device backups)

final class AiAttachmentVault {
    static let shared = AiAttachmentVault()
    private let keyAccount = "ai.vault.key"

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent("OpenHOYI/ai-vault", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    func symmetricKey() -> SymmetricKey {
        let existing = KeychainVault.load(account: keyAccount)
        if let data = Data(base64Encoded: existing), data.count == 32 { return SymmetricKey(data: data) }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        KeychainVault.save(account: keyAccount, secret: raw.base64EncodedString())
        return key
    }

    private func aad(_ context: String) -> Data { Data("openhoyi.ai.\(context).v1".utf8) }

    func seal(_ data: Data, context: String = "attachment") throws -> Data {
        let box = try AES.GCM.seal(data, using: symmetricKey(), authenticating: aad(context))
        guard let combined = box.combined else { throw AiAttachmentError(problem: .unavailable) }
        return combined
    }

    func open(_ sealed: Data, context: String = "attachment") throws -> Data {
        let box = try AES.GCM.SealedBox(combined: sealed)
        return try AES.GCM.open(box, using: symmetricKey(), authenticating: aad(context))
    }

    func save(_ item: PreparedAiAttachment) throws {
        let sealed = try seal(item.data)
        try sealed.write(to: directory.appendingPathComponent(item.id + ".bin"), options: [.atomic, .completeFileProtection])
    }

    func load(_ ref: AiAttachmentRef) throws -> Data {
        let sealed = try Data(contentsOf: directory.appendingPathComponent(ref.id + ".bin"))
        let data = try open(sealed)
        guard data.count == ref.size else { throw AiAttachmentError(problem: .unavailable) }
        return data
    }

    func remove(ids: [String]) {
        for id in ids { try? FileManager.default.removeItem(at: directory.appendingPathComponent(id + ".bin")) }
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}

// MARK: - Document OCR (AiDocumentOcr.kt): independent two-stage flow, no Files API, no retry

struct AiOcrResult {
    let text: String
    let pages: Int
    let incomplete: Bool
    let inputTokens: Int64
    let outputTokens: Int64
}

struct AiOcrFailure: LocalizedError {
    enum Problem { case key, auth, rateLimit, limit, invalid, rejected, unknown }
    let problem: Problem
    let mayHaveCharged: Bool
    var errorDescription: String? {
        let base: String
        switch problem {
        case .key: base = "API 密钥无效或已变更"
        case .auth: base = "DeepSeek 鉴权失败"
        case .rateLimit: base = "额度不足或请求过快"
        case .limit: base = "识别结果超出大小上限"
        case .invalid: base = "文档无法识别"
        case .rejected: base = "DeepSeek 拒绝了该文档"
        case .unknown: base = "文字识别未完成"
        }
        return mayHaveCharged ? base + "（可能已计费，不会自动重试）" : base
    }
}

enum AiDocumentOcr {
    static let endpoint = "https://api.deepseek.com/v1/tools/ocr"
    static let maxResponseBytes = 2 * 1024 * 1024

    static func multipartBody(boundary: String, mime: String, data: Data) -> Data {
        let ext = mime == AiAttachmentPolicy.pdfMime ? "pdf" : (mime == AiAttachmentPolicy.docxMime ? "docx" : "pptx")
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"purpose\"\r\n\r\ntext_recognition\r\n".utf8))
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"document.\(ext)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }

    static func recognize(_ item: PreparedAiAttachment, apiKey: String) async throws -> AiOcrResult {
        guard item.kind == .document else { throw AiOcrFailure(problem: .invalid, mayHaveCharged: false) }
        try? AiOfficeDocuments.validate(item.data, mime: item.ref.mime)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 8, !key.contains(where: { $0.isWhitespace || $0.isNewline }), let url = URL(string: endpoint) else {
            throw AiOcrFailure(problem: .key, mayHaveCharged: false)
        }
        let boundary = "OpenHOYI" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var req = URLRequest(url: url, timeoutInterval: 185)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = multipartBody(boundary: boundary, mime: item.ref.mime, data: item.data)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let problem: AiOcrFailure.Problem
                switch http.statusCode {
                case 401, 403: problem = .auth
                case 402, 429: problem = .rateLimit
                case 400, 408, 413, 415, 422: problem = .rejected
                default: problem = .unknown
                }
                throw AiOcrFailure(problem: problem, mayHaveCharged: true)
            }
            guard data.count <= maxResponseBytes else { throw AiOcrFailure(problem: .limit, mayHaveCharged: true) }
            return try parse(data)
        } catch let f as AiOcrFailure {
            throw f
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AiOcrFailure(problem: .unknown, mayHaveCharged: true)
        }
    }

    static func parse(_ raw: Data) throws -> AiOcrResult {
        func fail(_ p: AiOcrFailure.Problem = .unknown) -> AiOcrFailure { AiOcrFailure(problem: p, mayHaveCharged: true) }
        guard let o = try? JSONSerialization.jsonObject(with: raw) as? [String: Any], o["error"] == nil,
              (o["object"] as? String) == "ocr.result", (o["purpose"] as? String) == "text_recognition",
              let id = o["id"] as? String, id.range(of: "^ocr-[A-Za-z0-9_-]{1,160}$", options: .regularExpression) != nil,
              let pages = o["pages"] as? [[String: Any]], let count = (o["page_count"] as? NSNumber)?.intValue,
              (1...1000).contains(count), count == pages.count,
              let usage = o["usage"] as? [String: Any],
              let input = (usage["input_tokens"] as? NSNumber)?.int64Value,
              let output = (usage["output_tokens"] as? NSNumber)?.int64Value,
              let total = (usage["total_tokens"] as? NSNumber)?.int64Value, total == input + output,
              input >= 0, output >= 0, input <= 1_000_000_000, output <= 1_000_000_000 else { throw fail() }
        var incomplete = false
        var text = ""
        for (index, page) in pages.enumerated() {
            guard (page["index"] as? NSNumber)?.intValue == index, let reason = page["finish_reason"] as? String,
                  ["stop", "length"].contains(reason), let pageText = page["text"] as? String else { throw fail() }
            if reason == "length" { incomplete = true }
            text += "[OCR page \(index + 1)\(reason == "length" ? " INCOMPLETE" : "")]\n\(pageText)\n\n"
        }
        do {
            _ = try AiAttachmentPolicy.validateText(Data(text.utf8), maxBytes: AiAttachmentPolicy.maxExtractedBytes)
        } catch let e as AiAttachmentError {
            throw fail(e.problem == .size ? .limit : .invalid)
        }
        return AiOcrResult(text: text, pages: pages.count, incomplete: incomplete, inputTokens: input, outputTokens: output)
    }

    /// Converts a finished OCR result into an OCR_TEXT attachment sized for the chat wire.
    static func makeTextAttachment(from original: AiAttachmentRef, result: AiOcrResult) -> PreparedAiAttachment {
        let data = Data(result.text.utf8)
        let base = String(AiAttachmentPolicy.safeName((original.name as NSString).deletingPathExtension).prefix(80))
        let name = base + ".ocr.txt"
        let ref = AiAttachmentRef(id: UUID().uuidString.lowercased(), name: name, mime: "text/plain", size: data.count, kind: .ocrText)
        return PreparedAiAttachment(ref: ref, data: data)
    }
}
