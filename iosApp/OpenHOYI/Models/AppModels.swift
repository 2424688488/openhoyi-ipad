import Foundation
import SwiftUI
import CryptoKit
import OpenHoyiCore

// MARK: - Appearance, Typography, Language & Brew Audio Settings

enum AppColorMode: String, CaseIterable, Codable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    func title(_ en: Bool) -> String {
        switch self {
        case .system: return en ? "System" : "跟随系统"
        case .light: return en ? "Light" : "浅色模式"
        case .dark: return en ? "Dark" : "深色模式"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum AppThemePalette: String, CaseIterable, Codable, Identifiable {
    case classic = "classic"
    case seaSalt = "sea-salt"
    case coffee = "coffee"
    case graphite = "graphite"

    var id: String { rawValue }

    func title(_ en: Bool) -> String {
        switch self {
        case .classic: return en ? "Classic Green" : "经典绿"
        case .seaSalt: return en ? "Sea Salt Blue" : "海盐蓝"
        case .coffee: return en ? "Coffee Brown" : "咖啡棕"
        case .graphite: return en ? "Graphite" : "石墨灰"
        }
    }

    var accentColor: Color {
        switch self {
        case .classic: return Color(red: 0.031, green: 0.451, blue: 0.306)
        case .seaSalt: return Color(red: 0.11, green: 0.42, blue: 0.66)
        case .coffee: return Color(red: 0.50, green: 0.31, blue: 0.18)
        case .graphite: return Color(red: 0.26, green: 0.30, blue: 0.35)
        }
    }

    var softSurfaceColor: Color { accentColor.opacity(0.14) }
}

enum BuiltInBackground: String, CaseIterable, Codable, Identifiable {
    case none = "none"
    case espressoGlow = "espresso-glow"
    case matchaMist = "matcha-mist"
    case slateStudio = "slate-studio"
    case oceanCrema = "ocean-crema"
    case customPhoto = "custom-photo"

    var id: String { rawValue }

    func title(_ en: Bool) -> String {
        switch self {
        case .none: return en ? "Solid Theme" : "默认纯色"
        case .espressoGlow: return en ? "Warm Espresso" : "暖棕光晕"
        case .matchaMist: return en ? "Matcha Mist" : "抹茶薄雾"
        case .slateStudio: return en ? "Slate Studio" : "石板工作室"
        case .oceanCrema: return en ? "Sea Salt Glow" : "海盐微光"
        case .customPhoto: return en ? "Local Photo" : "本地图片"
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .none, .customPhoto: return []
        case .espressoGlow: return [Color(red: 0.24, green: 0.15, blue: 0.10), Color(red: 0.10, green: 0.08, blue: 0.07)]
        case .matchaMist: return [Color(red: 0.11, green: 0.25, blue: 0.20), Color(red: 0.07, green: 0.12, blue: 0.11)]
        case .slateStudio: return [Color(red: 0.14, green: 0.16, blue: 0.20), Color(red: 0.08, green: 0.09, blue: 0.11)]
        case .oceanCrema: return [Color(red: 0.10, green: 0.22, blue: 0.32), Color(red: 0.07, green: 0.11, blue: 0.16)]
        }
    }
}

struct AppAppearanceSettings: Codable, Equatable {
    var colorMode: AppColorMode = .light
    var palette: AppThemePalette = .classic
    var background: BuiltInBackground = .none
    var maskOpacity: Double = 0.45
    var customBackgroundFilename: String? = nil
    var fontScale: AppFontScale = .medium
    var language: AppLanguage = .zhHans
    var brewSoundEnabled: Bool = false
    var brewSoundClipId: String = "1"
    var autoReconnectEnabled: Bool = true

    var preferredColorScheme: ColorScheme? { colorMode.colorScheme }
}

// MARK: - Factory & Schema-3 Custom Curves (Exact FactoryCurveAdapter Wire Parity)

enum CurveCategory: String, CaseIterable, Codable, Identifiable {
    case dark, medium, light, `super`
    var id: String { rawValue }
    func title(_ en: Bool) -> String {
        switch self {
        case .dark: return en ? "Dark Roast" : "深烘"
        case .medium: return en ? "Medium Roast" : "中烘"
        case .light: return en ? "Light Roast" : "浅烘"
        case .super: return en ? "Super / Filter" : "极限"
        }
    }
}

struct HoyiCurve: Identifiable, Codable, Equatable {
    var id: String
    var isFactory: Bool
    var category: CurveCategory
    var name: String
    var tips: String
    var flowMl: Int
    var weightTenthsGram: Int
    var weightCompensationTenthsGram: Int
    var preinfusionSeconds: Int
    var temperatureC: Int
    var pressureLogic: Bool
    var variableFlowLogic: Bool
    var firstSegmentFlowMode: Bool = false
    var segmentCount: Int
    var targets: [Int]       // 4 entries: 0.1 bar or 0.1 mL/s
    var segmentFlowMl: [Int] // 4 entries: mL per segment
    var firstDurationSeconds: Int

    var targetWeightGrams: Double { Double(weightTenthsGram) / 10.0 }

    var fingerprint: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let bytes = (try? enc.encode(self)) ?? Data()
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// Exact upstream FactoryCurveAdapter & CustomCurveAdapter wire conversion.
    func toStartParameters(slot: Int = 7, scaleConnected: Bool = false) -> StartParameters {
        let t = Array((targets + [0, 0, 0, 0]).prefix(4))
        let f = Array((segmentFlowMl + [0, 0, 0, 0]).prefix(4))
        let maxWater: Int = {
            if isFactory && scaleConnected && weightTenthsGram > 0 {
                return max(flowMl, (weightTenthsGram * 2 + 4) / 5)
            }
            return max(flowMl, 1)
        }()
        let seg1Flow = isFactory ? false : (variableFlowLogic && firstSegmentFlowMode)
        return StartParameters(
            pressureLogic: pressureLogic,
            variableFlowLogic: variableFlowLogic,
            segmentCount: Int32(min(max(segmentCount, 1), 4)),
            slot: Int32(slot),
            temperatureC: Int32(temperatureC),
            maximumWaterMl: Int32(maxWater),
            firstSegmentFlowMode: seg1Flow,
            preinfusionSeconds: Int32(preinfusionSeconds),
            target1: Int32(t[0]),
            target2: Int32(t[1]),
            target3: Int32(t[2]),
            target4: Int32(t[3]),
            firstFlowTenths: Int32(f[0] * 10),
            firstDurationSeconds: Int32(firstDurationSeconds),
            secondFlowTenths: Int32(f[1] * 10),
            thirdFlowTenths: Int32(f[2] * 10),
            fourthFlowTenths: Int32(f[3] * 10)
        )
    }

    func previewPoints() -> [(x: Double, y: Double)] {
        var points: [(Double, Double)] = [(0, 0)]
        var cursor: Double = 0
        if preinfusionSeconds > 0 {
            cursor += Double(preinfusionSeconds)
            points.append((cursor, Double(targets.first ?? 20) / 10.0))
        }
        for i in 0..<min(segmentCount, 4) {
            let val = Double(targets[i]) / 10.0
            let segWater = max(Double(segmentFlowMl[i]), 10.0)
            let dur = max(segWater / 3.2, 4.0)
            points.append((cursor + 0.5, val))
            cursor += dur
            points.append((cursor, val))
        }
        return points
    }
}

// MARK: - OpenHOYI Local Curve JSON Exchange (Schema 1..3, aligned with CustomCurveDocument.kt & curve-exchange.js)

enum LocalCurveExchangeCodec {
    static func exportDocumentJson(curve: HoyiCurve) -> String? {
        let uuidSuffix: String = {
            if curve.id.hasPrefix("draft-"), UUID(uuidString: String(curve.id.dropFirst(6))) != nil {
                return curve.id
            }
            return "draft-\(UUID().uuidString.lowercased())"
        }()
        let activeCount = min(max(curve.segmentCount, 1), 4)
        let allTargets = Array((curve.targets + [0, 0, 0, 0]).prefix(4))
        let allFlows = Array((curve.segmentFlowMl + [0, 0, 0, 0]).prefix(4))
        let stages: [[String: Any]] = (0..<activeCount).map { i in
            ["target": allTargets[i], "waterTenthsMl": allFlows[i] * 10]
        }
        let inactive: [[String: Any]] = (activeCount..<4).map { i in
            ["target": allTargets[i], "waterTenthsMl": allFlows[i] * 10]
        }
        let doc: [String: Any] = [
            "schema": 3,
            "kind": "openhoyi.local-curve",
            "id": uuidSuffix,
            "name": curve.name,
            "temperatureC": curve.temperatureC,
            "targetHundredthsGram": curve.weightTenthsGram * 10,
            "controlMode": curve.variableFlowLogic ? "flow" : "pressure",
            "totalWaterLimitMl": curve.flowMl,
            "stages": stages,
            "configuration": [
                "pressureLogic": curve.pressureLogic,
                "variableFlowLogic": curve.variableFlowLogic,
                "firstSegmentFlowMode": curve.variableFlowLogic && curve.firstSegmentFlowMode,
                "preinfusionSeconds": curve.preinfusionSeconds,
                "firstDurationSeconds": curve.firstDurationSeconds,
                "compensationHundredthsGram": curve.weightCompensationTenthsGram * 10,
                "inactiveStages": inactive
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func parseDocumentJson(_ text: String) throws -> HoyiCurve {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 65536,
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "OpenHOYI", code: 10, userInfo: [NSLocalizedDescriptionKey: "不是有效的 OpenHOYI 配方 JSON"])
        }
        guard (obj["kind"] as? String) == "openhoyi.local-curve",
              let schema = obj["schema"] as? Int, (1...3).contains(schema),
              let rawId = obj["id"] as? String, rawId.hasPrefix("draft-"),
              let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name.count <= 100,
              let temp = obj["temperatureC"] as? Int, (75...105).contains(temp),
              let targetHg = obj["targetHundredthsGram"] as? Int, (0...20000).contains(targetHg),
              let modeStr = obj["controlMode"] as? String, (modeStr == "pressure" || (modeStr == "flow" && schema == 3)),
              let rawStages = obj["stages"] as? [[String: Any]], !rawStages.isEmpty, rawStages.count <= 4 else {
            throw NSError(domain: "OpenHOYI", code: 11, userInfo: [NSLocalizedDescriptionKey: "配方字段、温度或分段范围不符合 OpenHOYI 规范"])
        }
        let isFlow = (modeStr == "flow")
        if isFlow && rawStages.count < 2 {
            throw NSError(domain: "OpenHOYI", code: 12, userInfo: [NSLocalizedDescriptionKey: "变流配方至少需要 2 段"])
        }
        let cfg = obj["configuration"] as? [String: Any]
        let preinfusion = (cfg?["preinfusionSeconds"] as? Int) ?? 0
        let firstDur = (cfg?["firstDurationSeconds"] as? Int) ?? 0
        let compHg = (cfg?["compensationHundredthsGram"] as? Int) ?? 0
        let pressLogic = (cfg?["pressureLogic"] as? Bool) ?? false
        let seg1Flow = isFlow && ((cfg?["firstSegmentFlowMode"] as? Bool) ?? false)

        var targets: [Int] = []
        var flowsMl: [Int] = []
        for s in rawStages {
            guard let t = s["target"] as? Int, let wTenths = s["waterTenthsMl"] as? Int, wTenths % 10 == 0 else {
                throw NSError(domain: "OpenHOYI", code: 13, userInfo: [NSLocalizedDescriptionKey: "分段水量须为整毫升（10 十分之一毫升整数倍）"])
            }
            targets.append(t)
            flowsMl.append(wTenths / 10)
        }
        if let inactive = cfg?["inactiveStages"] as? [[String: Any]] {
            for s in inactive {
                targets.append((s["target"] as? Int) ?? 0)
                flowsMl.append(((s["waterTenthsMl"] as? Int) ?? 0) / 10)
            }
        }
        while targets.count < 4 { targets.append(0); flowsMl.append(0) }
        let assignedWater = flowsMl.prefix(rawStages.count).reduce(0, +)
        let totalWater = (obj["totalWaterLimitMl"] as? Int) ?? max(assignedWater, 1)

        return HoyiCurve(
            id: rawId,
            isFactory: false,
            category: .light,
            name: name,
            tips: "",
            flowMl: totalWater,
            weightTenthsGram: targetHg / 10,
            weightCompensationTenthsGram: compHg / 10,
            preinfusionSeconds: preinfusion,
            temperatureC: temp,
            pressureLogic: pressLogic,
            variableFlowLogic: isFlow,
            firstSegmentFlowMode: seg1Flow,
            segmentCount: rawStages.count,
            targets: Array(targets.prefix(4)),
            segmentFlowMl: Array(flowsMl.prefix(4)),
            firstDurationSeconds: firstDur
        )
    }
}

enum FactoryCurveLoader {
    static func loadBundledCurves() -> [HoyiCurve] {
        guard let url = Bundle.main.url(forResource: "factory_curves_v3", withExtension: "tsv"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return [] }
        var curves: [HoyiCurve] = []
        curves.reserveCapacity(100)
        for line in lines.dropFirst() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 22, let cat = CurveCategory(rawValue: fields[1]) else { continue }
            curves.append(
                HoyiCurve(
                    id: fields[0],
                    isFactory: true,
                    category: cat,
                    name: decodeBase64Url(fields[2]),
                    tips: decodeBase64Url(fields[3]),
                    flowMl: Int(fields[5]) ?? 60,
                    weightTenthsGram: Int(fields[6]) ?? 0,
                    weightCompensationTenthsGram: Int(fields[7]) ?? 0,
                    preinfusionSeconds: Int(fields[8]) ?? 0,
                    temperatureC: Int(fields[9]) ?? 92,
                    pressureLogic: fields[10] == "1",
                    variableFlowLogic: fields[11] == "1",
                    firstSegmentFlowMode: false,
                    segmentCount: Int(fields[12]) ?? 2,
                    targets: [Int(fields[13]) ?? 0, Int(fields[16]) ?? 0, Int(fields[18]) ?? 0, Int(fields[20]) ?? 0],
                    segmentFlowMl: [Int(fields[14]) ?? 0, Int(fields[17]) ?? 0, Int(fields[19]) ?? 0, Int(fields[21]) ?? 0],
                    firstDurationSeconds: Int(fields[15]) ?? 0
                )
            )
        }
        return curves
    }

    static func loadVerifiedStartFrames() -> Set<String> {
        var frames = Set<String>()
        for res in ["factory_wire_v1", "factory_slot_wire_v1"] {
            guard let url = Bundle.main.url(forResource: res, withExtension: "tsv"),
                  let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for rawLine in content.components(separatedBy: .newlines).dropFirst() {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty { continue }
                let parts = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                for p in parts.dropFirst() where isValidLegacyStartFrame(p) {
                    if frames.count < 1200 {
                        frames.insert(p)
                    }
                }
            }
        }
        return frames
    }

    private static func isValidLegacyStartFrame(_ hex: String) -> Bool {
        guard hex.count == 40, hex.hasPrefix("02") else { return false }
        var xorAcc: UInt8 = 0
        var bytes: [UInt8] = []
        bytes.reserveCapacity(20)
        var idx = hex.startIndex
        for _ in 0..<20 {
            let next = hex.index(idx, offsetBy: 2)
            let pair = hex[idx..<next]
            guard pair.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "A" && $0 <= "F") }),
                  let val = UInt8(pair, radix: 16) else { return false }
            bytes.append(val)
            xorAcc ^= val
            idx = next
        }
        let slot = Int(bytes[1] & 0x07)
        return xorAcc == 0 && ((1...5).contains(slot) || slot == 7)
    }

    private static func decodeBase64Url(_ input: String) -> String {
        var s = input.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: s), let text = String(data: data, encoding: .utf8) else {
            return input
        }
        return text
    }
}

// MARK: - Extraction Samples, History & Durable Write Recovery

struct ExtractionSample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var elapsedSec: Double
    var pressureBar: Double
    var brewTempC: Double
    var machineFlowMlS: Double
    var totalWaterMl: Double
    var scaleWeightG: Double
    var scaleFlowGS: Double
}

struct ExtractionRecord: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var createdAt: Date = Date()
    var curveId: String
    var curveName: String
    var curveFingerprint: String? = nil
    var slot: Int = 7
    var isManualPassive: Bool = false
    var outcomeUnknown: Bool = false
    var stopReason: String? = nil
    var durationSec: Int
    var peakPressureBar: Double
    var avgTempC: Double
    var totalWaterMl: Double
    var finalWeightG: Double
    var rawEndScaleG: Double = 0
    var tareBaselineConfirmed: Bool = false
    var samples: [ExtractionSample]
    var notes: String = ""
    var rating: Int = 0
    var aiReview: String? = nil
    var beanBatchId: String? = nil
    var beanName: String? = nil
    var beanDoseMg: Int64? = nil
}

struct PendingMachineWrite: Identifiable, Codable, Equatable {
    enum State: String, Codable { case writing, unknown }
    var id: String = UUID().uuidString
    var kind: String
    var summary: String
    var deviceId: String
    var createdAt: Date = Date()
    var state: State = .writing
}

// MARK: - Legacy UniApp History & Curves (Read-Only Import)

struct LegacyCurveItem: Identifiable, Codable, Equatable {
    var id: Int { index }
    var index: Int
    var name: String
    var category: String
    var factory: Bool
    var temperatureC: Int?
    var waterMl: Int?
    var weightTenthsGram: Int?
    var segments: Int?
}

struct LegacyCurveBundle: Codable, Equatable {
    var factoryVersion: Int?
    var categoryLabels: [String: String]
    var curves: [LegacyCurveItem]
}

struct LegacyShotPoint: Codable, Equatable {
    var seconds: Double
    var pressureBar: Double
    var waterFlow: Double
    var oldWFlow: Double
    var oldWTrend: Double
}

struct LegacyShotRecord: Identifiable, Codable, Equatable {
    var id: String
    var createdAtMs: Int64
    var durationSec: Int
    var chartSlot: Int?
    var profileName: String
    var points: [LegacyShotPoint]

    var createdAt: Date { Date(timeIntervalSince1970: TimeInterval(createdAtMs) / 1000.0) }
}

enum LegacyImportCodec {
    static func parseLegacyCurves(data: Data) throws -> LegacyCurveBundle {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["format"] as? String) == "openhoyi-legacy-curves-v1",
              let items = obj["items"] as? [Any], !items.isEmpty else {
            throw NSError(domain: "OpenHOYI", code: 1, userInfo: [NSLocalizedDescriptionKey: "不是有效的 openhoyi-legacy-curves-v1 曲线文件"])
        }
        let labels = ((obj["categoryConfig"] as? [String: Any])?["labels"] as? [String: String]) ?? [:]
        var result: [LegacyCurveItem] = []
        for (idx, raw) in items.enumerated() {
            if raw is NSNull {
                result.append(LegacyCurveItem(index: idx, name: "空槽位 \(idx + 1)", category: "", factory: false, temperatureC: nil, waterMl: nil, weightTenthsGram: nil, segments: nil))
                continue
            }
            guard let row = raw as? [String: Any] else { continue }
            let name = ((row["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(
                LegacyCurveItem(
                    index: idx,
                    name: name.isEmpty ? "未命名曲线 \(idx + 1)" : name,
                    category: (row["category"] as? String) ?? "",
                    factory: (row["factory"] as? Bool) ?? false,
                    temperatureC: (row["temp"] as? NSNumber)?.intValue,
                    waterMl: (row["flow"] as? NSNumber)?.intValue,
                    weightTenthsGram: (row["weight"] as? NSNumber)?.intValue,
                    segments: (row["seg"] as? NSNumber)?.intValue
                )
            )
        }
        return LegacyCurveBundle(
            factoryVersion: (obj["factoryVersion"] as? NSNumber)?.intValue,
            categoryLabels: labels,
            curves: result
        )
    }

    static func parseLegacyHistory(data: Data) throws -> [LegacyShotRecord] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["version"] as? Int) == 1,
              let items = obj["items"] as? [[String: Any]] else {
            throw NSError(domain: "OpenHOYI", code: 2, userInfo: [NSLocalizedDescriptionKey: "不是有效的旧版历史 JSON（需要 version: 1）"])
        }
        var shots: [LegacyShotRecord] = []
        for row in items {
            guard let id = row["id"] as? String,
                  let createdAt = (row["createdAt"] as? NSNumber)?.int64Value,
                  let duration = (row["durationSec"] as? NSNumber)?.intValue,
                  let ptsObj = row["points"] as? [String: Any],
                  let t = ptsObj["t"] as? [NSNumber],
                  let press = ptsObj["press"] as? [NSNumber],
                  let flow = ptsObj["flow"] as? [NSNumber],
                  let wFlow = ptsObj["wFlow"] as? [NSNumber],
                  let wTrend = ptsObj["wTrend"] as? [NSNumber],
                  t.count == press.count, t.count == flow.count, t.count == wFlow.count, t.count == wTrend.count else {
                continue
            }
            let points = (0..<t.count).map { i in
                LegacyShotPoint(
                    seconds: t[i].doubleValue,
                    pressureBar: press[i].doubleValue,
                    waterFlow: flow[i].doubleValue,
                    oldWFlow: wFlow[i].doubleValue,
                    oldWTrend: wTrend[i].doubleValue
                )
            }
            shots.append(
                LegacyShotRecord(
                    id: id,
                    createdAtMs: createdAt,
                    durationSec: duration,
                    chartSlot: (row["chartSlot"] as? NSNumber)?.intValue,
                    profileName: (row["profileName"] as? String) ?? "旧版萃取",
                    points: points
                )
            )
        }
        return shots.sorted { $0.createdAtMs > $1.createdAtMs }
    }
}

// MARK: - Machine Settings Snapshot & Weekly Sleep Schedule

struct MachineSettingsSnapshot: Equatable {
    var firmwareText: String = ""
    var brewTemperatureC: Int = 93
    var brewCompensationC: Int = 0
    var steamTemperatureC: Int = 125
    var brewHeating: Bool? = nil
    var steamHeating: Bool? = nil
    var lightOn: Bool = false
    var studioMode: Bool = false
    var pipedWater: Bool = false
    var sleepScheduleEnabled: Bool = false
    var leverPressure: Bool = true
    var leverFlow: Bool = false
    var standbyMinutes: Int = 30
    var standbyTemperatureC: Int = 60
    var cupCount: Int? = nil
    var filterInstalled: Bool? = nil
}

struct SleepDayEditorItem: Identifiable, Equatable {
    let id: Int // 0 = Sunday .. 6 = Saturday
    var enabled: Bool
    var sleepHour: Int
    var sleepMinute: Int
    var wakeHour: Int
    var wakeMinute: Int

    static let dayNamesZh = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    static let dayNamesEn = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    func dayName(_ en: Bool) -> String { en ? Self.dayNamesEn[id % 7] : Self.dayNamesZh[id % 7] }

    static func defaultWeek() -> [SleepDayEditorItem] {
        (0..<7).map { SleepDayEditorItem(id: $0, enabled: false, sleepHour: 22, sleepMinute: 0, wakeHour: 7, wakeMinute: 30) }
    }
}

// MARK: - DeepSeek AI Assistant & Full App Backup

struct DeepSeekSettings: Codable, Equatable {
    var apiKey: String = ""                       // lives in Keychain only, never in JSON/backups
    var model: String = AiModelPolicy.flash
    var reasoning: String = AiReasoningEffort.low.rawValue
    var consentVersion: Int = 0                   // legacy Bool consent is deliberately not accepted
    var autoReviewAfterShot: Bool = false
    var includeMachineState: Bool = true
    var includeActiveCurve: Bool = true
    var includeRecentHistory: Bool = true

    var userConsented: Bool {
        get { AiConsentPolicy.accepts(consentVersion) }
        set { consentVersion = newValue ? AiConsentPolicy.currentVersion : 0 }
    }
    var effort: AiReasoningEffort {
        get { AiReasoningEffort.fromStored(reasoning) }
        set { reasoning = newValue.rawValue }
    }

    enum CodingKeys: String, CodingKey {
        case model, reasoning, consentVersion, autoReviewAfterShot, includeMachineState, includeActiveCurve, includeRecentHistory
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = AiModelPolicy.normalized((try? c.decode(String.self, forKey: .model)) ?? AiModelPolicy.flash)
        reasoning = (try? c.decode(String.self, forKey: .reasoning)) ?? AiReasoningEffort.low.rawValue
        consentVersion = (try? c.decode(Int.self, forKey: .consentVersion)) ?? 0
        autoReviewAfterShot = (try? c.decode(Bool.self, forKey: .autoReviewAfterShot)) ?? false
        includeMachineState = (try? c.decode(Bool.self, forKey: .includeMachineState)) ?? true
        includeActiveCurve = (try? c.decode(Bool.self, forKey: .includeActiveCurve)) ?? true
        includeRecentHistory = (try? c.decode(Bool.self, forKey: .includeRecentHistory)) ?? true
    }
}

struct AiChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant, system }
    var id: String = UUID().uuidString
    var role: Role
    var content: String
    var attachmentSummary: String? = nil
    var createdAt: Date = Date()
    var attachments: [AiAttachmentRef]? = nil
    var curveCardIds: [String]? = nil
    var proposals: [HoyiCurve]? = nil
    var incomplete: Bool? = nil
    var completionShotId: String? = nil
}

struct FullAppBackupDocument: Codable {
    var format: String = "OPENHOYI_IPAD_BACKUP"
    var version: Int = 1
    var createdAt: Date = Date()
    var customCurves: [HoyiCurve]
    var quickSlotIds: [String]
    var history: [ExtractionRecord]
    var beanEvents: [BeanInventoryEvent]?
    var appearance: AppAppearanceSettings
    var sha256: String
}
