import SwiftUI
import AVFoundation
import zlib

// MARK: - Unified Color & Typography System (Aligned with dashboard-ui.css, AppThemePalette.kt & AGENTS.md)

enum AppFontScale: String, CaseIterable, Codable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    var factor: CGFloat {
        switch self {
        case .small: return 0.92
        case .medium: return 1.00
        case .large: return 1.12
        }
    }

    func label(_ en: Bool) -> String {
        switch self {
        case .small: return en ? "Small" : "小"
        case .medium: return en ? "Standard" : "标准"
        case .large: return en ? "Large" : "大"
        }
    }
}

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    var id: String { rawValue }
    var title: String { self == .zhHans ? "简体中文" : "English" }
}

struct OhThemeTokens {
    let isDark: Bool
    let palette: AppThemePalette
    let hasPhotoBackdrop: Bool

    var page: Color {
        if hasPhotoBackdrop { return .clear }
        return isDark ? Color(red: 0.078, green: 0.125, blue: 0.110) : Color(red: 0.961, green: 0.973, blue: 0.965)
    }

    var paper: Color {
        let base = isDark ? Color(red: 0.106, green: 0.165, blue: 0.141) : Color.white
        return hasPhotoBackdrop ? base.opacity(isDark ? 0.84 : 0.88) : base
    }

    /// Stable opaque/high-contrast surface for charts, live readouts, inputs, and critical controls per AGENTS.md.
    var stableSurface: Color {
        isDark ? Color(red: 0.106, green: 0.165, blue: 0.141).opacity(0.96) : Color.white.opacity(0.97)
    }

    var panel: Color {
        let base = isDark ? Color(red: 0.129, green: 0.208, blue: 0.173) : Color(red: 0.929, green: 0.953, blue: 0.941)
        return hasPhotoBackdrop ? base.opacity(isDark ? 0.82 : 0.86) : base
    }

    var line: Color {
        isDark ? Color(red: 0.204, green: 0.294, blue: 0.251) : Color(red: 0.859, green: 0.898, blue: 0.875)
    }

    var ink: Color {
        isDark ? Color(red: 0.898, green: 0.949, blue: 0.914) : Color(red: 0.086, green: 0.161, blue: 0.122)
    }

    var muted: Color {
        isDark ? Color(red: 0.678, green: 0.800, blue: 0.725) : Color(red: 0.337, green: 0.420, blue: 0.380)
    }

    var accent: Color {
        switch palette {
        case .classic:
            return isDark ? Color(red: 0.584, green: 0.882, blue: 0.710) : Color(red: 0.031, green: 0.451, blue: 0.306)
        case .seaSalt:
            return isDark ? Color(red: 0.56, green: 0.80, blue: 0.98) : Color(red: 0.11, green: 0.42, blue: 0.66)
        case .coffee:
            return isDark ? Color(red: 0.90, green: 0.72, blue: 0.55) : Color(red: 0.50, green: 0.31, blue: 0.18)
        case .graphite:
            return isDark ? Color(red: 0.78, green: 0.82, blue: 0.86) : Color(red: 0.26, green: 0.30, blue: 0.35)
        }
    }

    var ring: Color {
        switch palette {
        case .classic:
            return isDark ? Color(red: 0.200, green: 0.839, blue: 0.553) : Color(red: 0.000, green: 0.678, blue: 0.392)
        default:
            return accent
        }
    }

    var activeFill: Color {
        switch palette {
        case .classic:
            return isDark ? Color(red: 0.141, green: 0.278, blue: 0.224) : Color(red: 0.878, green: 0.949, blue: 0.914)
        default:
            return accent.opacity(isDark ? 0.24 : 0.15)
        }
    }

    var plotBlue: Color {
        isDark ? Color(red: 0.557, green: 0.749, blue: 1.000) : Color(red: 0.216, green: 0.475, blue: 0.788)
    }

    var dangerStop: Color {
        Color(red: 0.88, green: 0.32, blue: 0.28)
    }
}

// MARK: - Signature Graphical Circular Boiler Gauge (Matches 10-横屏首页 & AGENTS.md Boiler Rule)

struct GraphicalBoilerDialView: View {
    let title: String
    let readingText: String // e.g. "93.0" or "--"
    let targetText: String  // e.g. "93" or "--"
    let pressureText: String
    let heatingOn: Bool?
    let progress: Double    // 0.0 .. 1.0
    let tokens: OhThemeTokens
    let fontScale: CGFloat
    let en: Bool
    let onStepTarget: (Int) -> Void
    let onToggleHeating: () -> Void

    private var isWaiting: Bool { readingText == "--" }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                // Outer paper circle with subtle elevation
                Circle()
                    .fill(tokens.stableSurface)
                    .shadow(color: Color.black.opacity(tokens.isDark ? 0.28 : 0.07), radius: 10, x: 0, y: 4)
                    .overlay(Circle().stroke(tokens.line, lineWidth: 1.2))

                // Background open arc (-225 deg to +45 deg = 270 deg sweep)
                Circle()
                    .trim(from: 0.0, to: 0.75)
                    .rotation(.degrees(135))
                    .stroke(tokens.line.opacity(0.65), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .padding(14)

                // Active ring progress arc
                if !isWaiting {
                    Circle()
                        .trim(from: 0.0, to: CGFloat(min(max(progress, 0.04), 1.0)) * 0.75)
                        .rotation(.degrees(135))
                        .stroke(tokens.ring, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .padding(14)
                }

                // Radial dial ticks (9 ticks across the 246° arc)
                GeometryReader { geo in
                    let r = min(geo.size.width, geo.size.height) * 0.37
                    let cx = geo.size.width / 2
                    let cy = geo.size.height / 2
                    ForEach(0..<9, id: \.self) { idx in
                        let deg = -210.0 + Double(idx) * 30.0
                        let rad = deg * .pi / 180.0
                        Path { p in
                            let inner = r - 5
                            p.move(to: CGPoint(x: cx + cos(rad) * inner, y: cy + sin(rad) * inner))
                            p.addLine(to: CGPoint(x: cx + cos(rad) * r, y: cy + sin(rad) * r))
                        }
                        .stroke(tokens.muted.opacity(0.45), lineWidth: 1.4)
                    }
                }

                // Center Boiler Readout + Inline Target Stepper (No extra confirmation line per AGENTS.md!)
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 16 * fontScale, weight: .medium))
                        .foregroundStyle(tokens.ink)

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(readingText)
                            .font(.system(size: 48 * fontScale, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(tokens.ink)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("°C")
                            .font(.system(size: 19 * fontScale, weight: .bold))
                            .foregroundStyle(tokens.ink)
                    }

                    HStack(spacing: 6) {
                        Button {
                            onStepTarget(-1)
                        } label: {
                            Text("−")
                                .font(.system(size: 20 * fontScale, weight: .medium))
                                .foregroundStyle(tokens.accent)
                                .frame(minWidth: 40, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Text(en ? "Target \(targetText) °C" : "目标 \(targetText) °C")
                            .font(.system(size: 14 * fontScale, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(tokens.muted)
                            .lineLimit(1)

                        Button {
                            onStepTarget(1)
                        } label: {
                            Text("+")
                                .font(.system(size: 20 * fontScale, weight: .medium))
                                .foregroundStyle(tokens.accent)
                                .frame(minWidth: 40, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 288)

            Text(en ? "Pressure \(pressureText) bar" : "压力 \(pressureText) bar")
                .font(.system(size: 15 * fontScale, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(tokens.ink)

            Button {
                onToggleHeating()
            } label: {
                let label: String = {
                    switch heatingOn {
                    case .some(true): return en ? "Heating On" : "加热已开"
                    case .some(false): return en ? "Heating Off" : "加热已关"
                    case .none: return en ? "Heating --" : "加热待同步"
                    }
                }()
                Text(label)
                    .font(.system(size: 14 * fontScale, weight: .medium))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
                    .background(heatingOn == true ? tokens.activeFill : tokens.stableSurface)
                    .foregroundStyle(heatingOn == true ? tokens.accent : tokens.muted)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(heatingOn == true ? tokens.accent.opacity(0.35) : tokens.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - 4-Bar Segment Profile Mini-Chart (Matches .oh-stages on Home & Curve Cards)

struct CurveStagesMiniBarView: View {
    let curve: HoyiCurve
    let barColor: Color
    let lineColor: Color

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<4, id: \.self) { idx in
                    let ratio = stageRatio(idx)
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(barColor.opacity(idx < curve.segmentCount ? 0.78 : 0.16))
                                .frame(height: max(3, geo.size.height * CGFloat(ratio)))
                        }
                    }
                }
            }
            .frame(height: 28)
            Rectangle()
                .fill(lineColor)
                .frame(height: 1)
        }
    }

    private func stageRatio(_ index: Int) -> Double {
        guard index < curve.segmentCount, index < curve.targets.count else { return 0.08 }
        let raw = Double(curve.targets[index])
        let isFlow = curve.variableFlowLogic && (index > 0 || curve.firstSegmentFlowMode)
        let denom = isFlow ? 100.0 : 120.0
        return min(1.0, max(0.12, raw / denom))
    }
}

// MARK: - Pure Swift PKZIP Writer (Zero External Dependencies, Real .zip for History & Backup)

enum SimpleZipWriter {
    struct Entry {
        var filename: String
        var data: Data
    }

    static func buildZip(entries: [Entry]) -> Data {
        var out = Data()
        var centralDir = Data()
        var count: UInt16 = 0

        for entry in entries {
            guard let nameBytes = entry.filename.data(using: .utf8) else { continue }
            let localOffset = UInt32(out.count)
            let crc = computeCRC32(entry.data)
            let size = UInt32(entry.data.count)
            let nameLen = UInt16(nameBytes.count)

            // Local file header (0x04034b50)
            out.appendU32LE(0x04034b50)
            out.appendU16LE(20) // version needed
            out.appendU16LE(0x0800) // UTF-8 flag
            out.appendU16LE(0) // method 0 = STORE
            out.appendU16LE(0) // mod time
            out.appendU16LE(0x597B) // mod date
            out.appendU32LE(crc)
            out.appendU32LE(size)
            out.appendU32LE(size)
            out.appendU16LE(nameLen)
            out.appendU16LE(0)
            out.append(nameBytes)
            out.append(entry.data)

            // Central directory header (0x02014b50)
            centralDir.appendU32LE(0x02014b50)
            centralDir.appendU16LE(20)
            centralDir.appendU16LE(20)
            centralDir.appendU16LE(0x0800)
            centralDir.appendU16LE(0)
            centralDir.appendU16LE(0)
            centralDir.appendU16LE(0x597B)
            centralDir.appendU32LE(crc)
            centralDir.appendU32LE(size)
            centralDir.appendU32LE(size)
            centralDir.appendU16LE(nameLen)
            centralDir.appendU16LE(0)
            centralDir.appendU16LE(0)
            centralDir.appendU16LE(0)
            centralDir.appendU16LE(0)
            centralDir.appendU32LE(0)
            centralDir.appendU32LE(localOffset)
            centralDir.append(nameBytes)

            count &+= 1
        }

        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(centralDir.count)
        out.append(centralDir)

        // End of central directory (0x06054b50)
        out.appendU32LE(0x06054b50)
        out.appendU16LE(0)
        out.appendU16LE(0)
        out.appendU16LE(count)
        out.appendU16LE(count)
        out.appendU32LE(cdSize)
        out.appendU32LE(cdOffset)
        out.appendU16LE(0)
        return out
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { rawBuf -> UInt32 in
            let initial = crc32(0, nil, 0)
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return UInt32(initial) }
            return UInt32(crc32(initial, base, uInt(data.count)))
        }
    }
}

private extension Data {
    mutating func appendU16LE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
    mutating func appendU32LE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}

// MARK: - Brew Completion Feedback Audio Player (Bundled brew-feedback/* clips)

final class BrewFeedbackAudioManager {
    static let shared = BrewFeedbackAudioManager()
    static let clips: [(id: String, label: String, ext: String)] = [
        ("1", "提示音 1 (MP3)", "mp3"),
        ("2", "提示音 2 (MP3)", "mp3"),
        ("en_perfect_1", "Perfect 1", "wav"),
        ("en_perfect_2", "Perfect 2", "wav"),
        ("en_perfect_3", "Perfect 3", "wav"),
        ("en_perfect_4", "Perfect 4", "wav"),
        ("en_bravo_1", "Bravo 1", "wav"),
        ("en_bravo_2", "Bravo 2", "wav"),
        ("en_bravo_3", "Bravo 3", "wav"),
        ("en_bravo_4", "Bravo 4", "wav"),
        ("en_wow_1", "Wow 1", "wav"),
        ("en_wow_2", "Wow 2", "wav"),
        ("en_wow_3", "Wow 3", "wav"),
        ("en_wow_4", "Wow 4", "wav")
    ]

    private var player: AVAudioPlayer?

    func play(clipId: String) {
        stop()
        let entry = Self.clips.first { $0.id == clipId } ?? Self.clips[0]
        let url = Bundle.main.url(forResource: entry.id, withExtension: entry.ext)
            ?? Bundle.main.url(forResource: entry.id, withExtension: entry.ext, subdirectory: "brew-feedback")
        guard let audioUrl = url else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: audioUrl)
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            player = nil
        }
    }

    func stop() {
        player?.stop()
        player = nil
    }
}
