import SwiftUI
import Charts

struct BrewWorkbenchView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var selectedSlotIndex: Int = 0

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 820
            ScrollView {
                if isWide {
                    HStack(alignment: .top, spacing: 20) {
                        telemetryCanvas
                            .frame(maxWidth: .infinity)
                        controlInspector
                            .frame(width: 360)
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 20) {
                        telemetryCanvas
                        controlInspector
                    }
                    .padding(16)
                }
            }
        }
    }

    private var telemetryCanvas: some View {
        VStack(spacing: 16) {
            // 4 Large 12.9" iPad Pro Telemetry Metric Cards
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                MetricTile(title: "萃取压力", value: String(format: "%.1f", store.brewPressureBar), unit: "bar", color: .orange)
                MetricTile(title: "冲煮温度", value: String(format: "%.1f", store.brewTempC), unit: "°C", color: .red)
                MetricTile(title: "水流 / 秤流速", value: String(format: "%.1f / %.1f", store.machineFlowMlS, store.scaleFlowGS), unit: "ml/s · g/s", color: .blue)
                MetricTile(title: "液重 / 时长", value: String(format: "%.1fg · %ds", store.scaleWeightG, Int(store.elapsedSec)), unit: "累计 \(String(format: "%.0f", store.totalWaterMl)) ml", color: .green)
            }

            // Large Real-Time Multi-Series Extraction Chart
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.isExtracting ? "实时萃取曲线（进行中）" : "萃取曲线监视器")
                        .font(.title3.bold())
                    Spacer()
                    HStack(spacing: 14) {
                        LegendDot(color: .orange, text: "压力 (bar)")
                        LegendDot(color: .blue, text: "流速 (ml/s)")
                        LegendDot(color: .green, text: "液重 (g/10)")
                    }
                    .font(.caption)
                }

                if store.liveSamples.isEmpty, let curve = store.activeCurve {
                    let preview = curve.previewPoints()
                    Chart {
                        ForEach(Array(preview.enumerated()), id: \.offset) { _, pt in
                            LineMark(
                                x: .value("时间 (s)", pt.x),
                                y: .value("目标", pt.y)
                            )
                            .foregroundStyle(store.appearance.palette.accentColor)
                            .lineStyle(StrokeStyle(lineWidth: 3, dash: [6, 4]))
                        }
                    }
                    .chartYScale(domain: 0...12)
                    .frame(height: 360)
                    .overlay(alignment: .topTrailing) {
                        Text("目标曲线预览：\(curve.name)")
                            .font(.caption.bold())
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                } else {
                    Chart {
                        ForEach(store.liveSamples) { s in
                            LineMark(
                                x: .value("时间 (s)", s.elapsedSec),
                                y: .value("压力", s.pressureBar),
                                series: .value("指标", "压力")
                            )
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 3))

                            LineMark(
                                x: .value("时间 (s)", s.elapsedSec),
                                y: .value("流速", s.machineFlowMlS),
                                series: .value("指标", "流速")
                            )
                            .foregroundStyle(.blue)
                            .lineStyle(StrokeStyle(lineWidth: 2))

                            LineMark(
                                x: .value("时间 (s)", s.elapsedSec),
                                y: .value("液重", s.scaleWeightG / 10.0),
                                series: .value("指标", "液重/10")
                            )
                            .foregroundStyle(.green)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                    }
                    .chartYScale(domain: 0...12)
                    .frame(height: 360)
                }
            }
            .padding(18)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            // Secondary Machine Status Row
            HStack(spacing: 14) {
                Label("蒸汽锅炉 \(String(format: "%.1f", store.steamTempC))°C / \(String(format: "%.1f", store.steamPressureBar)) bar", systemImage: "smoke.fill")
                Spacer()
                Label("累计杯数 \(store.machineSettings.cupCount)", systemImage: "number")
                if store.alarmBits != 0 {
                    Label("告警位: 0x\(String(store.alarmBits, radix: 16))", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            .font(.subheadline)
            .padding(14)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var controlInspector: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("首页 5 快捷槽位")
                .font(.headline)

            VStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { idx in
                    let cid = idx < store.quickSlotIds.count ? store.quickSlotIds[idx] : "factory-v3-001"
                    let curve = store.allCurves.first { $0.id == cid }
                    let isSelected = store.activeCurveId == cid
                    Button {
                        selectedSlotIndex = idx
                        store.activeCurveId = cid
                        store.persistState()
                    } label: {
                        HStack {
                            Text("槽位 \(idx + 1)")
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(isSelected ? Color.white.opacity(0.25) : Color.secondary.opacity(0.15))
                                .clipShape(Capsule())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(curve?.name ?? cid)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                if let c = curve {
                                    Text("\(c.temperatureC)°C · \(c.flowMl)ml · \(c.variableFlowLogic ? "变流" : "变压")")
                                        .font(.caption2)
                                        .opacity(0.8)
                                }
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(isSelected ? store.appearance.palette.accentColor : Color.secondary.opacity(0.10))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let curve = store.activeCurve {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前配方参数").font(.headline)
                    Text(curve.name).font(.subheadline.bold())
                    Text("温度 \(curve.temperatureC)°C · 上限 \(curve.flowMl)ml · 预浸 \(curve.preinfusionSeconds)s · \(curve.segmentCount) 段")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !curve.tips.isEmpty {
                        Text(curve.tips)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.thinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            // Primary Start / Stop Action
            if store.isExtracting {
                Button(role: .destructive) {
                    store.stopExtraction(slot: 7)
                } label: {
                    Label("手动停止萃取", systemImage: "stop.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    store.startExtraction(slot: 7)
                } label: {
                    Label("开始萃取", systemImage: "play.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.isCoffeeReady)
            }

            Text("安全提示：启动指令受 KMP protocol-core 固件与配方安全门禁校验；实机试用请全程人工看守。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let unit: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct LegendDot: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }
}
