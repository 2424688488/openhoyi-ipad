import Foundation
import OpenHoyiCore

// MARK: - Screenshot transcription (AiHoyiScreenshotProposal.kt): display values only, App maps labels to schema 3

enum AiProposalError: Error { case invalid }

enum AiScreenshotProposal {
    static let schema = #"For HOYI screenshot transcription use exact outer keys {"operation":"transcribe_screenshot","transcription":{...}}, never raw create/replace/copy_from_factory or derived curve/schema/flags. transcription exact keys: sourceAttachmentId (the App-provided ID beside the actual outgoing image), name (visible string), mode ("pressure" for 变压 or "flow" for 变流), logic ("constant" 恒压, "follow" 跟随, "ls" 慢速/Ls, "hs" 快速/Hs), firstStageUnit ("bar" or "ml_per_second"), temperatureC, totalWaterMl (总流量), targetWeightG (总液重), compensationG (克重补偿, signed), preinfusionSeconds (闷蒸等待), firstDurationSeconds (seconds beside FIRST stage water, time limit), stages=[{target,unit:"bar" or "ml_per_second",waterMl}]. Numeric values are exactly displayed JSON numbers in °C, mL, g, seconds, bar or mL/s: DO NOT multiply units or compute internal flags. All keys required; use null for unreadable/unknown values and ask for those values before proposing. Null/unknown/incompatible mode or unit blocks creation. Keep 2–4 visible active stages in order. App maps labels deterministically to complete schema3 and zero inactive slots. Do not optimize, infer missing values/identities, interpret diagram lines as measured time/linear ramps, or silently round/clamp. Bean/package images use ordinary recommendation/create tools, not this transcription. "#

    /// Exact displayed decimal -> integer at `places` decimals; anything inexact is rejected, never rounded.
    static func scaled(_ v: Any?, _ places: Int) throws -> Int {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              let d = Decimal(string: n.stringValue) else { throw AiProposalError.invalid }
        var factor = Decimal(1)
        for _ in 0..<places { factor *= 10 }
        var product = d * factor
        var rounded = Decimal()
        NSDecimalRound(&rounded, &product, 0, .plain)
        guard rounded == product else { throw AiProposalError.invalid }
        let value = NSDecimalNumber(decimal: product)
        guard value.doubleValue.magnitude < 1_000_000_000 else { throw AiProposalError.invalid }
        return value.intValue
    }

    /// Detects duplicate member names in the same JSON object (JSONSerialization silently normalizes them).
    static func hasDuplicateKeys(_ raw: String) -> Bool {
        let chars = Array(raw.unicodeScalars)
        var scopes: [Set<String>] = []
        var i = 0
        func skipWS(_ p: Int) -> Int { var j = p; while j < chars.count, " \t\r\n".unicodeScalars.contains(chars[j]) { j += 1 }; return j }
        func readString(_ start: Int) -> (String, Int)? {
            var j = start + 1
            var out = String.UnicodeScalarView()
            while j < chars.count {
                let c = chars[j]
                if c == "\"" { return (String(out), j + 1) }
                if c == "\\" {
                    j += 1
                    guard j < chars.count else { return nil }
                    let e = chars[j]
                    switch e {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "r": out.append("\r")
                    case "u":
                        guard j + 4 < chars.count, let code = UInt32(String(String.UnicodeScalarView(chars[(j + 1)...(j + 4)])), radix: 16),
                              let sc = Unicode.Scalar(code) else { return nil }
                        out.append(sc); j += 4
                    default: out.append(e)
                    }
                } else { out.append(c) }
                j += 1
            }
            return nil
        }
        while i < chars.count {
            let c = chars[i]
            if c == "{" { scopes.append([]); i += 1 }
            else if c == "}" { _ = scopes.popLast(); i += 1 }
            else if c == "\"" {
                guard let (s, next) = readString(i) else { return true }
                i = next
                let colon = skipWS(i)
                if colon < chars.count, chars[colon] == ":", !scopes.isEmpty {
                    if !scopes[scopes.count - 1].insert(s).inserted { return true }
                }
            } else { i += 1 }
        }
        return false
    }

    static func convert(_ t: [String: Any], trustedImageIds: Set<String>) throws -> [String: Any] {
        let required: Set<String> = ["sourceAttachmentId", "name", "mode", "logic", "firstStageUnit", "temperatureC",
                                     "totalWaterMl", "targetWeightG", "compensationG", "preinfusionSeconds", "firstDurationSeconds", "stages"]
        guard Set(t.keys) == required else { throw AiProposalError.invalid }
        func text(_ o: [String: Any], _ k: String) throws -> String {
            guard let s = o[k] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AiProposalError.invalid }
            return s
        }
        guard trustedImageIds.contains(try text(t, "sourceAttachmentId")) else { throw AiProposalError.invalid }
        let flow: Bool
        switch try text(t, "mode") { case "pressure": flow = false; case "flow": flow = true; default: throw AiProposalError.invalid }
        let logic: Bool
        switch try text(t, "logic") {
        case "constant": guard !flow else { throw AiProposalError.invalid }; logic = false
        case "follow": guard !flow else { throw AiProposalError.invalid }; logic = true
        case "ls": guard flow else { throw AiProposalError.invalid }; logic = false
        case "hs": guard flow else { throw AiProposalError.invalid }; logic = true
        default: throw AiProposalError.invalid
        }
        let firstFlow: Bool
        switch try text(t, "firstStageUnit") {
        case "bar": firstFlow = false
        case "ml_per_second": guard flow else { throw AiProposalError.invalid }; firstFlow = true
        default: throw AiProposalError.invalid
        }
        guard let rawStages = t["stages"] as? [[String: Any]], (2...4).contains(rawStages.count) else { throw AiProposalError.invalid }
        var stages: [[String: Any]] = []
        for (i, s) in rawStages.enumerated() {
            guard Set(s.keys) == ["target", "unit", "waterMl"] else { throw AiProposalError.invalid }
            let expectedUnit = (flow && (i > 0 || firstFlow)) ? "ml_per_second" : "bar"
            guard try text(s, "unit") == expectedUnit else { throw AiProposalError.invalid }
            let water = try scaled(s["waterMl"], 1)
            guard water % 10 == 0 else { throw AiProposalError.invalid }
            stages.append(["target": try scaled(s["target"], 1), "waterTenthsMl": water])
        }
        let inactive: [[String: Any]] = (0..<(4 - stages.count)).map { _ in ["target": 0, "waterTenthsMl": 0] }
        let target = try scaled(t["targetWeightG"], 2)
        let comp = try scaled(t["compensationG"], 2)
        guard target % 10 == 0, comp % 10 == 0 else { throw AiProposalError.invalid }
        return [
            "schema": 3, "kind": "openhoyi.local-curve", "id": "draft-" + UUID().uuidString.lowercased(),
            "name": try text(t, "name"), "temperatureC": try scaled(t["temperatureC"], 0),
            "targetHundredthsGram": target, "controlMode": flow ? "flow" : "pressure",
            "totalWaterLimitMl": try scaled(t["totalWaterMl"], 0), "stages": stages,
            "configuration": [
                "pressureLogic": logic, "variableFlowLogic": flow, "firstSegmentFlowMode": firstFlow,
                "preinfusionSeconds": try scaled(t["preinfusionSeconds"], 0),
                "firstDurationSeconds": try scaled(t["firstDurationSeconds"], 0),
                "compensationHundredthsGram": comp, "inactiveStages": inactive
            ] as [String: Any]
        ]
    }
}

// MARK: - Proposal validation (AiCurveWriteCoordinator.kt): a proposal is data, never authority

enum AiCurveProposals {
    static let maxArgumentBytes = 8192

    static func unsafeName(_ s: String) -> Bool {
        s.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }

    /// Both scale modes must pass the same start policy that gates real extractions.
    static func executable(_ curve: HoyiCurve) -> Bool {
        [false, true].allSatisfy { scale in
            CustomCurveStartPolicy.shared.permits(p: curve.toStartParameters(slot: 7, scaleConnected: scale))
        }
    }

    static func decode(_ doc: [String: Any]) throws -> HoyiCurve {
        guard let data = try? JSONSerialization.data(withJSONObject: doc), let text = String(data: data, encoding: .utf8),
              let curve = try? LocalCurveExchangeCodec.parseDocumentJson(text) else { throw AiProposalError.invalid }
        guard !unsafeName(curve.name), executable(curve) else { throw AiProposalError.invalid }
        return curve
    }

    /// - Returns: validated draft; `existingCustomIds` guards replace targets and `factoryIds` guards copy sources.
    static func make(arguments raw: String, trustedImageIds: Set<String>, existingCustomIds: Set<String>, factoryIds: Set<String>,
                     factoryTemplate: (String) -> HoyiCurve?) throws -> HoyiCurve {
        guard raw.utf8.count <= maxArgumentBytes,
              let root = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any],
              let operation = root["operation"] as? String else { throw AiProposalError.invalid }
        let photo = operation == "transcribe_screenshot"
        if photo || raw.contains("transcribe_screenshot") { guard !AiScreenshotProposal.hasDuplicateKeys(raw) else { throw AiProposalError.invalid } }
        if photo {
            guard Set(root.keys) == ["operation", "transcription"], let t = root["transcription"] as? [String: Any] else { throw AiProposalError.invalid }
            return try decode(try AiScreenshotProposal.convert(t, trustedImageIds: trustedImageIds))
        }
        guard ["create", "replace", "copy_from_factory"].contains(operation) else { throw AiProposalError.invalid }
        var allowed: Set<String> = ["operation", "curve"]
        if operation == "replace" { allowed.insert("targetId") }
        if operation == "copy_from_factory" { allowed.insert("sourceId") }
        guard Set(root.keys) == allowed, var curve = root["curve"] as? [String: Any], curve["id"] == nil else { throw AiProposalError.invalid }
        var id = "draft-" + UUID().uuidString.lowercased()
        if operation == "replace" {
            guard let target = root["targetId"] as? String, target.hasPrefix("draft-"), existingCustomIds.contains(target) else { throw AiProposalError.invalid }
            id = target
        }
        if operation == "copy_from_factory" {
            guard let source = root["sourceId"] as? String,
                  source.range(of: "^factory-v3-(00[1-9]|0[1-9][0-9]|100)$", options: .regularExpression) != nil,
                  factoryIds.contains(source), factoryTemplate(source) != nil else { throw AiProposalError.invalid }
        }
        curve["id"] = id
        return try decode(curve)
    }
}

func aiOpt(_ condition: Bool, _ value: Any) -> Any { condition ? value : NSNull() }

// MARK: - Read-only tool data for the model (AiReadOnlyData.kt): no controller, no mutable store

@MainActor
extension OpenHoyiStore {
    private static func jsonString(_ obj: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]), let s = String(data: d, encoding: .utf8) else {
            return "{\"status\":\"unavailable\"}"
        }
        return s.count <= 6000 ? s : "{\"status\":\"unavailable\"}"
    }

    private func recipeJSON(_ c: HoyiCurve) -> [String: Any] {
        let n = min(max(c.segmentCount, 1), 4)
        let isFactory = c.isFactory
        let stages: [[String: Any]] = (0..<n).map { i in
            let flow = c.variableFlowLogic && (i > 0 || (!isFactory && c.firstSegmentFlowMode))
            var s: [String: Any] = ["index": i + 1, "controlMode": flow ? "flow" : "pressure", "waterMl": Double(c.segmentFlowMl[i])]
            s[flow ? "targetMlPerSecond" : "targetBar"] = Double(c.targets[i]) / 10.0
            return s
        }
        let modes = Set(stages.compactMap { $0["controlMode"] as? String })
        return [
            "valueKind": "recipe_settings_not_live_readings",
            "controlMode": modes.count > 1 ? "mixed" : (modes.first ?? "unknown"),
            "totalWaterLimitMl": c.flowMl, "waterLimitSource": "configured",
            "configuration": [
                "pressureLogic": c.pressureLogic, "variableFlowLogic": c.variableFlowLogic,
                "firstSegmentFlowMode": isFactory ? false : c.firstSegmentFlowMode,
                "preinfusionSeconds": c.preinfusionSeconds, "firstDurationSeconds": c.firstDurationSeconds,
                "weightCompensationGrams": Double(c.weightCompensationTenthsGram) / 10.0
            ] as [String: Any],
            "stages": stages
        ]
    }

    func aiCurvesJSON(query: String, offset: Int, limit: Int) -> (json: String, ids: [String]) {
        let rows = (customCurves + factoryCurves).filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query)
        }
        var selected = Array(rows.dropFirst(offset).prefix(limit))
        func build(_ items: [HoyiCurve]) -> String {
            let end = offset + items.count
            let more = end < rows.count
            let list: [[String: Any]] = items.map { c in
                ["id": String(c.id.prefix(80)), "name": String(c.name.prefix(100)), "origin": c.isFactory ? "factory" : "local",
                 "temperatureC": c.temperatureC, "targetWeightGrams": aiOpt(c.weightTenthsGram > 0, Double(c.weightTenthsGram) / 10.0),
                 "stageCount": min(max(c.segmentCount, 1), 4), "recipe": recipeJSON(c)] as [String: Any]
            }
            return Self.jsonString(["status": "available", "capturedAtEpochMs": Int(Date().timeIntervalSince1970 * 1000), "items": list,
                                    "offset": offset, "total": rows.count, "truncated": more,
                                    "nextOffset": aiOpt(more && !items.isEmpty && end <= 500, end), "dataOnly": true])
        }
        var json = build(selected)
        while json == "{\"status\":\"unavailable\"}" && !selected.isEmpty { selected.removeLast(); json = build(selected) }
        return (json, selected.map(\.id))
    }

    func aiHistoryJSON(curveId: String?, offset: Int, limit: Int) -> String {
        let rows = history.filter { curveId == nil || $0.curveId == curveId }
        var items = Array(rows.dropFirst(offset).prefix(limit))
        func build(_ items: [ExtractionRecord]) -> String {
            let end = offset + items.count
            let more = end < rows.count
            let list: [[String: Any]] = items.map { s in
                ["shotId": s.id, "startedAtEpochMs": Int(s.createdAt.timeIntervalSince1970 * 1000),
                 "status": s.outcomeUnknown ? "UNKNOWN" : "COMPLETED", "curveId": String(s.curveId.prefix(80)),
                 "observedDurationSeconds": aiOpt(!s.outcomeUnknown, s.durationSec),
                 "preInterruptionMachineElapsedSeconds": aiOpt(s.outcomeUnknown, s.durationSec),
                 "machineTimingInterrupted": s.outcomeUnknown, "finalWeightGrams": s.finalWeightG] as [String: Any]
            }
            return Self.jsonString(["status": "available", "capturedAtEpochMs": Int(Date().timeIntervalSince1970 * 1000), "items": list,
                                    "offset": offset, "total": rows.count, "truncated": more,
                                    "nextOffset": aiOpt(more && !items.isEmpty && end <= 500, end), "dataOnly": true])
        }
        var json = build(items)
        while json == "{\"status\":\"unavailable\"}" && !items.isEmpty { items.removeLast(); json = build(items) }
        return json
    }

    func aiSamplesJSON(shotId: String, offset: Int, limit: Int) -> String {
        guard let shot = history.first(where: { $0.id == shotId }) else { return "{\"status\":\"not_found\",\"dataOnly\":true}" }
        guard !shot.samples.isEmpty else { return "{\"status\":\"samples_unavailable\",\"dataOnly\":true}" }
        var page = Array(shot.samples.dropFirst(offset).prefix(limit))
        func build(_ items: [ExtractionSample]) -> String {
            let end = offset + items.count
            let more = end < shot.samples.count
            let list: [[String: Any]] = items.map { p in
                ["elapsedMs": Int((p.elapsedSec * 1000).rounded()), "pressureBar": p.pressureBar,
                 "machineFlowMlPerSecond": p.machineFlowMlS, "waterMl": p.totalWaterMl, "temperatureC": p.brewTempC,
                 "scaleWeightGrams": aiOpt(!(shot.rawEndScaleG == 0 && p.scaleWeightG == 0), p.scaleWeightG),
                 "estimatedScaleFlowGramsPerSecond": p.scaleFlowGS, "brewing": NSNull(), "statusBits": NSNull(),
                 "beverageWeightGrams": NSNull(), "beverageWeightSource": NSNull(), "beverageSegmentId": NSNull()] as [String: Any]
            }
            let obj: [String: Any] = ["status": "available", "dataOnly": true, "shotId": shotId,
                "valueKind": "saved_historical_observations_not_current_status",
                "timeBasis": "elapsedMs is monotonic offset from sample-series start, not machine extraction timer",
                "sampling": "Stored observations only; no interpolation or reconstruction.",
                "scaleEvidence": "scaleWeightGrams is raw scale weight, not necessarily this cup net weight (tareBaselineConfirmed=\(shot.tareBaselineConfirmed)).",
                "items": list, "offset": offset, "total": shot.samples.count, "truncated": more,
                "nextOffset": aiOpt(more && !items.isEmpty, end)]
            guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]), let s = String(data: d, encoding: .utf8) else { return "{\"status\":\"unavailable\"}" }
            return s.count <= 32_000 ? s : ""
        }
        var json = build(page)
        while json.isEmpty && !page.isEmpty { page.removeLast(); json = build(page) }
        return json.isEmpty ? "{\"status\":\"unavailable\"}" : json
    }

    func aiStatusJSON() -> String {
        let machineFresh = isIdleFresh
        var machine: [String: Any] = ["connectionState": coffeeState, "fresh": machineFresh,
                                      "observedMode": isExtracting ? "extraction" : (machineFresh ? "idle" : "unknown"),
                                      "ageMs": aiOpt(lastIdleAt != nil, Int(Date().timeIntervalSince(lastIdleAt ?? Date()) * 1000))]
        if machineFresh || isExtracting {
            machine["brewTemperatureC"] = brewTempC
            machine["brewPressureBar"] = brewPressureBar
            machine["steamTemperatureC"] = steamTempC
            machine["steamPressureBar"] = steamPressureBar
        }
        let scale: [String: Any] = ["connectionState": scaleState, "fresh": isScaleFresh,
                                    "ageMs": aiOpt(lastScaleAt != nil, Int(Date().timeIntervalSince(lastScaleAt ?? Date()) * 1000)),
                                    "weightGrams": aiOpt(isScaleFresh, scaleWeightG)]
        return Self.jsonString(["status": "available", "capturedAtEpochMs": Int(Date().timeIntervalSince1970 * 1000),
                                "machine": machine, "scale": scale])
    }

    func aiCurveDocumentJSON(id: String) -> String {
        let unavailable = "{\"status\":\"unavailable\"}"
        if id.range(of: "^factory-v3-(00[1-9]|0[1-9][0-9]|100)$", options: .regularExpression) != nil {
            guard let c = factoryCurves.first(where: { $0.id == id }), let text = LocalCurveExchangeCodec.exportDocumentJson(curve: c),
                  var doc = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return unavailable }
            doc.removeValue(forKey: "id")
            return Self.jsonString(["status": "available", "origin": "factory", "readOnly": true, "sourceId": id, "copyTemplate": doc, "dataOnly": true])
        }
        guard id.hasPrefix("draft-"), UUID(uuidString: String(id.dropFirst(6))) != nil,
              let c = customCurves.first(where: { $0.id == id }), let text = LocalCurveExchangeCodec.exportDocumentJson(curve: c),
              let doc = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any], text.utf8.count <= 8192 else { return unavailable }
        return Self.jsonString(["status": "available", "origin": "local", "document": doc, "dataOnly": true])
    }

    /// Proposal tool: validated draft only; a pending draft blocks another until opened or dismissed.
    func aiPropose(arguments: String, trustedImageIds: Set<String>) -> (json: String, curve: HoyiCurve?) {
        func status(_ s: String) -> String { "{\"status\":\"\(s)\",\"saved\":false}" }
        if aiHasPendingProposal { return (status("requires_cancel"), nil) }
        do {
            let curve = try AiCurveProposals.make(arguments: arguments, trustedImageIds: trustedImageIds,
                                                  existingCustomIds: Set(customCurves.map(\.id)), factoryIds: Set(factoryCurves.map(\.id)),
                                                  factoryTemplate: { id in self.factoryCurves.first { $0.id == id } })
            aiHasPendingProposal = true
            return (status("awaiting_editor"), curve)
        } catch {
            return (status("invalid_arguments"), nil)
        }
    }

    func makeAiToolData(completionShotId: String? = nil) -> AiToolData {
        let off = "{\"status\":\"disabled_by_user\"}"
        let selectedShots = Set(aiMessages.compactMap(\.completionShotId) + [completionShotId].compactMap { $0 })
        return AiToolData(
            currentStatus: { await MainActor.run { self.deepSeek.includeMachineState ? self.aiStatusJSON() : off } },
            curves: { q, o, l in await MainActor.run {
                self.deepSeek.includeActiveCurve ? self.aiCurvesJSON(query: q, offset: o, limit: l) : (off, []) } },
            history: { c, o, l in await MainActor.run {
                self.deepSeek.includeRecentHistory ? self.aiHistoryJSON(curveId: c, offset: o, limit: l) : off } },
            samples: { id, o, l in await MainActor.run {
                (self.deepSeek.includeRecentHistory || selectedShots.contains(id)) ? self.aiSamplesJSON(shotId: id, offset: o, limit: l) : off } },
            curveDocument: { id in await MainActor.run {
                self.deepSeek.includeActiveCurve ? self.aiCurveDocumentJSON(id: id) : off } },
            propose: { args, ids in await MainActor.run { self.aiPropose(arguments: args, trustedImageIds: ids) } }
        )
    }
}
