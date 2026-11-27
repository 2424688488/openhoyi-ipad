import SwiftUI
import Charts

/// Each measurement retains its real unit and scale; no weight/temperature normalization.
struct BrewTelemetryCharts: View {
    @EnvironmentObject var store: OpenHoyiStore
    let curve: HoyiCurve?
    let tokens: OhThemeTokens
    let fs: CGFloat
    @State private var individualMode = false
    @State private var visibleMetrics: Set<BrewPlotMetric> = [.pressure, .machineFlow, .weight]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.isExtracting ? store.tr("实时采样曲线", "Live Telemetry") : store.tr("实测曲线", "Measured Curves"))
                .font(.system(size: 17 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)

            Picker(store.tr("曲线查看方式", "Chart View"), selection: $individualMode) {
                Text(store.tr("实时总览", "Overview")).tag(false)
                Text(store.tr("单项详情", "Details")).tag(true)
            }
            .pickerStyle(.segmented)
            .font(.system(size: 14 * fs))

            if individualMode {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(BrewPlotMetric.allCases) { metric in
                    Button {
                        if visibleMetrics.contains(metric) {
                            if visibleMetrics.count > 1 { visibleMetrics.remove(metric) }
                        } else {
                            visibleMetrics.insert(metric)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: visibleMetrics.contains(metric) ? "checkmark.circle.fill" : "circle")
                            Text(metric.title(en: store.isEn))
                        }
                        .font(.system(size: 13 * fs, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(visibleMetrics.contains(metric) ? metric.color : tokens.muted)
                        .background(visibleMetrics.contains(metric) ? metric.color.opacity(0.1) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(visibleMetrics.contains(metric) ? .isSelected : [])
                }
            }

            ForEach(BrewPlotMetric.allCases.filter { visibleMetrics.contains($0) }) { metric in
                plot(metric)
            }
            } else {
                overview
            }
        }
        .padding(18)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }

    private var overview: some View {
        let primaryRange = overviewPrimaryRange
        let weightRange = BrewPlotMetric.weight.domain(samples: store.liveSamples)
        let reference = (referenceSegments(for: .pressure) + referenceSegments(for: .machineFlow)).sorted { $0.id < $1.id }
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading) {
                legend(store.tr("压力 bar", "Pressure · bar"), color: .orange)
                legend(store.tr("水流 mL/s", "Water Flow · mL/s"), color: .blue)
                legend(store.tr("液重 g（右轴）", "Weight · g (right)"), color: .green)
            }
            HStack {
                Text("bar · mL/s")
                Spacer()
                Text(store.tr("右轴：液重 g", "Right: Weight · g"))
            }
            .font(.system(size: 11 * fs)).foregroundStyle(tokens.muted)
            Chart {
                ForEach(store.liveSamples) { sample in
                    LineMark(x: .value("Time", sample.elapsedSec), y: .value("Pressure", sample.pressureBar), series: .value("Series", "pressure"))
                        .foregroundStyle(Color.orange).lineStyle(StrokeStyle(lineWidth: 2.5))
                    LineMark(x: .value("Time", sample.elapsedSec), y: .value("Water Flow", sample.machineFlowMlS), series: .value("Series", "flow"))
                        .foregroundStyle(Color.blue).lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Time", sample.elapsedSec), y: .value("Weight", mappedWeight(sample.scaleWeightG, primary: primaryRange, weight: weightRange)), series: .value("Series", "weight"))
                        .foregroundStyle(Color.green).lineStyle(StrokeStyle(lineWidth: 2))
                }
                ForEach(reference) { target in
                    LineMark(x: .value("Time", target.start), y: .value("Target", target.value), series: .value("Series", "target-\(target.id)"))
                        .foregroundStyle(tokens.muted).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    LineMark(x: .value("Time", target.end), y: .value("Target", target.value), series: .value("Series", "target-\(target.id)"))
                        .foregroundStyle(tokens.muted).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .font(.system(size: 11 * fs))
            .chartYScale(domain: primaryRange)
            .chartYAxis {
                AxisMarks(position: .leading)
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { axis in
                    AxisTick()
                    AxisValueLabel {
                        if let y = axis.as(Double.self) {
                            Text(String(format: "%.0f", unmappedWeight(y, primary: primaryRange, weight: weightRange)))
                                .foregroundStyle(Color.green)
                        }
                    }
                }
            }
            .chartXAxisLabel(store.tr("时间（秒）", "Time (seconds)"))
            .frame(height: 360)
            if !reference.isEmpty {
                Text(store.tr("虚线为目标参考，分段时间为估算；实测曲线使用实时采样。", "Dashed targets use estimated segment timing; measured lines use live samples."))
                    .font(.system(size: 11 * fs)).foregroundStyle(tokens.muted)
            }
        }
    }

    private func legend(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var overviewPrimaryRange: ClosedRange<Double> {
        let data = store.liveSamples.flatMap { [$0.pressureBar, $0.machineFlowMlS] }
        let targets = (referenceSegments(for: .pressure) + referenceSegments(for: .machineFlow)).map(\.value)
        let finite = (data + targets).filter(\.isFinite)
        let lower = min(0, finite.min() ?? 0)
        let upper = max(12, finite.max() ?? 12)
        return lower...(upper + max(0.5, (upper - lower) * 0.05))
    }

    private func mappedWeight(_ grams: Double, primary: ClosedRange<Double>, weight: ClosedRange<Double>) -> Double {
        primary.lowerBound + (grams - weight.lowerBound) / (weight.upperBound - weight.lowerBound) * (primary.upperBound - primary.lowerBound)
    }

    private func unmappedWeight(_ ordinate: Double, primary: ClosedRange<Double>, weight: ClosedRange<Double>) -> Double {
        weight.lowerBound + (ordinate - primary.lowerBound) / (primary.upperBound - primary.lowerBound) * (weight.upperBound - weight.lowerBound)
    }

    private func plot(_ metric: BrewPlotMetric) -> some View {
        let targets = referenceSegments(for: metric)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(metric.title(en: store.isEn)) · \(metric.unit)")
                    .font(.system(size: 14 * fs, weight: .semibold))
                    .foregroundStyle(metric.color)
                Spacer(minLength: 0)
                if !targets.isEmpty {
                    Text(store.tr("虚线：目标参考，时间为估算", "Dashed: target, estimated timing"))
                        .font(.system(size: 11 * fs)).foregroundStyle(tokens.muted)
                }
            }
            Chart {
                ForEach(store.liveSamples) { sample in
                if sample.elapsedSec.isFinite && metric.value(sample).isFinite {
                    LineMark(x: .value("Time", sample.elapsedSec), y: .value(metric.unit, metric.value(sample)))
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                }
                ForEach(targets) { target in
                    LineMark(x: .value("Time", target.start), y: .value(metric.unit, target.value), series: .value("Target", target.id))
                        .foregroundStyle(tokens.muted).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    LineMark(x: .value("Time", target.end), y: .value(metric.unit, target.value), series: .value("Target", target.id))
                        .foregroundStyle(tokens.muted).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .chartYScale(domain: metric.domain(samples: store.liveSamples, referenceValues: targets.map(\.value)))
            .chartXAxisLabel(store.tr("时间（秒）", "Time (seconds)"))
            .frame(height: 160)
            .overlay {
                if store.liveSamples.isEmpty && targets.isEmpty {
                    Text(store.tr("开始萃取后显示实测曲线", "Measured data appears when brewing starts"))
                        .font(.system(size: 13 * fs))
                        .foregroundStyle(tokens.muted)
                }
            }
        }
        .padding(.vertical, 6)
    }
    private func referenceSegments(for metric: BrewPlotMetric) -> [BrewTargetReference] {
        guard let curve, metric == .pressure || metric == .machineFlow else { return [] }
        var elapsed = Double(max(0, curve.preinfusionSeconds))
        var segments: [BrewTargetReference] = []
        let count = min(curve.segmentCount, min(curve.targets.count, curve.segmentFlowMl.count))
        guard count > 0 else { return [] }
        for index in 0..<count {
            let flowMode = curve.variableFlowLogic && (index > 0 || curve.firstSegmentFlowMode)
            let duration = index == 0 && curve.firstDurationSeconds > 0
                ? Double(curve.firstDurationSeconds)
                : max(Double(curve.segmentFlowMl[index]) / 3.2, 4)
            if (metric == .machineFlow && flowMode) || (metric == .pressure && !flowMode) {
                segments.append(BrewTargetReference(id: index, start: elapsed, end: elapsed + duration, value: Double(curve.targets[index]) / 10))
            }
            elapsed += duration
        }
        return segments
    }
}

private struct BrewTargetReference: Identifiable {
    let id: Int
    let start: Double
    let end: Double
    let value: Double
}

enum BrewPlotMetric: String, CaseIterable, Identifiable {
    case pressure, machineFlow, weight, temperature, totalWater, scaleFlow
    var id: String { rawValue }

    func title(en: Bool) -> String {
        switch self {
        case .pressure: return en ? "Pressure" : "冲泡压力"
        case .machineFlow: return en ? "Water Flow" : "水流速"
        case .weight: return en ? "Cup Weight" : "液重"
        case .temperature: return en ? "Water Temperature" : "冲泡水温"
        case .totalWater: return en ? "Total Water" : "累计水量"
        case .scaleFlow: return en ? "Scale Flow" : "秤流速"
        }
    }

    var unit: String {
        switch self {
        case .pressure: return "bar"
        case .machineFlow: return "mL/s"
        case .weight: return "g"
        case .temperature: return "°C"
        case .totalWater: return "mL"
        case .scaleFlow: return "g/s"
        }
    }

    var color: Color {
        switch self {
        case .pressure: return .orange
        case .machineFlow: return .blue
        case .weight: return .green
        case .temperature: return .red
        case .totalWater: return .teal
        case .scaleFlow: return .purple
        }
    }

    func value(_ sample: ExtractionSample) -> Double {
        switch self {
        case .pressure: return sample.pressureBar
        case .machineFlow: return sample.machineFlowMlS
        case .weight: return sample.scaleWeightG
        case .temperature: return sample.brewTempC
        case .totalWater: return sample.totalWaterMl
        case .scaleFlow: return sample.scaleFlowGS
        }
    }

    func domain(samples: [ExtractionSample], referenceValues: [Double] = []) -> ClosedRange<Double> {
        let values = (samples.map { value($0) } + referenceValues).filter(\.isFinite)
        let floor: Double
        let ceiling: Double
        switch self {
        case .pressure: floor = 0; ceiling = 12
        case .machineFlow, .scaleFlow: floor = 0; ceiling = 5
        case .weight, .totalWater: floor = 0; ceiling = 50
        case .temperature: floor = 70; ceiling = 105
        }
        let minimum = min(values.min() ?? floor, floor)
        let maximum = max(values.max() ?? ceiling, ceiling)
        let margin = max((maximum - minimum) * 0.08, 0.5)
        return (minimum < floor ? minimum - margin : minimum)...(maximum + margin)
    }
}
