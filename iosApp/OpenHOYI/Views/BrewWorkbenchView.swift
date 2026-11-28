import SwiftUI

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
                        if !store.isExtracting, let id = store.lastCompletedShotId,
                           let shot = store.history.first(where: { $0.id == id }), !shot.outcomeUnknown {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(store.tr("本杯已保存 · \(shot.durationSec)s · \(String(format: "%.1f", shot.finalWeightG)) g", "Shot Saved · \(shot.durationSec)s · \(String(format: "%.1f", shot.finalWeightG)) g"))
                                    .font(.system(size: 16 * fs, weight: .bold))
                                Button { store.requestShotReview(shotId: shot.id) } label: {
                                    Label(store.tr("AI 评价本杯", "Review This Shot"), systemImage: "sparkles")
                                        .font(.system(size: 16 * fs, weight: .semibold))
                                        .frame(minHeight: 48)
                                }
                                .buttonStyle(.bordered)
                                .disabled(store.isAiSending)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(tokens.activeFill)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        // Keep the familiar header/timer row on wide windows, wrap at narrow widths.
                        if isWide {
                            HStack(spacing: 16) {
                                workbenchHeading(tokens: tokens, fs: fs, curve: curve)
                                Spacer(minLength: 8)
                                timerHero(tokens: tokens, fs: fs)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                workbenchHeading(tokens: tokens, fs: fs, curve: curve)
                                timerHero(tokens: tokens, fs: fs)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                                telemetryStage(tokens: tokens, fs: fs, curve: curve, width: geo.size.width - (isWide ? 406 : 44))
                                    .frame(maxWidth: .infinity)
                                preparationSidebar(tokens: tokens, fs: fs, curve: curve)
                                    .frame(width: 344)
                            }
                        } else {
                            VStack(spacing: 18) {
                                telemetryStage(tokens: tokens, fs: fs, curve: curve, width: geo.size.width - (isWide ? 406 : 44))
                                preparationSidebar(tokens: tokens, fs: fs, curve: curve)
                            }
                        }
                    }
                    .padding(22)
                }
            }

            // Fixed Bottom Primary Action Bar (>= 54pt touch target, Coral-Red Stop vs Confirmed Start)
            if !store.isExtracting && store.extractionState != "OUTCOME_UNKNOWN" {
                bottomControlBar(tokens: tokens, fs: fs, curve: curve)
            }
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

    private func workbenchHeading(tokens: OhThemeTokens, fs: CGFloat, curve: HoyiCurve?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    workbenchTitle(tokens: tokens, fs: fs)
                    statusBadge(tokens: tokens, fs: fs)
                }
                VStack(alignment: .leading, spacing: 5) {
                    workbenchTitle(tokens: tokens, fs: fs)
                    statusBadge(tokens: tokens, fs: fs)
                }
            }
            if let curve {
                Text("\(curve.name) · \(curve.temperatureC)°C · \(curve.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure")) · \(curve.flowMl)mL")
                    .font(.system(size: 14 * fs)).foregroundStyle(tokens.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func workbenchTitle(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        Text(store.tr("实时萃取工作台", "Live Brew Workbench"))
            .font(.system(size: 22 * fs, weight: .bold))
            .foregroundStyle(tokens.ink)
    }

    private func timerHero(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(formattedTimer(store.elapsedSec))
                .font(.system(size: 40 * fs, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(store.isExtracting ? tokens.accent : tokens.ink)
            Text(store.scaleAutoTimerText)
                .font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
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

    private func telemetryStage(tokens: OhThemeTokens, fs: CGFloat, curve: HoyiCurve?, width: CGFloat) -> some View {
        let machineVisible = store.isExtracting || store.isIdleFresh
        let scaleVisible = store.isScaleFresh || store.demoModeEnabled

        return VStack(spacing: 16) {
            // 4 Live Readout Cards on Stable Surface
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: max(1, min(4, Int(width / (155 * fs))))), spacing: 12) {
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

            BrewTelemetryCharts(curve: curve, tokens: tokens, fs: fs)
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
        let reason = startReason(curve: curve)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                startStatus(reason: reason, curve: curve, tokens: tokens, fs: fs)
                Spacer(minLength: 8)
                startActions(reason: reason, tokens: tokens, fs: fs)
            }
            VStack(alignment: .leading, spacing: 10) {
                startStatus(reason: reason, curve: curve, tokens: tokens, fs: fs)
                startActions(reason: reason, tokens: tokens, fs: fs)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(tokens.stableSurface)
        .overlay(alignment: .top) { Rectangle().fill(tokens.line).frame(height: 1) }
    }

    private func startReason(curve: HoyiCurve?) -> String? {
        guard let curve else { return store.tr("请先选择萃取曲线", "Select a curve first") }
        return store.startBlockReason(curve: curve, useWeightMode: useWeightStop && curve.weightTenthsGram > 0)
    }

    private func startStatus(reason: String?, curve: HoyiCurve?, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let reason {
                Text(reason).font(.system(size: 14 * fs, weight: .semibold))
            } else if let curve {
                Text(store.tr("已就绪：\(curve.name)", "Ready: \(curve.name)"))
                    .font(.system(size: 15 * fs, weight: .bold))
            }
            Text(store.tr("请确认手柄与接水杯已放好", "Ensure the portafilter and cup are in place"))
                .font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
        }
        .foregroundStyle(tokens.ink)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func startActions(reason: String?, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if !store.isCoffeeReady { connectAction(tokens: tokens, fs: fs) }
                startAction(reason: reason, tokens: tokens, fs: fs)
            }
            VStack(alignment: .leading, spacing: 8) {
                if !store.isCoffeeReady { connectAction(tokens: tokens, fs: fs) }
                startAction(reason: reason, tokens: tokens, fs: fs)
            }
        }
    }

    private func connectAction(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        Button { store.showBleSheet = true } label: {
            Text(store.tr("连接设备", "Connect"))
                .font(.system(size: 16 * fs, weight: .bold))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 18).frame(minHeight: 54)
                .foregroundStyle(tokens.accent).background(tokens.activeFill)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func startAction(reason: String?, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        Button {
            if let reason { store.showBanner(reason) }
            else { showStartConfirm = true }
        } label: {
            Label(store.tr("开始萃取", "Start Brew"), systemImage: "play.fill")
                .font(.system(size: 18 * fs, weight: .bold))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 24).frame(minHeight: 54)
                .foregroundStyle(.white)
                .background(reason == nil ? tokens.accent : tokens.muted.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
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
                .lineLimit(1)
            Text(unit)
                .font(.system(size: 12 * fs, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tokens.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }
}
