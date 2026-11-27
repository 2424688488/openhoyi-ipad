import Foundation
import SwiftUI
import OpenHoyiCore

// MARK: - Appearance & Custom Background

enum AppColorMode: String, CaseIterable, Codable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色模式"
        case .dark: return "深色模式"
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

    var title: String {
        switch self {
        case .classic: return "经典绿"
        case .seaSalt: return "海盐蓝"
        case .coffee: return "咖啡棕"
        case .graphite: return "石墨灰"
        }
    }

    var accentColor: Color {
        switch self {
        case .classic: return Color(red: 0.12, green: 0.50, blue: 0.36)
        case .seaSalt: return Color(red: 0.16, green: 0.45, blue: 0.68)
        case .coffee: return Color(red: 0.54, green: 0.34, blue: 0.20)
        case .graphite: return Color(red: 0.32, green: 0.36, blue: 0.40)
        }
    }

    var softSurfaceColor: Color {
        accentColor.opacity(0.14)
    }
}

enum BuiltInBackground: String, CaseIterable, Codable, Identifiable {
    case none = "none"
    case espressoGlow = "espresso-glow"
    case matchaMist = "matcha-mist"
    case slateStudio = "slate-studio"
    case oceanCrema = "ocean-crema"
    case customPhoto = "custom-photo"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "默认纯色"
        case .espressoGlow: return "暖棕光晕"
        case .matchaMist: return "抹茶薄雾"
        case .slateStudio: return "石板工作室"
        case .oceanCrema: return "海盐微光"
        case .customPhoto: return "本地图片"
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .none: return []
        case .espressoGlow: return [Color(red: 0.24, green: 0.15, blue: 0.10), Color(red: 0.10, green: 0.08, blue: 0.07)]
        case .matchaMist: return [Color(red: 0.11, green: 0.25, blue: 0.20), Color(red: 0.07, green: 0.12, blue: 0.11)]
        case .slateStudio: return [Color(red: 0.14, green: 0.16, blue: 0.20), Color(red: 0.08, green: 0.09, blue: 0.11)]
        case .oceanCrema: return [Color(red: 0.10, green: 0.22, blue: 0.32), Color(red: 0.07, green: 0.11, blue: 0.16)]
        case .customPhoto: return []
        }
    }
}

struct AppAppearanceSettings: Codable, Equatable {
    var colorMode: AppColorMode = .system
    var palette: AppThemePalette = .classic
    var background: BuiltInBackground = .none
    var maskOpacity: Double = 0.55
    var customBackgroundFilename: String? = nil

    var preferredColorScheme: ColorScheme? { colorMode.colorScheme }
}

// MARK: - Factory & Custom Curves

enum CurveCategory: String, CaseIterable, Codable, Identifiable {
    case dark, medium, light, `super`
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dark: return "深烘"
        case .medium: return "中烘"
        case .light: return "浅烘"
        case .super: return "极限"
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
    var segmentCount: Int
    var targets: [Int] // 4 entries: bar*10 (pressure) or ml/s*10 (flow)
    var segmentFlowMl: [Int] // 4 entries: water ml per segment
    var firstDurationSeconds: Int

    var isVariableFlow: Bool { variableFlowLogic }
    var targetWeightGrams: Double { Double(weightTenthsGram) / 10.0 }

    /// Converts curve to exact OpenHOYI KMP StartParameters for slot 1..5 or 7.
    func toStartParameters(slot: Int = 7) -> StartParameters {
        let t = (targets + [0, 0, 0, 0]).prefix(4)
        let f = (segmentFlowMl + [0, 0, 0, 0]).prefix(4)
        return StartParameters(
            pressureLogic: pressureLogic,
            variableFlowLogic: variableFlowLogic,
            segmentCount: Int32(min(max(segmentCount, 1), 4)),
            slot: Int32(slot),
            temperatureC: Int32(temperatureC),
            maximumWaterMl: Int32(max(flowMl, 1)),
            firstSegmentFlowMode: variableFlowLogic && pressureLogic,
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

    /// Generates preview chart points (time vs target pressure/flow) for visual display.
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
            let dur = max(segWater / 3.5, 4.0)
            points.append((cursor + 0.5, val))
            cursor += dur
            points.append((cursor, val))
        }
        return points
    }
}

enum FactoryCurveLoader {
    static func loadBundledCurves() -> [HoyiCurve] {
        guard let url = Bundle.main.url(forResource: "factory_curves_v3", withExtension: "tsv"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard lines.count > 1 else { return [] }
        var curves: [HoyiCurve] = []
        curves.reserveCapacity(100)
        for line in lines.dropFirst() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 22, let cat = CurveCategory(rawValue: fields[1]) else { continue }
            let name = decodeBase64Url(fields[2])
            let tips = decodeBase64Url(fields[3])
            let flowMl = Int(fields[5]) ?? 60
            let weightTenths = Int(fields[6]) ?? 0
            let compTenths = Int(fields[7]) ?? 0
            let preinfusion = Int(fields[8]) ?? 0
            let tempC = Int(fields[9]) ?? 92
            let pressureLogic = fields[10] == "1"
            let varFlowLogic = fields[11] == "1"
            let segCount = Int(fields[12]) ?? 2
            let targets = [Int(fields[13]) ?? 0, Int(fields[16]) ?? 0, Int(fields[18]) ?? 0, Int(fields[20]) ?? 0]
            let flows = [Int(fields[14]) ?? 0, Int(fields[17]) ?? 0, Int(fields[19]) ?? 0, Int(fields[21]) ?? 0]
            let firstDur = Int(fields[15]) ?? 0
            curves.append(
                HoyiCurve(
                    id: fields[0],
                    isFactory: true,
                    category: cat,
                    name: name,
                    tips: tips,
                    flowMl: flowMl,
                    weightTenthsGram: weightTenths,
                    weightCompensationTenthsGram: compTenths,
                    preinfusionSeconds: preinfusion,
                    temperatureC: tempC,
                    pressureLogic: pressureLogic,
                    variableFlowLogic: varFlowLogic,
                    segmentCount: segCount,
                    targets: targets,
                    segmentFlowMl: flows,
                    firstDurationSeconds: firstDur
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

// MARK: - Extraction Samples & History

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
    var durationSec: Int
    var peakPressureBar: Double
    var avgTempC: Double
    var totalWaterMl: Double
    var finalWeightG: Double
    var samples: [ExtractionSample]
    var notes: String = ""
    var rating: Int = 0
    var aiReview: String? = nil
    var beanBatchId: String? = nil
    var beanName: String? = nil
    var beanDoseMg: Int64? = nil
}

// MARK: - Legacy UniApp History & Curves (Read-only Import/Export compatible with Android OpenHOYI)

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
    var firmwareText: String = "未连接"
    var brewTemperatureC: Int = 92
    var brewCompensationC: Int = 0
    var steamTemperatureC: Int = 135
    var brewHeating: Bool = false
    var steamHeating: Bool = false
    var lightOn: Bool = false
    var studioMode: Bool = false
    var pipedWater: Bool = false
    var sleepScheduleEnabled: Bool = false
    var leverPressure: Bool = false
    var leverFlow: Bool = false
    var standbyMinutes: Int = 30
    var standbyTemperatureC: Int = 60
    var cupCount: Int = 0
    var filterInstalled: Bool? = nil
}

struct SleepDayEditorItem: Identifiable, Equatable {
    let id: Int // 0 = Sunday .. 6 = Saturday
    var enabled: Bool
    var sleepHour: Int
    var sleepMinute: Int
    var wakeHour: Int
    var wakeMinute: Int

    static let dayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    var dayName: String { Self.dayNames[id % 7] }

    static func defaultWeek() -> [SleepDayEditorItem] {
        (0..<7).map { SleepDayEditorItem(id: $0, enabled: false, sleepHour: 22, sleepMinute: 0, wakeHour: 7, wakeMinute: 30) }
    }
}

// MARK: - DeepSeek AI Assistant Models

struct DeepSeekSettings: Codable, Equatable {
    var apiKey: String = ""
    var model: String = "deepseek-chat"
    var userConsented: Bool = false
    var autoReviewAfterShot: Bool = false
    var includeMachineState: Bool = true
    var includeActiveCurve: Bool = true
    var includeRecentHistory: Bool = true
}

struct AiChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant, system }
    var id: String = UUID().uuidString
    var role: Role
    var content: String
    var createdAt: Date = Date()
    var proposedCurve: HoyiCurve? = nil
}
