import XCTest
import UIKit
import ImageIO
@testable import OpenHOYI

final class AiAttachmentTests: XCTestCase {
    private func zip(_ names: [String]) -> Data {
        SimpleZipWriter.buildZip(entries: names.map { SimpleZipWriter.Entry(filename: $0, data: Data("<x/>".utf8)) })
    }

    func testTextValidation() throws {
        XCTAssertNoThrow(try AiAttachmentPolicy.validateText(Data("hello 咖啡\n".utf8)))
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data()))
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data("   \n".utf8)))
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data("a\u{202E}b".utf8)))            // bidi override
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data("a\u{0007}b".utf8)))            // control char
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data([0xFF, 0xFE, 0x41])))          // not UTF-8
        XCTAssertThrowsError(try AiAttachmentPolicy.validateText(Data(repeating: 0x61, count: AiAttachmentPolicy.maxTextBytes + 1)))
    }

    func testTextAttachmentLimits() throws {
        let a = try AiAttachmentProcessor.prepareText(rawData: Data("notes".utf8), filename: "../../etc/notes.TXT", ext: "txt")
        XCTAssertEqual(a.ref.name, "notes.txt")                                                        // path stripped, typed extension
        XCTAssertEqual(a.ref.kind, .text)
        XCTAssertThrowsError(try AiAttachmentProcessor.prepareText(rawData: Data("x".utf8), filename: "a.exe", ext: "exe"))
        let full = (0..<3).map { _ in AiAttachmentRef(id: UUID().uuidString.lowercased(), name: "a.txt", mime: "text/plain", size: 1, kind: .text) }
        XCTAssertThrowsError(try AiAttachmentProcessor.prepareText(rawData: Data("x".utf8), filename: "a.txt", ext: "txt", existing: full)) {
            XCTAssertEqual($0 as? AiAttachmentError, AiAttachmentError(problem: .count))
        }
    }

    func testPdfDocxPptxContainerValidationAndLegacyRejection() throws {
        XCTAssertNoThrow(try AiOfficeDocuments.validate(Data("%PDF-1.7\n...".utf8), mime: AiAttachmentPolicy.pdfMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(Data("%PDX-1.7\n".utf8), mime: AiAttachmentPolicy.pdfMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(Data("%PDF-3.0\n".utf8), mime: AiAttachmentPolicy.pdfMime))

        XCTAssertNoThrow(try AiOfficeDocuments.validate(zip(["[Content_Types].xml", "word/document.xml"]), mime: AiAttachmentPolicy.docxMime))
        XCTAssertNoThrow(try AiOfficeDocuments.validate(zip(["[Content_Types].xml", "ppt/presentation.xml"]), mime: AiAttachmentPolicy.pptxMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(zip(["[Content_Types].xml"]), mime: AiAttachmentPolicy.docxMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(zip(["[Content_Types].xml", "word/document.xml"]), mime: AiAttachmentPolicy.pptxMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(zip(["[Content_Types].xml", "word/document.xml", "ppt/presentation.xml"]), mime: AiAttachmentPolicy.docxMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(zip(["[Content_Types].xml", "word/document.xml", "../evil.xml"]), mime: AiAttachmentPolicy.docxMime))
        XCTAssertThrowsError(try AiOfficeDocuments.validate(Data("not a zip".utf8), mime: AiAttachmentPolicy.docxMime))

        // Legacy binary Office formats were never supported upstream and must not be converted.
        for ext in ["doc", "ppt"] {
            XCTAssertThrowsError(try AiAttachmentProcessor.prepareDocument(rawData: Data([1, 2, 3]), filename: "a.\(ext)", ext: ext)) {
                XCTAssertEqual($0 as? AiAttachmentError, AiAttachmentError(problem: .document))
            }
        }
        let ok = try AiAttachmentProcessor.prepareDocument(rawData: zip(["[Content_Types].xml", "word/document.xml"]), filename: "Plan.docx", ext: "docx")
        XCTAssertEqual(ok.ref.kind, .document)
        XCTAssertEqual(ok.ref.mime, AiAttachmentPolicy.docxMime)
    }

    func testImageIsReRenderedWithinLimitsAndMetadataFree() throws {
        let size = CGSize(width: 4200, height: 2800)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            for i in 0..<60 {
                UIColor(hue: CGFloat(i) / 60, saturation: 1, brightness: 1, alpha: 1).setFill()
                ctx.fill(CGRect(x: CGFloat(i) * 70, y: 0, width: 70, height: size.height))
            }
        }
        let prepared = try AiAttachmentProcessor.prepareImage(rawData: image.pngData()!, filename: "shot.png")
        XCTAssertEqual(prepared.ref.kind, .image)
        XCTAssertEqual(prepared.ref.mime, "image/jpeg")
        XCTAssertEqual(prepared.ref.name, "shot.jpg")
        XCTAssertLessThanOrEqual(prepared.data.count, AiAttachmentPolicy.maxImageBytes)
        XCTAssertTrue(AiAttachmentPolicy.imageSignature(prepared.data, mime: "image/jpeg"))
        let out = UIImage(data: prepared.data)!
        XCTAssertLessThanOrEqual(max(out.size.width, out.size.height) * out.scale, AiAttachmentPolicy.maxEdge)
        let src = CGImageSourceCreateWithData(prepared.data as CFData, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        XCTAssertNil(props?[kCGImagePropertyGPSDictionary])
        XCTAssertThrowsError(try AiAttachmentProcessor.prepareImage(rawData: Data([1, 2, 3, 4]), filename: "x.png"))
    }

    func testVaultRoundTripAndTamperDetection() throws {
        let item = try AiAttachmentProcessor.prepareText(rawData: Data("secret recipe".utf8), filename: "r.txt", ext: "txt")
        let vault = AiAttachmentVault.shared
        try vault.save(item)
        XCTAssertEqual(try vault.load(item.ref), item.data)
        var wrongSize = item.ref
        wrongSize.size += 1
        XCTAssertThrowsError(try vault.load(wrongSize))
        var sealed = try vault.seal(Data("payload".utf8), context: "session")
        XCTAssertEqual(try vault.open(sealed, context: "session"), Data("payload".utf8))
        XCTAssertThrowsError(try vault.open(sealed, context: "attachment"))   // context is authenticated
        sealed[sealed.count - 1] ^= 0xFF
        XCTAssertThrowsError(try vault.open(sealed, context: "session"))
        vault.remove(ids: [item.id])
        XCTAssertThrowsError(try vault.load(item.ref))
    }

    func testOcrResultParsing() throws {
        func json(pageCount: Int = 1, reason: String = "stop", total: Int = 15) -> Data {
            let o: [String: Any] = ["object": "ocr.result", "purpose": "text_recognition", "id": "ocr-abc123", "created": 1,
                                    "page_count": pageCount, "pages": [["index": 0, "finish_reason": reason, "text": "拿铁 recipe 18g"]],
                                    "usage": ["input_tokens": 10, "output_tokens": 5, "total_tokens": total]]
            return try! JSONSerialization.data(withJSONObject: o)
        }
        let r = try AiDocumentOcr.parse(json())
        XCTAssertEqual(r.pages, 1)
        XCTAssertFalse(r.incomplete)
        XCTAssertTrue(r.text.contains("[OCR page 1]"))
        XCTAssertTrue(try AiDocumentOcr.parse(json(reason: "length")).incomplete)
        XCTAssertThrowsError(try AiDocumentOcr.parse(json(pageCount: 2)))
        XCTAssertThrowsError(try AiDocumentOcr.parse(json(total: 99)))
        XCTAssertThrowsError(try AiDocumentOcr.parse(Data("{\"error\":{}}".utf8)))
        let att = AiDocumentOcr.makeTextAttachment(from: AiAttachmentRef(id: UUID().uuidString.lowercased(), name: "plan.pdf", mime: AiAttachmentPolicy.pdfMime, size: 10, kind: .document), result: r)
        XCTAssertEqual(att.ref.kind, .ocrText)
        XCTAssertEqual(att.ref.name, "plan.ocr.txt")
    }

    func testOcrMultipartBodyIsTextRecognitionOnly() {
        let body = String(data: AiDocumentOcr.multipartBody(boundary: "B", mime: AiAttachmentPolicy.pdfMime, data: Data("%PDF-1.4".utf8)), encoding: .utf8)!
        XCTAssertTrue(body.contains("name=\"purpose\"\r\n\r\ntext_recognition"))
        XCTAssertTrue(body.contains("filename=\"document.pdf\""))
        XCTAssertFalse(body.contains("expire"))   // no Files API expiry fields
    }
}

final class AiPolicyAndProposalTests: XCTestCase {
    func testWebSearchUrlSafetyAndResultShaping() {
        XCTAssertTrue(AiWebSearch.safeUrl("https://www.example-roaster.com/beans?x=1"))
        for bad in ["http://127.0.0.1/a", "https://localhost/a", "https://10.0.0.1/", "https://user:pw@site.com/", "https://site.com:8443/", "ftp://site.com/", "https://printer.local/", "https://single/"] {
            XCTAssertFalse(AiWebSearch.safeUrl(bad), bad)
        }
        let raw = try! JSONSerialization.data(withJSONObject: ["results": [["title": "T", "url": "https://a.coffee/x", "summary": "S"], ["title": "bad", "url": "https://10.1.1.1/"]]])
        let out = AiWebSearch.results(raw: raw)
        XCTAssertTrue(out.contains("\"untrusted_web_data\":true"))
        XCTAssertTrue(out.contains("https://a.coffee/x"))
        XCTAssertFalse(out.contains("10.1.1.1"))
        XCTAssertEqual(AiWebSearch.outcome(raw: raw), .nonempty)
        XCTAssertTrue(AiWebSearch.results(raw: Data("{\"results\":[]}".utf8)).contains("\"status\":\"empty\""))
        XCTAssertTrue(AiWebSearch.results(raw: Data("nope".utf8)).contains("unavailable"))
        XCTAssertNil(AiWebSearch.requestBody(""))
        XCTAssertNil(AiWebSearch.requestBody(String(repeating: "a", count: 129)))
        XCTAssertNotNil(AiWebSearch.requestBody("ethiopia guji natural"))
    }

    func testModelAndConsentPolicy() {
        XCTAssertTrue(AiModelPolicy.accepts(model: AiModelPolicy.flash, hasImages: true))
        XCTAssertFalse(AiModelPolicy.accepts(model: AiModelPolicy.pro, hasImages: true))
        XCTAssertTrue(AiModelPolicy.accepts(model: AiModelPolicy.pro, hasImages: false))
        XCTAssertEqual(AiModelPolicy.normalized("deepseek-chat"), AiModelPolicy.flash)
        XCTAssertFalse(AiConsentPolicy.accepts(1))
        XCTAssertTrue(AiConsentPolicy.accepts(2))
        var s = DeepSeekSettings()
        XCTAssertFalse(s.userConsented)
        s.userConsented = true
        XCTAssertEqual(s.consentVersion, 2)
        let legacy = Data("{\"model\":\"deepseek-chat\",\"userConsented\":true,\"apiKey\":\"sk-secret\"}".utf8)
        let decoded = try! JSONDecoder().decode(DeepSeekSettings.self, from: legacy)
        XCTAssertFalse(decoded.userConsented)        // legacy boolean consent is not accepted
        XCTAssertEqual(decoded.apiKey, "")           // key never decoded from JSON
        XCTAssertFalse(String(data: try! JSONEncoder().encode(s), encoding: .utf8)!.contains("apiKey"))
    }

    func testScreenshotTranscriptionIsExactAndBoundToTrustedImage() throws {
        let image = UUID().uuidString.lowercased()
        func t(target: Any = 9.5, mode: String = "pressure", logic: String = "follow", source: String? = nil, unit: String = "bar") -> [String: Any] {
            ["sourceAttachmentId": source ?? image, "name": "Shot", "mode": mode, "logic": logic, "firstStageUnit": "bar",
             "temperatureC": 93, "totalWaterMl": 60, "targetWeightG": 36, "compensationG": -1.5, "preinfusionSeconds": 4,
             "firstDurationSeconds": 8, "stages": [["target": target, "unit": unit, "waterMl": 20], ["target": 6, "unit": "bar", "waterMl": 40]]]
        }
        let doc = try AiScreenshotProposal.convert(t(), trustedImageIds: [image])
        let curve = try AiCurveProposals.decodeForTests(doc)
        XCTAssertEqual(curve.temperatureC, 93)
        XCTAssertEqual(Array(curve.targets.prefix(2)), [95, 60])
        XCTAssertEqual(curve.weightTenthsGram, 360)
        XCTAssertEqual(curve.weightCompensationTenthsGram, -15)
        XCTAssertTrue(curve.pressureLogic)
        XCTAssertFalse(curve.variableFlowLogic)
        XCTAssertThrowsError(try AiScreenshotProposal.convert(t(source: UUID().uuidString.lowercased()), trustedImageIds: [image]))   // not the app-provided image
        XCTAssertThrowsError(try AiScreenshotProposal.convert(t(target: 9.55), trustedImageIds: [image]))                             // would need rounding
        XCTAssertThrowsError(try AiScreenshotProposal.convert(t(logic: "ls"), trustedImageIds: [image]))                              // logic contradicts mode
        XCTAssertThrowsError(try AiScreenshotProposal.convert(t(unit: "ml_per_second"), trustedImageIds: [image]))
        var missing = t()
        missing.removeValue(forKey: "stages")
        XCTAssertThrowsError(try AiScreenshotProposal.convert(missing, trustedImageIds: [image]))
        XCTAssertTrue(AiScreenshotProposal.hasDuplicateKeys("{\"a\":1,\"b\":{\"c\":1},\"a\":2}"))
        XCTAssertFalse(AiScreenshotProposal.hasDuplicateKeys("{\"a\":{\"c\":1},\"b\":{\"c\":1}}"))
    }

    func testOrdinaryProposalSchemaIsStrict() throws {
        let doc: [String: Any] = ["schema": 3, "kind": "openhoyi.local-curve", "name": "AI Draft", "temperatureC": 92, "targetHundredthsGram": 3600,
                                  "controlMode": "pressure", "totalWaterLimitMl": 60,
                                  "stages": [["target": 90, "waterTenthsMl": 200], ["target": 60, "waterTenthsMl": 400]],
                                  "configuration": ["pressureLogic": false, "variableFlowLogic": false, "firstSegmentFlowMode": false, "preinfusionSeconds": 3,
                                                    "firstDurationSeconds": 5, "compensationHundredthsGram": 0,
                                                    "inactiveStages": [["target": 0, "waterTenthsMl": 0], ["target": 0, "waterTenthsMl": 0]]]]
        func raw(_ root: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: root), encoding: .utf8)! }
        let make: (String) throws -> HoyiCurve = {
            try AiCurveProposals.make(arguments: $0, trustedImageIds: [], existingCustomIds: [], factoryIds: ["factory-v3-001"], factoryTemplate: { _ in nil })
        }
        XCTAssertEqual(try make(raw(["operation": "create", "curve": doc])).name, "AI Draft")
        XCTAssertThrowsError(try make(raw(["operation": "create", "curve": doc, "extra": 1])))
        var withId = doc
        withId["id"] = "draft-" + UUID().uuidString.lowercased()
        XCTAssertThrowsError(try make(raw(["operation": "create", "curve": withId])))
        XCTAssertThrowsError(try make(raw(["operation": "replace", "curve": doc, "targetId": "draft-" + UUID().uuidString.lowercased()])))   // not an existing local curve
        XCTAssertThrowsError(try make(raw(["operation": "copy_from_factory", "curve": doc, "sourceId": "factory-v3-001"])))                   // template unavailable
        var hot = doc
        hot["temperatureC"] = 140
        XCTAssertThrowsError(try make(raw(["operation": "create", "curve": hot])))
        XCTAssertThrowsError(try make(raw(["operation": "delete", "curve": doc])))
    }

    func testProtocolHistoryValidation() throws {
        var h = AiProtocolHistory.empty()
        h.messages = [["role": "user", "content": "hi"], ["role": "assistant", "content": "", "tool_calls": [["id": "c1", "type": "function", "function": ["name": "curves", "arguments": "{}"]]]],
                      ["role": "tool", "tool_call_id": "c1", "content": "{}"], ["role": "assistant", "content": "done"]]
        XCTAssertNoThrow(try h.validate())
        h.messages = [["role": "user", "content": "hi"], ["role": "tool", "tool_call_id": "orphan", "content": "{}"]]
        XCTAssertThrowsError(try h.validate())
        h.messages = [["role": "assistant", "content": "", "tool_calls": [["id": "c1", "type": "function", "function": ["name": "curves", "arguments": "{}"]]]]]
        XCTAssertThrowsError(try h.validate())   // unanswered tool call
        let json = try JSONEncoder().encode(AiProtocolHistory.empty())
        XCTAssertEqual(try JSONDecoder().decode(AiProtocolHistory.self, from: json), AiProtocolHistory.empty())
    }

    func testUsageLedgerCountsOnlyReportedUsage() {
        let ledger = AiUsageLedger()
        let a = ledger.begin(kind: .chat, model: AiModelPolicy.flash)
        ledger.finish(a, reported: AiReportedUsage(model: "deepseek-flash", input: 100, output: 20, cacheHit: 40, cacheMiss: 60))
        let b = ledger.begin(kind: .chat, model: AiModelPolicy.flash)
        ledger.finish(b, reported: nil)                                    // interrupted: stays unknown
        let s = ledger.begin(kind: .search)
        ledger.finish(s, search: .nonempty)
        let snap = ledger.snapshot
        XCTAssertEqual(snap.requests, 2)
        XCTAssertEqual(snap.unknownChat, 1)
        XCTAssertEqual(snap.models.first?.input, 100)
        XCTAssertEqual(snap.models.first?.cacheHit, 40)
        XCTAssertEqual(snap.searches, 1)
        XCTAssertEqual(snap.searchNonempty, 1)
        XCTAssertNotNil(AiReportedUsage.parse(usage: ["prompt_tokens": 1, "completion_tokens": 2, "total_tokens": 3], model: "x"))
        XCTAssertNil(AiReportedUsage.parse(usage: ["prompt_tokens": 1, "completion_tokens": 2, "total_tokens": 9], model: "x"))
    }
}

extension AiCurveProposals {
    static func decodeForTests(_ doc: [String: Any]) throws -> HoyiCurve { try decode(doc) }
}
