import SwiftUI
import Charts

struct BrewWorkbenchView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var useWeightStop: Bool = true
    @State private var showStartConfirm: Bool = false

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale
        let curve = store.activeCurve

        VStack(spacing: 0) {
            GeometryReader { geo in
                let isWide = geo.size.width >= 820
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Top Header + Live Timer Hero
                        HStack(alignment: .center, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(store.tr("实时萃取工作台", "Live Brew Workbench"))
                                        .font(.system(size: 22 * fs, weight: .bold))
                                        .foregroundStyle(tokens.ink)
                                    statusBadge(tokens: tokens, fs: fs)
                                }
                                Text(curve != nil
                                     ? "\(curve!.name) · \(curve!.temperatureC)°C · \(curve!.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure")) · \(store.tr("上限", "Max")) \(curve!.flowMl)mL"
                                     : store.tr("请选择萃取曲线", "Select a curve"))
                                    .font(.system(size: 14 * fs, weight: .medium))
                                    .foregroundStyle(tokens.muted)
                            }
                            Spacer()

                            // Big Tabular Timer
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(formattedTimer(store.elapsedSec))
                                    .font(.system(size: 40 * fs, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(store.isExtracting ? tokens.accent : tokens.ink)
                                Text(store.scaleAutoTimerText)
                                    .font(.system(size: 12 * fs, weight: .medium))
                                    .foregroundStyle(tokens.muted)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(tokens.stableSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
                        }

                        if store.outcomeWasUnknown || store.extractionState == "OUTCOME_UNKNOWN" {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                Text(store.tr("萃取结束状态未确认，请立即在咖啡机旁检查是否已停水，必要时点击下方红色「立即停止」。", "Extraction outcome unconfirmed — check machine immediately or tap Stop."))
                                    .font(.system(size: 14 * fs, weight: .semibold))
                                    .foregroundStyle(tokens.ink)
                                Spacer()
                            }
                            .padding(14)
                            .background(tokens.stableSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.red.opacity(0.7), lineWidth: 1.4))
                        }

                        if isWide {
                            HStack(alignment: .top, spacing: 18) {
                                telemetryStage(tokens: tokens, fs: fs, curve: curve)
                                    .frame(maxWidth: .infinity)
                                preparationSidebar(tokens: tokens, fs: fs, curve: curve)
                                    .frame(width: 344)
                            }
                        } else {
                            VStack(spacing: 18) {
                                telemetryStage(tokens: tokens, fs: fs, curve: curve)
                                preparationSidebar(tokens: tokens, fs: fs, curve: curve)
                            }
                        }
                    }
                    .padding(22)
                }
            }

            // Fixed Bottom Primary Action Bar (>= 54pt touch target, Coral-Red Stop vs Confirmed Start)
            bottomControlBar(tokens: tokens, fs: fs, curve: curve)
        }
        .onAppear {
            if let c = store.activeCurve {
                useWeightStop = c.weightTenthsGram > 0
            }
        }
        .onChange(of: store.activeCurveId) { _ in
            if let c = store.activeCurve {
                useWeightStop = c.weightTenthsGram > 0
            }
        }
        .confirmationDialog(
            store.tr("确认启动咖啡机萃取？", "Confirm Starting Extraction?"),
            isPresented: $showStartConfirm,
            titleVisibility: .visible
        ) {
            if let c = curve {
                let modeLabel = (useWeightStop && c.weightTenthsGram > 0)
                    ? store.tr("按目标液重 \(String(format: "%.1f", c.targetWeightGrams))g 自动停水", "Stop at \(String(format: "%.1f", c.targetWeightGrams))g")
                    : store.tr("按水量上限 \(c.flowMl)mL 结束", "Stop at \(c.flowMl)mL water")
                Button("\(store.tr("立即开始：", "Start: "))\(c.name)（\(modeLabel)）") {
                    _ = store.startExtraction(curve: c, slot: store.activeSlot, useWeightMode: useWeightStop && c.weightTenthsGram > 0)
                }
            }
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            if let c = curve {
                Text(store.tr("将向咖啡机下发「\(c.name)」（\(c.temperatureC)°C）。请确认手柄已扣紧且接水杯已就位。", "Ensure portafilter and cup are in place before starting."))
            }
        }
    }

    @ViewBuilder
    private func statusBadge(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let (text, fg, bg): (String, Color, Color) = {
            if store.passiveManualActive {
                return (store.tr("机器手动拨杆出水中", "Manual Lever Active"), .orange, Color.orange.opacity(0.16))
            }
            switch store.extractionState {
            case "STARTING":
                return (store.tr("预去皮与启动中", "Taring & Starting"), tokens.accent, tokens.activeFill)
            case "RUNNING":
                return (store.tr("正在萃取", "Extracting"), tokens.accent, tokens.activeFill)
            case "STOP_REQUESTED":
                return (store.tr("正在停水...", "Stopping..."), tokens.dangerStop, tokens.dangerStop.opacity(0.16))
            case "ENDED_OBSERVED":
                return (store.tr("本杯已完成", "Completed"), tokens.ring, tokens.activeFill)
            case "OUTCOME_UNKNOWN":
                return (store.tr("状态待人工核对", "Check Machine"), .red, Color.red.opacity(0.16))
            default:
                return (store.tr("待机准备", "Standby"), tokens.muted, tokens.panel)
            }
        }()
        Text(text)
            .font(.system(size: 13 * fs, weight: .bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(bg)
            .clipShape(Capsule())
    }

    private func telemetryStage(tokens: OhThemeTokens, fs: CGFloat, curve: HoyiCurve?) -> some View {
        let machineVisible = store.isExtracting || store.isIdleFresh
        let scaleVisible = store.isScaleFresh || store.demoModeEnabled

        return VStack(spacing: 16) {
            // 4 Live Readout Cards on Stable Surface
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                WorkbenchMetricCard(
                    title: store.tr("冲泡压力", "Pressure"),
                    value: machineVisible ? String(format: "%.1f", store.brewPressureBar) : "--",
                    unit: "bar",
                    accent: Color.orange,
                    tokens: tokens,
                    fs: fs
                )
                WorkbenchMetricCard(
                    title: store.tr("冲泡水温", "Brew Temp"),
                    value: machineVisible ? String(format: "%.1f", store.brewTempC) : "--",
                    unit: "°C",
                    accent: Color.red,
                    tokens: tokens,
                    fs: fs
                )
                WorkbenchMetricCard(
                    title: store.tr("杯中液重", "Weight"),
                    value: scaleVisible ? String(format: "%.1f", store.scaleWeightG) : "--",
                    unit: curve != nil && useWeightStop && curve!.weightTenthsGram > 0
                        ? store.tr("目标 \(String(format: "%.1f", curve!.targetWeightGrams)) g", "Target \(String(format: "%.1f", curve!.targetWeightGrams)) g")
                        : "g",
                    accent: tokens.ring,
                    tokens: tokens,
                    fs: fs
                )
                WorkbenchMetricCard(
                    title: store.tr("流速 · 水量", "Flow · Water"),
                    value: machineVisible ? String(format: "%.1f", store.machineFlowMlS) : "--",
                    unit: scaleVisible
                        ? String(format: "mL/s · %.1f g/s · %.0f mL", store.scaleFlowGS, store.totalWaterMl)
                        : String(format: "mL/s · %.0f mL", store.totalWaterMl),
                    accent: tokens.plotBlue,
                    tokens: tokens,
                    fs: fs
                )
            }

            // Live Multi-Axis Extraction Curve Canvas
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(store.isExtracting ? store.tr("实时采样曲线", "Live Telemetry Curve") : store.tr("目标曲线与实测轨迹", "Target & Measured Curve"))
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Spacer()
                    HStack(spacing: 14) {
                        ChartLegendPill(color: tokens.muted, label: store.tr("目标轨迹", "Target"), dashed: true, fs: fs)
                        ChartLegendPill(color: .orange, label: store.tr("压力 bar", "Pressure"), dashed: false, fs: fs)
                        ChartLegendPill(color: tokens.plotBlue, label: store.tr("水流速 mL/s", "Flow"), dashed: false, fs: fs)
                        ChartLegendPill(color: tokens.ring, label: store.tr("液重 g/10", "Weight/10"), dashed: false, fs: fs)
                    }
                }

                let preview = curve?.previewPoints() ?? []
                Chart {
                    ForEach(Array(preview.enumerated()), id: \.offset) { _, pt in
                        LineMark(
                            x: .value("时间", pt.x),
                            y: .value("目标", pt.y),
                            series: .value("曲线", "目标")
                        )
                        .foregroundStyle(tokens.muted.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }

                    ForEach(store.liveSamples) { s in
                        LineMark(
                            x: .value("时间", s.elapsedSec),
                            y: .value("压力", s.pressureBar),
                            series: .value("曲线", "压力")
                        )
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 3))

                        LineMark(
                            x: .value("时间", s.elapsedSec),
                            y: .value("流速", s.machineFlowMlS),
                            series: .value("曲线", "流速")
                        )
                        .foregroundStyle(tokens.plotBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2.2))

                        LineMark(
                            x: .value("时间", s.elapsedSec),
                            y: .value("液重", s.scaleWeightG / 10.0),
                            series: .value("曲线", "液重")
                        )
                        .foregroundStyle(tokens.ring)
                        .lineStyle(StrokeStyle(lineWidth: 2.2))
                    }
                }
                .chartYScale(domain: 0...12)
                .chartXAxisLabel(store.tr("时间 (秒)", "Time (s)"))
                .frame(height: 360)
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func preparationSidebar(tokens: OhThemeTokens, fs: CGFloat, curve: HoyiCurve?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Quick Slot Selector
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.tr("快捷槽位切换", "Quick Slots"))
                        .font(.system(size: 16 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Spacer()
                    Button(store.tr("全部曲线", "All Curves")) {
                        store.selectedTab = .curves
                    }
                    .font(.system(size: 13 * fs, weight: .semibold))
                    .foregroundStyle(tokens.accent)
                }

                ForEach(1...5, id: \.self) { slot in
                    let sc = store.curveForQuickSlot(slot)
                    let active = store.activeSlot == slot && sc?.id == store.activeCurveId
                    Button {
                        guard !store.isExtracting else { return }
                        store.activeSlot = slot
                        if let sc {
                            store.activeCurveId = sc.id
                            useWeightStop = sc.weightTenthsGram > 0
                        }
                        store.persistState()
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(slot)")
                                .font(.system(size: 13 * fs, weight: .bold))
                                .frame(width: 26, height: 26)
                                .background(active ? tokens.accent : tokens.panel)
                                .foregroundStyle(active ? Color.white : tokens.ink)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sc?.name ?? store.tr("未设置", "Empty"))
                                    .font(.system(size: 14 * fs, weight: .semibold))
                                    .foregroundStyle(tokens.ink)
                                    .lineLimit(1)
                                if let sc {
                                    Text("\(sc.temperatureC)°C · \(sc.flowMl)mL · \(sc.weightTenthsGram > 0 ? String(format: "%.1fg", sc.targetWeightGrams) : store.tr("按水量", "Water"))")
                                        .font(.system(size: 12 * fs))
                                        .foregroundStyle(tokens.muted)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 48)
                        .background(active ? tokens.activeFill : tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? tokens.accent : tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isExtracting)
                }
            }
            .padding(16)
            .background(tokens.paper)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            // 2. Stop Mode & Pre-Brew Readiness Checklist
            VStack(alignment: .leading, spacing: 12) {
                Text(store.tr("启动前准备与门禁检查", "Pre-Brew Checklist"))
                    .font(.system(size: 16 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                if let c = curve, c.weightTenthsGram > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.tr("停水控制模式", "Stop Mode"))
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .foregroundStyle(tokens.muted)
                        Picker("", selection: $useWeightStop) {
                            Text(store.tr("液重 \(String(format: "%.1f", c.targetWeightGrams))g", "Weight \(String(format: "%.1f", c.targetWeightGrams))g")).tag(true)
                            Text(store.tr("仅水量 \(c.flowMl)mL", "Water \(c.flowMl)mL")).tag(false)
                        }
                        .pickerStyle(.segmented)
                        .disabled(store.isExtracting)
                    }
                }

                // Scale Tare Quick Action
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.tr("电子秤去皮状态", "Scale Tare"))
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .foregroundStyle(tokens.ink)
                        Text(tareStatusLabel)
                            .font(.system(size: 12 * fs))
                            .foregroundStyle(store.tareStateName == "UNKNOWN" ? .orange : tokens.muted)
                    }
                    Spacer()
                    Button(store.tr("去皮归零", "Tare")) {
                        store.tareScale()
                    }
                    .font(.system(size: 13 * fs, weight: .bold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(tokens.stableSurface)
                    .foregroundStyle(tokens.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                    .disabled(store.isExtracting || !store.isScaleReady)
                }

                // Studio Preheat Control
                if store.machineSettings.studioMode || store.preheatStateName != "IDLE" {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.tr("工作室温度预热", "Studio Preheat"))
                                .font(.system(size: 13 * fs, weight: .semibold))
                                .foregroundStyle(tokens.ink)
                            Text(preheatStatusLabel)
                                .font(.system(size: 12 * fs))
                                .foregroundStyle(tokens.muted)
                        }
                        Spacer()
                        if ["WAITING", "WRITING", "READY"].contains(store.preheatStateName) {
                            Button(store.tr("取消预热", "Cancel")) {
                                store.cancelStudioPreheat()
                            }
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.dangerStop)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                        } else {
                            Button(store.tr("预热至配方温度", "Preheat")) {
                                store.startStudioPreheat()
                            }
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(tokens.activeFill)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .disabled(store.isExtracting || !store.isCoffeeReady)
                        }
                    }
                }

                // Linked Bean Dose Summary
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.tr("本杯关联咖啡豆", "Bean Dose"))
                            .font(.system(size: 13 * fs, weight: .semibold))
                            .foregroundStyle(tokens.ink)
                        if let dose = store.pendingBeanDose {
                            Text("\(dose.beanName) · \(String(format: "%.1f", Double(dose.doseMg) / 1000.0))g (\(dose.confirmed ? store.tr("已扣减", "Confirmed") : store.tr("待确认", "Unconfirmed")))")
                                .font(.system(size: 12 * fs))
                                .foregroundStyle(dose.confirmed ? tokens.accent : .orange)
                        } else {
                            Text(store.tr("未选豆（可选）", "Optional — Not Selected"))
                                .font(.system(size: 12 * fs))
                                .foregroundStyle(tokens.muted)
                        }
                    }
                    Spacer()
                    Button(store.tr("选豆", "Beans")) {
                        store.selectedTab = .beans
                    }
                    .font(.system(size: 13 * fs, weight: .semibold))
                    .foregroundStyle(tokens.accent)
                    .frame(minHeight: 48)
                }
            }
            .padding(16)
            .background(tokens.paper)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func bottomControlBar(tokens: OhThemeTokens, fs: CGFloat, curve: HoyiCurve?) -> some View {
        let stopActive = store.isExtracting || store.extractionState == "OUTCOME_UNKNOWN"
        let blockReason = curve.flatMap { store.startBlockReason(curve: $0, useWeightMode: useWeightStop && $0.weightTenthsGram > 0) }

        return HStack(spacing: 16) {
            if stopActive {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.passiveManualActive
                         ? store.tr("检测到咖啡机拨杆手动出水", "Manual lever brew detected")
                         : store.tr("萃取进行中 · 可随时紧急停水", "Extraction running · Tap Stop anytime"))
                        .font(.system(size: 15 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Text(store.tr("急停按钮始终保持可点，不受普通设置门禁限制", "Emergency Stop is always enabled"))
                        .font(.system(size: 12 * fs))
                        .foregroundStyle(tokens.muted)
                }
                Spacer()
                Button {
                    store.stopExtraction()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.fill")
                        Text(store.tr("立即停止萃取", "STOP EXTRACTION"))
                    }
                    .font(.system(size: 18 * fs, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 34)
                    .frame(minHeight: 54)
                    .background(tokens.dangerStop)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    if let reason = blockReason {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield.fill")
                                .foregroundStyle(.orange)
                            Text(reason)
                                .font(.system(size: 14 * fs, weight: .semibold))
                                .foregroundStyle(tokens.ink)
                        }
                    } else if let c = curve {
                        Text(store.tr("已就绪：\(c.name)（槽位 \(store.activeSlot)）", "Ready: \(c.name) (Slot \(store.activeSlot))"))
                            .font(.system(size: 15 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                    }
                    Text(store.tr("开始前将校验新鲜待机帧、休眠/告警位、秤去皮归零与配方参数", "Safety gates verify idle state, alarms, scale tare & curve frame"))
                        .font(.system(size: 12 * fs))
                        .foregroundStyle(tokens.muted)
                }
                Spacer()
                if !store.isCoffeeReady {
                    Button {
                        store.showBleSheet = true
                    } label: {
                        Text(store.tr("连接设备", "Connect"))
                            .font(.system(size: 16 * fs, weight: .bold))
                            .foregroundStyle(tokens.accent)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 54)
                            .background(tokens.activeFill)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    if let reason = blockReason {
                        store.showBanner(reason)
                    } else {
                        showStartConfirm = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text(store.tr("开始萃取", "Start Brew"))
                    }
                    .font(.system(size: 18 * fs, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 34)
                    .frame(minHeight: 54)
                    .background(blockReason == nil ? tokens.accent : tokens.muted.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(tokens.stableSurface)
        .overlay(alignment: .top) {
            Rectangle().fill(tokens.line).frame(height: 1)
        }
    }

    private var tareStatusLabel: String {
        switch store.tareStateName {
        case "CONFIRMED": return store.tr("已确认归零", "Zero Confirmed")
        case "WRITING", "WAITING_ZERO": return store.tr("正在等待归零回读...", "Waiting for zero...")
        case "UNKNOWN": return store.tr("上次去皮未确认 · 请重新去皮", "Unconfirmed — Re-tare required")
        default: return store.isScaleReady ? store.tr("就绪", "Ready") : store.tr("电子秤未连接", "Scale Offline")
        }
    }

    private var preheatStatusLabel: String {
        switch store.preheatStateName {
        case "READY": return store.tr("已到达目标 \(store.preheatTargetC)°C", "Reached \(store.preheatTargetC)°C")
        case "WAITING", "WRITING": return store.tr("正在预热至 \(store.preheatTargetC)°C...", "Preheating to \(store.preheatTargetC)°C...")
        default: return store.tr("未启动", "Idle")
        }
    }

    private func formattedTimer(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct WorkbenchMetricCard: View {
    let title: String
    let value: String
    let unit: String
    let accent: Color
    let tokens: OhThemeTokens
    let fs: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13 * fs, weight: .semibold))
                .foregroundStyle(tokens.muted)
            Text(value)
                .font(.system(size: 30 * fs, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(value == "--" ? tokens.muted : accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(unit)
                .font(.system(size: 12 * fs, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tokens.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }
}

private struct ChartLegendPill: View {
    let color: Color
    let label: String
    let dashed: Bool
    let fs: CGFloat

    var body: some View {
        HStack(spacing: 5) {
            if dashed {
                Rectangle()
                    .fill(color)
                    .frame(width: 12, height: 2)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
            }
            Text(label)
                .font(.system(size: 12 * fs, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
