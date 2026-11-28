import SwiftUI
import Charts
import UniformTypeIdentifiers

struct HistoryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var mode: String = "native" // native | compare | legacy
    @State private var selectedShotId: String? = nil
    @State private var compareCupAId: String? = nil
    @State private var compareCupBId: String? = nil
    @State private var selectedLegacyId: String? = nil
    @State private var showImporter = false

    @State private var showPressure = true
    @State private var showMachineFlow = true
    @State private var showWeight = true
    @State private var showScaleFlow = false
    @State private var showTemp = false

    private var selectedNativeShot: ExtractionRecord? {
        store.history.first { $0.id == selectedShotId } ?? store.history.first
    }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        GeometryReader { geometry in
        let wide = geometry.size.width >= 900
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            // Left List Column
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach([
                        ("native", store.tr("本机记录 (\(store.history.count))", "Shots (\(store.history.count))")),
                        ("compare", store.tr("双杯对比", "Compare")),
                        ("legacy", store.tr("旧版只读 (\(store.legacyHistory.count))", "Legacy (\(store.legacyHistory.count))"))
                    ], id: \.0) { seg in
                        let active = mode == seg.0
                        Button {
                            mode = seg.0
                        } label: {
                            Text(seg.1)
                                .font(.system(size: 13 * fs, weight: active ? .bold : .medium))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(active ? tokens.activeFill : tokens.stableSurface)
                                .foregroundStyle(active ? tokens.accent : tokens.muted)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? tokens.accent : tokens.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // Import & ZIP Export Toolbar
                HStack(spacing: 10) {
                    Button {
                        showImporter = true
                    } label: {
                        Label(store.tr("导入文件", "Import"), systemImage: "square.and.arrow.down")
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.ink)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if let zipUrl = store.exportHistoryZipURL() {
                        ShareLink(item: zipUrl) {
                            Label(store.tr("导出 ZIP", "Export ZIP"), systemImage: "doc.zipper")
                                .font(.system(size: 13 * fs, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                if mode == "legacy" {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(store.legacyHistory) { shot in
                                let active = (selectedLegacyId ?? store.legacyHistory.first?.id) == shot.id
                                Button {
                                    selectedLegacyId = shot.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(shot.profileName).font(.system(size: 15 * fs, weight: .bold)).foregroundStyle(tokens.ink)
                                            Spacer()
                                            Text("\(shot.durationSec)s").font(.system(size: 13 * fs)).monospacedDigit().foregroundStyle(tokens.accent)
                                        }
                                        Text("\(shot.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(shot.points.count) 点 · 只读")
                                            .font(.system(size: 12 * fs))
                                            .foregroundStyle(tokens.muted)
                                    }
                                    .padding(12)
                                    .background(active ? tokens.activeFill : tokens.stableSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? tokens.accent : tokens.line, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(store.history) { rec in
                                let active = selectedNativeShot?.id == rec.id
                                Button {
                                    if mode == "compare" {
                                        if compareCupAId == nil || compareCupAId == rec.id {
                                            compareCupAId = rec.id
                                        } else {
                                            compareCupBId = rec.id
                                        }
                                    } else {
                                        selectedShotId = rec.id
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(rec.curveName)
                                                .font(.system(size: 15 * fs, weight: .bold))
                                                .foregroundStyle(tokens.ink)
                                                .lineLimit(1)
                                            Spacer()
                                            if mode == "compare" {
                                                if compareCupAId == rec.id {
                                                    Text("A").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2).background(Color.orange).foregroundStyle(.white).clipShape(Capsule())
                                                } else if compareCupBId == rec.id {
                                                    Text("B").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2).background(tokens.plotBlue).foregroundStyle(.white).clipShape(Capsule())
                                                }
                                            }
                                            Text("\(rec.durationSec)s")
                                                .font(.system(size: 13 * fs, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(tokens.accent)
                                        }
                                        HStack {
                                            Text(rec.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            Spacer()
                                            Text("峰值 \(String(format: "%.1f", rec.peakPressureBar))bar · \(String(format: "%.1f", rec.finalWeightG))g")
                                                .monospacedDigit()
                                        }
                                        .font(.system(size: 12 * fs))
                                        .foregroundStyle(tokens.muted)
                                    }
                                    .padding(12)
                                    .background(active && mode == "native" ? tokens.activeFill : tokens.stableSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(active && mode == "native" ? tokens.accent : tokens.line, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                }
            }
            .frame(width: wide ? 396 : nil)
            .frame(maxWidth: wide ? nil : .infinity)
            .frame(height: wide ? nil : min(340, geometry.size.height * 0.4))
            .background(tokens.paper)
            .overlay(alignment: .trailing) {
                Rectangle().fill(tokens.line).frame(width: 1)
            }

            // Right Detail / Comparison Column
            ScrollView {
                if mode == "compare" {
                    twoCupCompareView(tokens: tokens, fs: fs)
                } else if mode == "legacy", let shot = store.legacyHistory.first(where: { $0.id == selectedLegacyId }) ?? store.legacyHistory.first {
                    legacyShotDetailView(shot, tokens: tokens, fs: fs)
                } else if let rec = selectedNativeShot {
                    nativeShotDetailView(rec, tokens: tokens, fs: fs)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 42))
                            .foregroundStyle(tokens.muted)
                        Text(store.tr("完成萃取或导入历史后可在此查看复盘曲线与双杯对比", "Complete a shot or import history to review curves"))
                            .font(.system(size: 15 * fs))
                            .foregroundStyle(tokens.muted)
                    }
                    .padding(60)
                }
            }
            .frame(maxWidth: .infinity)
        }
        }
        .onAppear {
            if compareCupAId == nil { compareCupAId = store.history.first?.id }
            if compareCupBId == nil && store.history.count > 1 { compareCupBId = store.history[1].id }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                store.importLegacyOrBackupFile(url: url)
            }
        }
    }

    private func nativeShotDetailView(_ rec: ExtractionRecord, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(rec.curveName)
                            .font(.system(size: 24 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        if rec.isManualPassive {
                            Text(store.tr("拨杆手动", "Manual Lever"))
                                .font(.system(size: 12 * fs, weight: .bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.16))
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                        }
                    }
                    Text("\(rec.createdAt.formatted(date: .long, time: .standard))\(rec.beanName.map { " · 咖啡豆：\($0)" } ?? "")")
                        .font(.system(size: 13 * fs))
                        .foregroundStyle(tokens.muted)
                }
                Spacer()
                Text("\(rec.durationSec)s · \(String(format: "%.1f", rec.finalWeightG)) g")
                    .font(.system(size: 24 * fs, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tokens.accent)
            }

            if rec.outcomeUnknown {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(store.tr("本杯结束通讯曾中断，记录基于已接收采样生成", "Shot ended while link was uncertain"))
                        .font(.system(size: 13 * fs, weight: .semibold))
                        .foregroundStyle(tokens.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if !rec.tareBaselineConfirmed && rec.rawEndScaleG > 0 {
                Text(store.tr("注：本杯秤读数未经启动前自动去皮校准（原始终点秤重 \(String(format: "%.1f", rec.rawEndScaleG)) g）",
                              "Note: Scale weight was not pre-tare calibrated"))
                    .font(.system(size: 12 * fs))
                    .foregroundStyle(tokens.muted)
            }

            // Summary Tiles
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                summaryTile(store.tr("峰值压力", "Peak Pressure"), "\(String(format: "%.1f", rec.peakPressureBar)) bar", tokens: tokens, fs: fs)
                summaryTile(store.tr("平均水温", "Avg Temp"), "\(String(format: "%.1f", rec.avgTempC)) °C", tokens: tokens, fs: fs)
                summaryTile(store.tr("总出水量", "Total Water"), "\(String(format: "%.1f", rec.totalWaterMl)) mL", tokens: tokens, fs: fs)
                summaryTile(store.tr("粉液信息", "Dose / Yield"),
                            rec.beanDoseMg != nil ? "\(String(format: "%.1f", Double(rec.beanDoseMg!) / 1000.0))g → \(String(format: "%.1f", rec.finalWeightG))g" : "\(String(format: "%.1f", rec.finalWeightG)) g",
                            tokens: tokens, fs: fs)
            }

            // Interactive Series Toggles + Replay Chart
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        seriesToggle(store.tr("压力 bar", "Pressure"), isOn: $showPressure, color: .orange, tokens: tokens, fs: fs)
                        seriesToggle(store.tr("水流速 mL/s", "Machine Flow"), isOn: $showMachineFlow, color: tokens.plotBlue, tokens: tokens, fs: fs)
                        seriesToggle(store.tr("液重 g/10", "Weight/10"), isOn: $showWeight, color: tokens.ring, tokens: tokens, fs: fs)
                        seriesToggle(store.tr("秤流速 g/s", "Scale Flow"), isOn: $showScaleFlow, color: .purple, tokens: tokens, fs: fs)
                        seriesToggle(store.tr("水温 °C/10", "Temp/10"), isOn: $showTemp, color: .red, tokens: tokens, fs: fs)
                    }
                }

                Chart {
                    ForEach(rec.samples) { s in
                        if showPressure {
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.pressureBar), series: .value("s", "P"))
                                .foregroundStyle(Color.orange)
                                .lineStyle(StrokeStyle(lineWidth: 2.6))
                        }
                        if showMachineFlow {
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.machineFlowMlS), series: .value("s", "MF"))
                                .foregroundStyle(tokens.plotBlue)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                        if showWeight {
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.scaleWeightG / 10.0), series: .value("s", "W"))
                                .foregroundStyle(tokens.ring)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                        if showScaleFlow {
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.scaleFlowGS), series: .value("s", "SF"))
                                .foregroundStyle(Color.purple)
                                .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
                        }
                        if showTemp {
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.brewTempC / 10.0), series: .value("s", "T"))
                                .foregroundStyle(Color.red)
                                .lineStyle(StrokeStyle(lineWidth: 1.8))
                        }
                    }
                }
                .frame(height: 300)
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            if !rec.samples.isEmpty {
                Button { store.requestShotReview(shotId: rec.id) } label: {
                    Label(store.tr("在 HOYI.AI 评价本杯", "Review This Shot in HOYI.AI"), systemImage: "sparkles")
                        .font(.system(size: 16 * fs, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .tint(tokens.accent)
                .disabled(store.isAiSending)
            }

            if let review = rec.aiReview {
                VStack(alignment: .leading, spacing: 8) {
                    Label("HOYI.AI 本杯复盘建议", systemImage: "sparkles")
                        .font(.system(size: 16 * fs, weight: .bold))
                        .foregroundStyle(tokens.accent)
                    Text(review)
                        .font(.system(size: 14 * fs))
                        .foregroundStyle(tokens.ink)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tokens.activeFill)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            if let idx = store.history.firstIndex(where: { $0.id == rec.id }) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(store.tr("风味评分与品鉴笔记", "Rating & Tasting Notes"))
                            .font(.system(size: 16 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(1...5, id: \.self) { star in
                                Button {
                                    store.history[idx].rating = star
                                    store.persistState()
                                } label: {
                                    Image(systemName: star <= store.history[idx].rating ? "star.fill" : "star")
                                        .font(.system(size: 18 * fs))
                                        .foregroundStyle(star <= store.history[idx].rating ? Color.orange : tokens.muted)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    TextEditor(text: Binding(
                        get: { store.history[idx].notes },
                        set: { store.history[idx].notes = $0; store.persistState() }
                    ))
                    .font(.system(size: 14 * fs))
                    .frame(height: 96)
                    .padding(8)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                }
                .padding(18)
                .background(tokens.paper)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
            }
        }
        .padding(24)
    }

    private func twoCupCompareView(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let cupA = store.history.first { $0.id == compareCupAId } ?? store.history.first
        let cupB = store.history.first { $0.id == compareCupBId } ?? (store.history.count > 1 ? store.history[1] : store.history.first)

        return VStack(alignment: .leading, spacing: 18) {
            Text(store.tr("双杯叠加曲线对比（在左侧点击记录切换 A / B 杯）", "Two-Cup Overlay Comparison"))
                .font(.system(size: 22 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)

            if let a = cupA, let b = cupB {
                HStack(spacing: 14) {
                    summaryTile("A 杯：\(a.curveName)", "\(a.durationSec)s · 峰值 \(String(format: "%.1f", a.peakPressureBar))bar · \(String(format: "%.1f", a.finalWeightG))g", tokens: tokens, fs: fs)
                    summaryTile("B 杯：\(b.curveName)", "\(b.durationSec)s · 峰值 \(String(format: "%.1f", b.peakPressureBar))bar · \(String(format: "%.1f", b.finalWeightG))g", tokens: tokens, fs: fs)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(store.tr("实线 = A 杯（橙色压力 / 绿色液重） · 虚线 = B 杯（蓝色压力 / 紫色液重）", "Solid = Cup A · Dashed = Cup B"))
                        .font(.system(size: 13 * fs))
                        .foregroundStyle(tokens.muted)

                    Chart {
                        ForEach(a.samples) { s in
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.pressureBar), series: .value("c", "AP"))
                                .foregroundStyle(Color.orange)
                                .lineStyle(StrokeStyle(lineWidth: 2.8))
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.scaleWeightG / 10.0), series: .value("c", "AW"))
                                .foregroundStyle(tokens.ring)
                                .lineStyle(StrokeStyle(lineWidth: 2.2))
                        }
                        ForEach(b.samples) { s in
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.pressureBar), series: .value("c", "BP"))
                                .foregroundStyle(tokens.plotBlue)
                                .lineStyle(StrokeStyle(lineWidth: 2.4, dash: [6, 4]))
                            LineMark(x: .value("t", s.elapsedSec), y: .value("v", s.scaleWeightG / 10.0), series: .value("c", "BW"))
                                .foregroundStyle(Color.purple)
                                .lineStyle(StrokeStyle(lineWidth: 2.0, dash: [6, 4]))
                        }
                    }
                    .frame(height: 340)
                }
                .padding(18)
                .background(tokens.stableSurface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
            } else {
                Text(store.tr("至少需要 1–2 条本机萃取记录即可进行叠加对比", "Record at least two shots to compare"))
                    .foregroundStyle(tokens.muted)
            }
        }
        .padding(24)
    }

    private func legacyShotDetailView(_ shot: LegacyShotRecord, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(shot.profileName) · \(store.tr("旧版只读历史", "Legacy Read-Only"))")
                .font(.system(size: 22 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)
            Text("\(shot.createdAt.formatted(date: .long, time: .standard)) · \(shot.durationSec)s · \(shot.points.count) 采样点")
                .font(.system(size: 13 * fs))
                .foregroundStyle(tokens.muted)

            Chart {
                ForEach(Array(shot.points.enumerated()), id: \.offset) { _, pt in
                    LineMark(x: .value("t", pt.seconds), y: .value("v", pt.pressureBar), series: .value("s", "P"))
                        .foregroundStyle(Color.orange)
                    LineMark(x: .value("t", pt.seconds), y: .value("v", pt.waterFlow), series: .value("s", "F"))
                        .foregroundStyle(tokens.plotBlue)
                }
            }
            .frame(height: 300)
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
        .padding(24)
    }

    private func summaryTile(_ title: String, _ value: String, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
            Text(value).font(.system(size: 16 * fs, weight: .bold)).monospacedDigit().foregroundStyle(tokens.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
    }

    private func seriesToggle(_ label: String, isOn: Binding<Bool>, color: Color, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 6) {
                Circle().fill(isOn.wrappedValue ? color : tokens.muted.opacity(0.4)).frame(width: 8, height: 8)
                Text(label).font(.system(size: 12 * fs, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(isOn.wrappedValue ? color.opacity(0.14) : tokens.paper)
            .foregroundStyle(isOn.wrappedValue ? tokens.ink : tokens.muted)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isOn.wrappedValue ? color : tokens.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
