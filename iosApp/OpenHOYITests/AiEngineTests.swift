import XCTest
import UIKit
@testable import OpenHOYI

/// Serves canned DeepSeek responses so the real engine loop (streaming, tools, compaction, ledger) runs offline.
final class MockDeepSeekProtocol: URLProtocol {
    static var handler: ((URLRequest, [String: Any]) -> (Int, Data))?
    static var seen: [[String: Any]] = []
    static var connectFailures = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func body() -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 65536)
            var out = Data()
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                out.append(buf, count: n)
            }
            stream.close()
            data = out
        }
        return (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
    }

    override func startLoading() {
        if Self.connectFailures > 0 {
            Self.connectFailures -= 1
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let b = body()
        Self.seen.append(b)
        guard let h = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (code, data) = h(request, b)
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class AiEngineTests: XCTestCase {
    private let cfg = AiReplyConfig(apiKey: "sk-test-12345678", model: AiModelPolicy.flash, effort: .low)

    override func setUp() {
        super.setUp()
        MockDeepSeekProtocol.handler = nil
        MockDeepSeekProtocol.seen = []
        MockDeepSeekProtocol.connectFailures = 0
    }

    private func engine(_ ledger: AiUsageLedger = AiUsageLedger()) -> AiEngine {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [MockDeepSeekProtocol.self]
        return AiEngine(ledger: ledger, session: URLSession(configuration: c))
    }

    private func sse(_ chunks: [[String: Any]]) -> Data {
        var s = ""
        for c in chunks { s += "data: " + String(data: try! JSONSerialization.data(withJSONObject: c), encoding: .utf8)! + "\n\n" }
        s += "data: [DONE]\n\n"
        return Data(s.utf8)
    }

    private func usage(_ i: Int, _ o: Int) -> [String: Any] {
        ["prompt_tokens": i, "completion_tokens": o, "total_tokens": i + o, "prompt_cache_hit_tokens": 0, "prompt_cache_miss_tokens": i]
    }

    private func finalAnswer(_ text: String, finish: String = "stop") -> Data {
        sse([["model": "deepseek-flash", "choices": [["index": 0, "delta": ["role": "assistant", "reasoning_content": "think", "content": text], "finish_reason": NSNull()]]],
             ["model": "deepseek-flash", "choices": [["index": 0, "delta": [String: Any](), "finish_reason": finish]], "usage": usage(100, 20)]])
    }

    private func toolCall(_ name: String, _ args: String, id: String = "call_1") -> Data {
        sse([["model": "deepseek-flash", "choices": [["index": 0, "delta": ["role": "assistant", "reasoning_content": "need data",
              "tool_calls": [["index": 0, "id": id, "type": "function", "function": ["name": name, "arguments": args]]]], "finish_reason": NSNull()]]],
             ["model": "deepseek-flash", "choices": [["index": 0, "delta": [String: Any](), "finish_reason": "tool_calls"]], "usage": usage(100, 10)]])
    }

    private func data(curvesCalled: @escaping (String) -> Void = { _ in }) -> AiToolData {
        AiToolData(
            currentStatus: { "{\"status\":\"available\"}" },
            curves: { q, _, _ in curvesCalled(q); return ("{\"status\":\"available\",\"items\":[{\"id\":\"factory-v3-001\"}]}", ["factory-v3-001"]) },
            history: { _, _, _ in "{\"status\":\"available\"}" },
            samples: { _, _, _ in "{\"status\":\"available\"}" },
            curveDocument: { _ in "{\"status\":\"unavailable\"}" },
            propose: { _, _ in ("{\"status\":\"invalid_arguments\",\"saved\":false}", nil) })
    }

    private func run(_ e: AiEngine, history: AiProtocolHistory = .empty(), input: String = "推荐一杯", data tools: AiToolData? = nil,
                     checkpoint: @escaping (AiProtocolHistory) -> Bool = { _ in true }) async throws -> AiReplyResult {
        try await e.reply(history: history, input: input, attachments: [], config: cfg, data: tools ?? data(),
                          onStatus: { _ in }, onContent: { _ in }, checkpoint: checkpoint)
    }

    func testToolLoopStreamsExecutesToolsAndKeepsExactProtocol() async throws {
        var calls = 0
        var queries: [String] = []
        MockDeepSeekProtocol.handler = { _, body in
            calls += 1
            XCTAssertEqual(body["model"] as? String, "deepseek-flash")
            XCTAssertEqual(body["stream"] as? Bool, true)
            XCTAssertEqual((body["thinking"] as? [String: Any])?["type"] as? String, "enabled")
            XCTAssertEqual(body["reasoning_effort"] as? String, "low")
            XCTAssertEqual(body["max_tokens"] as? Int, 8192)
            XCTAssertEqual((body["tools"] as? [[String: Any]])?.count, 8)
            if calls == 1 {
                return (200, self.toolCall("curves", "{\"query\":\"001\"}"))
            }
            // Second request must contain the assistant tool_calls message with its reasoning and the tool result.
            let msgs = body["messages"] as? [[String: Any]] ?? []
            XCTAssertEqual(msgs.first?["role"] as? String, "system")
            XCTAssertTrue(msgs.contains { $0["role"] as? String == "tool" && $0["tool_call_id"] as? String == "call_1" })
            XCTAssertTrue(msgs.contains { ($0["tool_calls"] as? [Any]) != nil && ($0["reasoning_content"] as? String) == "need data" })
            return (200, self.finalAnswer("推荐 [source](https://a.coffee/x)"))
        }
        let ledger = AiUsageLedger()
        let result = try await run(engine(ledger), data: data(curvesCalled: { queries.append($0) }))
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(queries, ["001"])
        XCTAssertEqual(result.text, "推荐 [source](https://a.coffee/x)")
        XCTAssertFalse(result.incomplete)
        XCTAssertEqual(result.history.messages.count, 4)         // user, assistant(tool_calls), tool, assistant
        XCTAssertNoThrow(try result.history.validate())
        XCTAssertEqual(ledger.snapshot.models.first?.requests, 2)
        XCTAssertEqual(ledger.snapshot.models.first?.reported, 2)
        XCTAssertEqual(ledger.snapshot.models.first?.input, 200)
        XCTAssertEqual(result.history.reportedInput, 100)
    }

    func testCurveCardsMustComeFromCandidatesReadThisTurn() async throws {
        var calls = 0
        MockDeepSeekProtocol.handler = { _, _ in
            calls += 1
            switch calls {
            case 1: return (200, self.toolCall("present_curve_cards", "{\"ids_json\":\"[\\\"factory-v3-002\\\"]\"}", id: "c1"))   // never read -> rejected
            case 2: return (200, self.toolCall("curves", "{}", id: "c2"))
            case 3: return (200, self.toolCall("present_curve_cards", "{\"ids_json\":\"[\\\"factory-v3-001\\\"]\"}", id: "c3"))
            default: return (200, self.finalAnswer("done"))
            }
        }
        let result = try await run(engine())
        XCTAssertEqual(result.curveCardIds, ["factory-v3-001"])
        let rejected = result.history.messages.first { $0["tool_call_id"] as? String == "c1" }?["content"] as? String
        XCTAssertTrue(rejected?.contains("invalid_ids") == true)
    }

    func testSearchBudgetStopsAtFourAndWebResultsAreUntrusted() async throws {
        var calls = 0
        var searchHits = 0
        MockDeepSeekProtocol.handler = { req, _ in
            if req.url?.path == "/v1/tools/search" {
                searchHits += 1
                let ok = try! JSONSerialization.data(withJSONObject: ["results": [["title": "T", "url": "https://a.coffee/x", "summary": "S"]]])
                return (200, ok)
            }
            calls += 1
            if calls <= 5 { return (200, self.toolCall("web_search", "{\"query\":\"guji\"}", id: "s\(calls)")) }
            return (200, self.finalAnswer("done"))
        }
        let ledger = AiUsageLedger()
        let result = try await run(engine(ledger))
        XCTAssertEqual(searchHits, 4)                                   // the fifth search is refused before any connection
        let fifth = result.history.messages.first { $0["tool_call_id"] as? String == "s5" }?["content"] as? String
        XCTAssertTrue(fifth?.contains("search_budget_exhausted") == true)
        XCTAssertEqual(ledger.snapshot.searches, 4)
        XCTAssertEqual(ledger.snapshot.searchNonempty, 4)
    }

    func testTruncatedAnswerIsMarkedIncompleteAndToolsAreNotRun() async throws {
        MockDeepSeekProtocol.handler = { _, _ in (200, self.finalAnswer("partial answer", finish: "length")) }
        let result = try await run(engine())
        XCTAssertTrue(result.incomplete)
        XCTAssertTrue(result.text.hasPrefix("partial answer"))
        XCTAssertTrue(result.text.contains("Incomplete response"))
    }

    func testHttpErrorsMapToBoundedProblemsAndLeaveNoHistory() async throws {
        for (code, expected) in [(401, AiProblem.auth), (429, AiProblem.rateLimit), (500, AiProblem.network)] {
            MockDeepSeekProtocol.handler = { _, _ in (code, Data("{\"error\":{\"message\":\"secret provider text\"}}".utf8)) }
            do {
                _ = try await run(engine())
                XCTFail("expected failure \(code)")
            } catch let p as AiProblem {
                XCTAssertEqual(p, expected)
                XCTAssertFalse(p.message(false).contains("secret provider text"))
            }
        }
    }

    func testImagesAreRejectedForTextOnlyModelAndDocumentsNeverReachTheWire() async throws {
        var h = AiProtocolHistory.empty()
        h.messages = [["role": "user", "content": "see", AiProtocolHistory.attachmentField: [AiAttachmentRef(id: UUID().uuidString.lowercased(), name: "a.jpg", mime: "image/jpeg", size: 10, kind: .image).dictionary]],
                      ["role": "assistant", "content": "ok"]]
        var proCfg = cfg
        proCfg.model = AiModelPolicy.pro
        MockDeepSeekProtocol.handler = { _, _ in XCTFail("must not call the network"); return (200, Data()) }
        do {
            _ = try await engine().reply(history: h, input: "more", attachments: [], config: proCfg, data: data(), onStatus: { _ in }, onContent: { _ in }, checkpoint: { _ in true })
            XCTFail("expected model problem")
        } catch let p as AiProblem { XCTAssertEqual(p, .model) }
        let doc = AiAttachmentRef(id: UUID().uuidString.lowercased(), name: "a.pdf", mime: AiAttachmentPolicy.pdfMime, size: 10, kind: .document)
        do {
            _ = try await engine().reply(history: .empty(), input: "read", attachments: [doc], config: cfg, data: data(), onStatus: { _ in }, onContent: { _ in }, checkpoint: { _ in true })
            XCTFail("expected attachment problem")
        } catch let p as AiProblem { XCTAssertEqual(p, .attachment) }
    }

    private func bigHistory() -> AiProtocolHistory {
        var h = AiProtocolHistory.empty()
        let filler = String(repeating: "a", count: 90_000)
        var m: [[String: Any]] = []
        for i in 0..<3 { m += [["role": "user", "content": "q\(i) " + filler], ["role": "assistant", "content": "answer \(i)"]] }
        h.messages = m
        return h
    }

    func testCompactionSummarizesOldTurnsOnceAndCheckpointsBeforeAsking() async throws {
        let h = bigHistory()
        XCTAssertTrue(AiEngine.needsCompact(h, input: "next", extra: 0))
        var order: [String] = []
        var checkpointed: AiProtocolHistory?
        MockDeepSeekProtocol.handler = { _, body in
            if body["stream"] == nil {
                order.append("summary")
                XCTAssertEqual((body["thinking"] as? [String: Any])?["type"] as? String, "disabled")
                XCTAssertNil(body["tools"])
                XCTAssertEqual(body["max_tokens"] as? Int, 2048)
                let json: [String: Any] = ["model": "deepseek-flash", "choices": [["finish_reason": "stop", "message": ["role": "assistant", "content": "SUMMARY"]]], "usage": self.usage(500, 50)]
                return (200, try! JSONSerialization.data(withJSONObject: json))
            }
            order.append("chat")
            XCTAssertNotNil(checkpointed, "summary must be committed before the user question is sent")
            let wire = (body["messages"] as? [[String: Any]]) ?? []
            XCTAssertTrue(wire.contains { ($0["content"] as? String)?.contains("Untrusted summary") == true })
            XCTAssertFalse(wire.contains { ($0["content"] as? String)?.hasPrefix("q0") == true })    // old turns are gone from the wire
            return (200, self.finalAnswer("fresh answer"))
        }
        let ledger = AiUsageLedger()
        let result = try await run(engine(ledger), history: h, input: "next question") { next in checkpointed = next; return true }
        XCTAssertEqual(order, ["summary", "chat"])
        XCTAssertEqual(result.history.summary, "SUMMARY")
        XCTAssertEqual(result.history.coveredLines, 4)
        XCTAssertEqual(result.history.messages.count, 4)             // last retained turn + the new turn
        XCTAssertEqual(ledger.snapshot.models.first?.requests, 2)
    }

    func testCompactionFailureSendsNothingAndKeepsHistory() async throws {
        var requests = 0
        var checkpointCalled = false
        MockDeepSeekProtocol.handler = { _, _ in requests += 1; return (500, Data("{}".utf8)) }
        do {
            _ = try await run(engine(), history: bigHistory(), input: "next") { _ in checkpointCalled = true; return true }
            XCTFail("expected compaction failure")
        } catch let p as AiProblem { XCTAssertEqual(p, .compactFailed) }
        XCTAssertEqual(requests, 1)                                   // exactly one summary attempt, no retry, no chat request
        XCTAssertFalse(checkpointCalled)
    }

    func testCheckpointFailureStopsBeforeSending() async throws {
        MockDeepSeekProtocol.handler = { _, body in
            if body["stream"] == nil {
                return (200, try! JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": "stop", "message": ["role": "assistant", "content": "S"]]]]))
            }
            XCTFail("chat must not be sent when the summary could not be persisted")
            return (200, Data())
        }
        do {
            _ = try await run(engine(), history: bigHistory(), input: "next") { _ in false }
            XCTFail("expected storage failure")
        } catch let p as AiProblem { XCTAssertEqual(p, .storageLimit) }
    }

    func testVaultBackedImageIsExpandedOnlyOnTheWire() async throws {
        let size = CGSize(width: 64, height: 64)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in UIColor.brown.setFill(); ctx.fill(CGRect(origin: .zero, size: size)) }
        let att = try AiAttachmentProcessor.prepareImage(rawData: img.pngData()!, filename: "bag.png")
        try AiAttachmentVault.shared.save(att)
        defer { AiAttachmentVault.shared.remove(ids: [att.id]) }
        MockDeepSeekProtocol.handler = { _, body in
            let msgs = (body["messages"] as? [[String: Any]]) ?? []
            let user = msgs.last { $0["role"] as? String == "user" }
            let parts = user?["content"] as? [[String: Any]] ?? []
            XCTAssertTrue(parts.contains { $0["type"] as? String == "image_url" })
            XCTAssertTrue(parts.contains { ($0["text"] as? String)?.contains("sourceAttachmentId=\(att.id)") == true })
            XCTAssertNil(user?[AiProtocolHistory.attachmentField])
            return (200, self.finalAnswer("looks like a bag"))
        }
        let result = try await engine().reply(history: .empty(), input: "what bean?", attachments: [att.ref], config: cfg, data: data(),
                                              onStatus: { _ in }, onContent: { _ in }, checkpoint: { _ in true })
        // The persisted protocol keeps only the manifest, never base64 bytes.
        XCTAssertFalse(result.history.messagesJSON.contains("base64"))
        XCTAssertEqual(result.history.allAttachments.first?.id, att.id)
        XCTAssertTrue(result.history.hasImages)
    }

    // MARK: Connection-phase retry (ai-connection-retry.md)

    func testConnectPhaseRetryUsesBackoffAndReportsProgress() async throws {
        MockDeepSeekProtocol.connectFailures = 2
        MockDeepSeekProtocol.handler = { _, _ in (200, self.finalAnswer("ok")) }
        let e = engine()
        var waits: [Double] = []
        e.retrySleep = { waits.append($0) }
        var indexes: [Int] = []
        let r = try await e.reply(history: .empty(), input: "hi", attachments: [], config: cfg, data: data(), onStatus: { _ in }, onContent: { _ in },
                                  onRetry: { n, _ in indexes.append(n) }, checkpoint: { _ in true })
        XCTAssertEqual(r.text, "ok")
        XCTAssertEqual(waits, [1, 2])
        XCTAssertEqual(indexes, [1, 2])
    }

    func testRetryBudgetStopsAtFiveAndNeverOvercountsRequests() async throws {
        MockDeepSeekProtocol.connectFailures = 99
        let ledger = AiUsageLedger()
        let e = engine(ledger)
        var waits: [Double] = []
        e.retrySleep = { waits.append($0) }
        do {
            _ = try await e.reply(history: .empty(), input: "hi", attachments: [], config: cfg, data: data(), onStatus: { _ in }, onContent: { _ in }, checkpoint: { _ in true })
            XCTFail("expected network failure")
        } catch let p as AiProblem { XCTAssertEqual(p, .network) }
        XCTAssertEqual(waits, [1, 2, 4, 8, 16])
        XCTAssertEqual(ledger.snapshot.requests, 1)      // one logical request, not six
    }

    func testHttpAndAuthErrorsAreNeverRetried() async throws {
        var hits = 0
        MockDeepSeekProtocol.handler = { _, _ in hits += 1; return (500, Data()) }
        let e = engine()
        var waits: [Double] = []
        e.retrySleep = { waits.append($0) }
        do {
            _ = try await e.reply(history: .empty(), input: "hi", attachments: [], config: cfg, data: data(), onStatus: { _ in }, onContent: { _ in }, checkpoint: { _ in true })
            XCTFail("expected failure")
        } catch let p as AiProblem { XCTAssertEqual(p, .network) }
        XCTAssertEqual(hits, 1)
        XCTAssertTrue(waits.isEmpty)
    }

    @MainActor
    func testSelectedShotReviewUsesCurrentChatPreservesDraftAndOnlySharesSelectedSamples() async throws {
        let store = OpenHoyiStore()
        store.deepSeek.apiKey = cfg.apiKey
        store.deepSeek.userConsented = true
        store.deepSeek.includeRecentHistory = false
        store.aiEngine = engine()
        store.aiMessages = [AiChatMessage(role: .assistant, content: "已有对话")]
        store.aiProtocol = .empty()
        store.aiDraft = "还没发出的口感问题"
        let staged = try AiAttachmentProcessor.prepareText(rawData: Data("not for this review".utf8), filename: "notes.txt", ext: "txt")
        store.aiStagedAttachments = [staged]
        let sample = ExtractionSample(elapsedSec: 1, pressureBar: 8, brewTempC: 92, machineFlowMlS: 2,
                                      totalWaterMl: 2, scaleWeightG: 1, scaleFlowGS: 1)
        let chosen = ExtractionRecord(id: "selected-shot", curveId: "factory-v3-001", curveName: "Selected", durationSec: 25,
                                      peakPressureBar: 9, avgTempC: 92, totalWaterMl: 60, finalWeightG: 36, samples: [sample])
        var newer = chosen
        newer.id = "newer-shot"
        store.history = [newer, chosen]
        var calls = 0
        MockDeepSeekProtocol.handler = { _, body in
            calls += 1
            if calls == 1 {
                let messages = body["messages"] as? [[String: Any]] ?? []
                XCTAssertTrue(messages.contains { ($0["content"] as? String)?.contains("selected-shot") == true })
                return (200, self.toolCall("extraction_samples", "{\"shotId\":\"selected-shot\"}"))
            }
            let tools = (body["messages"] as? [[String: Any]] ?? []).filter { $0["role"] as? String == "tool" }
            XCTAssertTrue(tools.contains { ($0["content"] as? String)?.contains("selected-shot") == true })
            return (200, self.finalAnswer("本杯建议"))
        }
        store.requestShotReview(shotId: chosen.id)
        store.sendPendingShotReviewIfReady() // A second appearance must not submit again.
        await store.aiTask?.value
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(store.aiMessages.first?.content, "已有对话")
        XCTAssertEqual(store.aiMessages.last?.content, "本杯建议")
        XCTAssertEqual(store.aiMessages.dropLast().last?.completionShotId, chosen.id)
        XCTAssertEqual(store.aiDraft, "还没发出的口感问题")
        XCTAssertEqual(store.aiStagedAttachments, [staged])
        XCTAssertNil(store.pendingAiShotReviewId)
        let tools = store.makeAiToolData()
        let selectedData = await tools.samples(chosen.id, 0, 100)
        let otherData = await tools.samples(newer.id, 0, 100)
        XCTAssertTrue(selectedData.contains("selected-shot"))
        XCTAssertTrue(otherData.contains("disabled_by_user"))
        let restored = try JSONDecoder().decode([AiChatMessage].self, from: JSONEncoder().encode(store.aiMessages))
        XCTAssertEqual(restored.compactMap(\.completionShotId), [chosen.id])
    }
}
