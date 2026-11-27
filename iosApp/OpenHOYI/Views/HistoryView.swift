import SwiftUI
import Charts
import UniformTypeIdentifiers

struct HistoryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var tab: String = "native"
    @State private var selectedNativeId: String? = nil
    @State private var selectedLegacyId: String? = nil
    @State private var showImporter = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Picker("历史来源", selection: $tab) {
                        Text("本机萃取 (\(store.history.count))").tag("native")
                        Text("旧版历史 (\(store.legacyHistory.count))").tag("legacy")
                        Text("旧版曲线 (\(store.legacyCurves?.curves.count ?? 0))").tag("legacyCurves")
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal)
                .padding(.top, 12)

                HStack {
                    Button {
                        showImporter = true
                    } label: {
                        Label("导入旧版 JSON", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)

                    if let exportUrl = store.exportHistoryJsonURL() {
                        ShareLink(item: exportUrl) {
                            Label("导出本机历史", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .padding(.horizontal)

                if tab == "native" {
                    List(store.history, selection: $selectedNativeId) { rec in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(rec.curveName).font(.headline)
                                Spacer()
                                Text("\(rec.durationSec)s").font(.caption.monospacedDigit())
                            }
                            Text("\(rec.createdAt.formatted(date: .abbreviated, time: .shortened)) · 峰值 \(String(format: "%.1f", rec.peakPressureBar))bar · \(String(format: "%.1f", rec.finalWeightG))g")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .tag(rec.id)
                    }
                    .listStyle(.insetGrouped)
                } else if tab == "legacy" {
                    List(store.legacyHistory, selection: $selectedLegacyId) { shot in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(shot.profileName).font(.headline)
                                Spacer()
                                Text("\(shot.durationSec)s").font(.caption.monospacedDigit())
                            }
                            Text("\(shot.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(shot.points.count) 采样点 · 只读")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .tag(shot.id)
                    }
                    .listStyle(.insetGrouped)
                } else {
                    List(store.legacyCurves?.curves ?? []) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline)
                            Text("槽位 #\(item.index + 1) · \(item.category.isEmpty ? "未分类" : item.category) · \(item.temperatureC.map { "\($0)°C" } ?? "-") · \(item.waterMl.map { "\($0)ml" } ?? "-")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .frame(minWidth: 360, idealWidth: 420, maxWidth: 460)

            Divider()

            ScrollView {
                if tab == "native", let rec = store.history.first(where: { $0.id == selectedNativeId }) ?? store.history.first {
                    nativeShotDetail(rec)
                } else if tab == "legacy", let shot = store.legacyHistory.first(where: { $0.id == selectedLegacyId }) ?? store.legacyHistory.first {
                    legacyShotDetail(shot)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("暂无可展示的萃取详情，完成一次萃取或导入旧版 JSON 后可在此复盘。")
                            .foregroundStyle(.secondary)
                    }
                    .padding(60)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                store.importLegacyFile(url: url)
            }
        }
    }

    @ViewBuilder
    private func nativeShotDetail(_ rec: ExtractionRecord) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rec.curveName).font(.title2.bold())
                    Text(rec.createdAt.formatted(date: .long, time: .standard))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(rec.durationSec)s · \(String(format: "%.1f", rec.finalWeightG))g")
                    .font(.title3.bold().monospacedDigit())
            }

            Chart {
                ForEach(rec.samples) { s in
                    LineMark(x: .value("时间", s.elapsedSec), y: .value("压力", s.pressureBar), series: .value("指标", "压力"))
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    LineMark(x: .value("时间", s.elapsedSec), y: .value("流速", s.machineFlowMlS), series: .value("指标", "流速"))
                        .foregroundStyle(.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("时间", s.elapsedSec), y: .value("液重/10", s.scaleWeightG / 10.0), series: .value("指标", "液重/10"))
                        .foregroundStyle(.green)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }
            .frame(height: 300)
            .padding()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            HStack(spacing: 20) {
                Label("峰值压力 \(String(format: "%.1f", rec.peakPressureBar)) bar", systemImage: "gauge")
                Label("平均水温 \(String(format: "%.1f", rec.avgTempC)) °C", systemImage: "thermometer")
                Label("总出水量 \(String(format: "%.1f", rec.totalWaterMl)) ml", systemImage: "drop.fill")
            }
            .font(.subheadline)

            if let review = rec.aiReview {
                VStack(alignment: .leading, spacing: 8) {
                    Label("HOYI.AI 萃取评价", systemImage: "sparkles")
                        .font(.headline)
                    Text(review).font(.subheadline)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            if let idx = store.history.firstIndex(where: { $0.id == rec.id }) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("个人品鉴笔记").font(.headline)
                    TextEditor(text: Binding(
                        get: { store.history[idx].notes },
                        set: { store.history[idx].notes = $0; store.persistState() }
                    ))
                    .frame(height: 100)
                    .padding(6)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(24)
    }

    @ViewBuilder
    private func legacyShotDetail(_ shot: LegacyShotRecord) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("\(shot.profileName)（旧版只读历史）").font(.title2.bold())
            Text("\(shot.createdAt.formatted(date: .long, time: .standard)) · \(shot.durationSec) 秒 · \(shot.points.count) 点")
                .font(.caption)
                .foregroundStyle(.secondary)

            Chart {
                ForEach(Array(shot.points.enumerated()), id: \.offset) { _, pt in
                    LineMark(x: .value("时间", pt.seconds), y: .value("压力", pt.pressureBar), series: .value("指标", "压力"))
                        .foregroundStyle(.orange)
                    LineMark(x: .value("时间", pt.seconds), y: .value("流速", pt.waterFlow), series: .value("指标", "流速"))
                        .foregroundStyle(.blue)
                }
            }
            .frame(height: 300)
            .padding()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(24)
    }
}
