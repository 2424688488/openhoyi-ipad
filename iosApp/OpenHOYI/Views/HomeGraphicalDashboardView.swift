import SwiftUI

struct HomeGraphicalDashboardView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var inspectingSlot: Int? = nil
    @State private var confirmBoilerToggle: String? = nil // "brew" | "steam"
    @State private var showExchangeMenu = false
    @State private var importedPreviewCurve: HoyiCurve? = nil
    @State private var contentWidth: CGFloat = 920

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale
        let en = store.isEn

        ZStack(alignment: .topTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Top Header Bar: Machine Status + Lever Settings + Dark/Light Switch
                    HStack(spacing: 14) {
                        HStack(spacing: 8) {
                            Text(en ? "Machine · \(store.firmwareStatusLabel)" : "机器 · \(store.firmwareStatusLabel)")
                                .font(.system(size: 18 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                        }
                        Spacer()

                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                store.showLeverPopover.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.vertical.3")
                                Text(store.tr("拨杆设置", "Lever Mode"))
                            }
                            .font(.system(size: 15 * fs, weight: .medium))
                            .foregroundStyle(tokens.accent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(store.showLeverPopover ? tokens.activeFill : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)

                        Button {
                            let currentlyDark = tokens.isDark
                            store.appearance.colorMode = currentlyDark ? .light : .dark
                            store.persistState()
                        } label: {
                            Text(tokens.isDark ? store.tr("浅色", "Light") : store.tr("深色", "Dark"))
                                .font(.system(size: 15 * fs, weight: .medium))
                                .foregroundStyle(tokens.accent)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 48)
                        }
                        .buttonStyle(.plain)
                    }

                    // 2. Elevated Safety / Alarm / Recovery Banner (Shown BEFORE primary controls per native-redesign.md)
                    if store.hasUnresolvedMachineWrite || (store.isIdleFresh && (store.alarmBits & 0xBFFF) != 0) || store.coffeeState == "UNSUPPORTED" {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(safetyHeadline)
                                .font(.system(size: 14 * fs, weight: .medium))
                                .foregroundStyle(tokens.ink)
                            Spacer()
                            if store.hasUnresolvedMachineWrite {
                                Button(store.tr("去核对解除", "Verify")) {
                                    store.selectedTab = .settings
                                }
                                .font(.system(size: 13 * fs, weight: .bold))
                                .foregroundStyle(tokens.accent)
                            }
                        }
                        .padding(14)
                        .background(tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.6), lineWidth: 1.2))
                    }

                    // 3. Center 3-Column Graphical Stage: 3D HOYI Machine + Brew Boiler Dial + Steam Boiler Dial
                    Group {
                        if contentWidth < 520 {
                            VStack(spacing: 18) {
                                machineHeroGraphic
                                    .frame(height: 200)
                                brewDial(tokens: tokens, fs: fs, en: en)
                                steamDial(tokens: tokens, fs: fs, en: en)
                            }
                            .frame(maxWidth: .infinity)
                        } else if contentWidth < 760 {
                            VStack(spacing: 20) {
                                machineHeroGraphic
                                    .frame(height: 240)
                                HStack(spacing: 18) {
                                    brewDial(tokens: tokens, fs: fs, en: en)
                                    steamDial(tokens: tokens, fs: fs, en: en)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        } else {
                            HStack(alignment: .center, spacing: 28) {
                                machineHeroGraphic
                                    .frame(maxWidth: .infinity, maxHeight: 370)
                                brewDial(tokens: tokens, fs: fs, en: en)
                                    .frame(maxWidth: .infinity)
                                steamDial(tokens: tokens, fs: fs, en: en)
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(minHeight: 370)
                        }
                    }
                    .padding(.vertical, 6)

                    // 4. Bottom Quick Curves Deck (快捷曲线 + 分享与导入 + 上一次萃取/再次使用 + 5 Graphical Slot Cards)
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 16) {
                            Text(store.tr("快捷曲线", "Quick Curves"))
                                .font(.system(size: 21 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                            Spacer()
                            Button {
                                showExchangeMenu = true
                            } label: {
                                Text(store.tr("分享与导入", "Share & Import"))
                                    .font(.system(size: 15 * fs, weight: .medium))
                                    .foregroundStyle(tokens.accent)
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 48)
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.selectedTab = .curves
                            } label: {
                                Text(store.tr("曲线库", "Library"))
                                    .font(.system(size: 15 * fs, weight: .medium))
                                    .foregroundStyle(tokens.accent)
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 48)
                            }
                            .buttonStyle(.plain)
                        }

                        // Last Shot / Use Again Bar (Matches 10-横屏首页)
                        let lastShot = store.history.first { !$0.isManualPassive }
                        let matchedSlot = matchingQuickSlot(for: lastShot)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lastShot != nil
                                     ? "\(store.tr("上一次萃取：", "Last Shot: "))\(lastShot!.curveName) · \(lastShot!.durationSec)s · \(String(format: "%.1f", lastShot!.finalWeightG))g"
                                     : store.tr("上一次萃取", "Last Shot"))
                                    .font(.system(size: 14 * fs, weight: .medium))
                                    .foregroundStyle(tokens.muted)
                            }
                            Spacer()
                            Button {
                                if let s = matchedSlot {
                                    inspectingSlot = s
                                } else {
                                    store.selectedTab = .history
                                }
                            } label: {
                                Text(matchedSlot != nil ? store.tr("再次使用", "Use Again") : store.tr("查看记录", "View History"))
                                    .font(.system(size: 14 * fs, weight: .bold))
                                    .foregroundStyle(tokens.accent)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 48)
                                    .background(tokens.activeFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(tokens.paper)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))

                        // 5 Graphical Quick Slot Cards (5 columns in Landscape, adaptive 3 columns in Narrow/Portrait)
                        ViewThatFits(in: .horizontal) {
                            quickSlotsGrid(columnsCount: 5, tokens: tokens, fs: fs, en: en)
                                .frame(minWidth: 880)
                            quickSlotsGrid(columnsCount: 3, tokens: tokens, fs: fs, en: en)
                        }
                    }
                }
                .padding(.horizontal, contentWidth < 520 ? 16 : 30)
                .padding(.vertical, 18)
            }
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { contentWidth = geo.size.width }
                    .onChange(of: geo.size.width) { contentWidth = $0 }
            })

            // Floating Lever Settings Popover (Matches 拨杆设置-展开-离线预览.png)
            if store.showLeverPopover {
                LeverSettingsPopoverCard(tokens: tokens, fs: fs)
                    .padding(.top, 64)
                    .padding(.trailing, 30)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .onAppear {
            if ProcessInfo.processInfo.environment["OPENHOYI_SCREENSHOT_MODE"] == "narrowstart" {
                inspectingSlot = 1
            }
        }
        .confirmationDialog(
            confirmBoilerToggle == "brew"
                ? store.tr((store.machineSettings.brewHeating == true ? "关闭" : "开启") + "冲泡锅炉加热？", "Toggle Brew Boiler Heating?")
                : store.tr((store.machineSettings.steamHeating == true ? "关闭" : "开启") + "蒸汽锅炉加热？", "Toggle Steam Boiler Heating?"),
            isPresented: Binding(get: { confirmBoilerToggle != nil }, set: { if !$0 { confirmBoilerToggle = nil } }),
            titleVisibility: .visible
        ) {
            Button(store.tr("确认切换", "Confirm")) {
                if confirmBoilerToggle == "brew" {
                    store.setBrewHeating(!(store.machineSettings.brewHeating ?? false))
                } else if confirmBoilerToggle == "steam" {
                    store.setSteamHeating(!(store.machineSettings.steamHeating ?? false))
                }
                confirmBoilerToggle = nil
            }
            Button(store.tr("取消", "Cancel"), role: .cancel) { confirmBoilerToggle = nil }
        }
        .confirmationDialog(store.tr("分享与导入配方", "Share & Import Recipe"), isPresented: $showExchangeMenu, titleVisibility: .visible) {
            Button(store.tr("从剪贴板导入 OpenHOYI 配方", "Import Recipe from Clipboard")) {
                do {
                    importedPreviewCurve = try store.parseClipboardCurveCandidate()
                } catch {
                    store.showBanner(error.localizedDescription)
                }
            }
            ForEach(1...5, id: \.self) { slot in
                if let c = store.curveForQuickSlot(slot) {
                    Button(store.tr("复制槽位 \(slot)「\(c.name)」JSON", "Copy Slot \(slot) JSON")) {
                        store.copyCurveToClipboard(c)
                    }
                }
            }
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
        }
        .sheet(item: Binding(
            get: { inspectingSlot.map { SlotSheetItem(slot: $0) } },
            set: { inspectingSlot = $0?.slot }
        )) { item in
            if let curve = store.curveForQuickSlot(item.slot) {
                SlotStartInspectionSheet(curve: curve, slot: item.slot)
                    .environmentObject(store)
            }
        }
        .sheet(item: $importedPreviewCurve) { candidate in
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text(candidate.name).font(.title3.bold())
                    Text("\(candidate.variableFlowLogic ? "变流" : "变压") · \(candidate.temperatureC) °C · 总水量 \(candidate.flowMl) mL · 目标液重 \(String(format: "%.1f", candidate.targetWeightGrams)) g")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Divider()
                    ForEach(0..<min(candidate.segmentCount, 4), id: \.self) { idx in
                        let isFlow = candidate.variableFlowLogic && (idx > 0 || candidate.firstSegmentFlowMode)
                        HStack {
                            Text("第 \(idx + 1) 段").font(.subheadline.bold())
                            Spacer()
                            Text("\(String(format: "%.1f", Double(candidate.targets[idx]) / 10.0)) \(isFlow ? "mL/s" : "bar") · \(candidate.segmentFlowMl[idx]) mL")
                        }
                    }
                    Spacer()
                }
                .padding(24)
                .navigationTitle("确认导入配方")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { importedPreviewCurve = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("加入曲线库") {
                            store.saveCustomCurve(candidate)
                            store.showBanner("已加入曲线库：\(candidate.name)")
                            importedPreviewCurve = nil
                        }
                    }
                }
            }
        }
    }

    private var safetyHeadline: String {
        if store.hasUnresolvedMachineWrite {
            return store.tr("存在结果未确认的机器指令，请先在机器旁核对实际状态（不会自动重发）", "Unconfirmed machine command — check machine before proceeding")
        }
        if store.coffeeState == "UNSUPPORTED" {
            return store.tr("当前咖啡机固件 \(store.machineSettings.firmwareText) 暂不在支持控制列表（1.1.3–1.1.6）内，仅开放查看与急停", "Unsupported firmware — control disabled")
        }
        return store.tr("咖啡机上报故障告警（0x\(String(store.alarmBits, radix: 16).uppercased())），请先检查水位或机器状态", "Machine alarm active")
    }

    private var machineHeroGraphic: some View {
        Image("HoyiMachine")
            .resizable()
            .scaledToFit()
            .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 8)
            .accessibilityLabel("HOYI 咖啡机")
    }

    private func brewDial(tokens: OhThemeTokens, fs: CGFloat, en: Bool) -> some View {
        let reading = store.isIdleFresh ? String(format: "%.1f", store.brewTempC) : "--"
        let target = store.isSettingsFresh ? "\(store.machineSettings.brewTemperatureC)" : "--"
        let press = store.isIdleFresh ? String(format: "%.1f", store.brewPressureBar) : "0.0"
        let prog = store.isIdleFresh ? (store.brewTempC - 20.0) / 85.0 : 0
        return GraphicalBoilerDialView(
            title: store.tr("冲泡锅炉", "Brew Boiler"),
            readingText: reading,
            targetText: target,
            pressureText: press,
            heatingOn: store.isSettingsFresh ? store.machineSettings.brewHeating : nil,
            progress: prog,
            tokens: tokens,
            fontScale: fs,
            en: en,
            onStepTarget: { delta in
                store.setBrewTemperature(store.machineSettings.brewTemperatureC + delta)
            },
            onToggleHeating: {
                confirmBoilerToggle = "brew"
            }
        )
    }

    private func steamDial(tokens: OhThemeTokens, fs: CGFloat, en: Bool) -> some View {
        let reading = store.isIdleFresh ? String(format: "%.1f", store.steamTempC) : "--"
        let target = store.isSettingsFresh ? "\(store.machineSettings.steamTemperatureC)" : "--"
        let press = store.isIdleFresh ? String(format: "%.1f", store.steamPressureBar) : "0.0"
        let prog = store.isIdleFresh ? (store.steamTempC - 30.0) / 115.0 : 0
        return GraphicalBoilerDialView(
            title: store.tr("蒸汽锅炉", "Steam Boiler"),
            readingText: reading,
            targetText: target,
            pressureText: press,
            heatingOn: store.isSettingsFresh ? store.machineSettings.steamHeating : nil,
            progress: prog,
            tokens: tokens,
            fontScale: fs,
            en: en,
            onStepTarget: { delta in
                store.setSteamTemperature(store.machineSettings.steamTemperatureC + delta)
            },
            onToggleHeating: {
                confirmBoilerToggle = "steam"
            }
        )
    }

    private func quickSlotsGrid(columnsCount: Int, tokens: OhThemeTokens, fs: CGFloat, en: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columnsCount), spacing: 10) {
            ForEach(1...5, id: \.self) { slot in
                let curve = store.curveForQuickSlot(slot)
                let selected = store.activeSlot == slot
                Button {
                    store.activeSlot = slot
                    if let c = curve { store.activeCurveId = c.id }
                    inspectingSlot = slot
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(en ? "Slot \(slot)" : "槽位 \(slot)")
                            .font(.system(size: 13 * fs, weight: .regular))
                            .foregroundStyle(tokens.muted)

                        if let c = curve {
                            CurveStagesMiniBarView(
                                curve: c,
                                barColor: tokens.plotBlue,
                                lineColor: tokens.line
                            )
                            Text(c.name)
                                .font(.system(size: 14 * fs, weight: .semibold))
                                .foregroundStyle(tokens.accent)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, minHeight: 34)
                        } else {
                            Spacer()
                            Text(store.tr("未设置", "Empty"))
                                .font(.caption)
                                .foregroundStyle(tokens.muted)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(12)
                    .frame(minHeight: 122)
                    .background(selected ? tokens.activeFill : tokens.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(selected ? tokens.accent : tokens.line, lineWidth: selected ? 1.5 : 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func matchingQuickSlot(for shot: ExtractionRecord?) -> Int? {
        guard let shot, let fp = shot.curveFingerprint, (1...5).contains(shot.slot),
              let current = store.curveForQuickSlot(shot.slot),
              current.fingerprint == fp else { return nil }
        return shot.slot
    }
}

private struct SlotSheetItem: Identifiable {
    let slot: Int
    var id: Int { slot }
}

// MARK: - Floating Lever Settings Popover (Matches 拨杆设置-展开-离线预览.png)

struct LeverSettingsPopoverCard: View {
    @EnvironmentObject var store: OpenHoyiStore
    let tokens: OhThemeTokens
    let fs: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.tr("拨杆设置", "Lever Mode"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)
                Spacer()
                Button {
                    store.showLeverPopover = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14 * fs, weight: .semibold))
                        .foregroundStyle(tokens.muted)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Divider()

            HStack {
                Text(store.tr("逻辑", "Logic"))
                    .font(.system(size: 15 * fs, weight: .medium))
                    .foregroundStyle(tokens.ink)
                Spacer()
                Picker("", selection: Binding(
                    get: { store.machineSettings.leverPressure },
                    set: { store.setLeverMode(pressure: $0, flow: store.machineSettings.leverFlow) }
                )) {
                    Text(store.tr("跟随", "Follow")).tag(true)
                    Text(store.tr("恒压", "Fixed")).tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }

            HStack {
                Text(store.tr("萃取模式", "Mode"))
                    .font(.system(size: 15 * fs, weight: .medium))
                    .foregroundStyle(tokens.ink)
                Spacer()
                Picker("", selection: Binding(
                    get: { store.machineSettings.leverFlow },
                    set: { store.setLeverMode(pressure: store.machineSettings.leverPressure, flow: $0) }
                )) {
                    Text(store.tr("变压", "Pressure")).tag(false)
                    Text(store.tr("变流", "Flow")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }

            Text(store.tr("切换后以咖啡机返回的设置为准", "Displays confirmed machine readback"))
                .font(.system(size: 12 * fs))
                .foregroundStyle(tokens.muted)
        }
        .padding(18)
        .frame(width: 310)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 8)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }
}

// MARK: - Quick Slot Inspection & Explicit Extraction Start Confirmation Modal

struct SlotStartInspectionSheet: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.dismiss) var dismiss
    let curve: HoyiCurve
    let slot: Int

    @State private var useWeightStop: Bool

    init(curve: HoyiCurve, slot: Int) {
        self.curve = curve
        self.slot = slot
        _useWeightStop = State(initialValue: curve.weightTenthsGram > 0)
    }

    var body: some View {
        let blockReason = store.startBlockReason(curve: curve, useWeightMode: useWeightStop)
        let fs = store.fontScale

        NavigationStack {
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.tr("槽位 \(slot) · \(curve.name)", "Slot \(slot) · \(curve.name)"))
                            .font(.system(size: 20 * fs, weight: .bold))
                        Text(store.tr("\(curve.variableFlowLogic ? "变流配方" : "变压配方") · 温度 \(curve.temperatureC) °C · 水量上限 \(curve.flowMl) mL · 预浸 \(curve.preinfusionSeconds)s", "\(curve.variableFlowLogic ? "Flow" : "Pressure") · \(curve.temperatureC) °C · Max \(curve.flowMl) mL · Preinfusion \(curve.preinfusionSeconds)s"))
                            .font(.system(size: 15 * fs))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if curve.weightTenthsGram > 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(store.tr("结束方式", "Stop Mode"))
                            .font(.system(size: 16 * fs, weight: .bold))
                        Picker(store.tr("结束方式", "Stop Mode"), selection: $useWeightStop) {
                            Text(store.tr("液重 \(String(format: "%.1f", curve.targetWeightGrams)) g", "Weight \(String(format: "%.1f", curve.targetWeightGrams)) g")).tag(true)
                            Text(store.tr("水量 \(curve.flowMl) mL", "Water \(curve.flowMl) mL")).tag(false)
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 16 * fs))
                        .frame(minHeight: 48)
                        Text(useWeightStop
                             ? store.tr("按目标液重自动停水，需要已连接的电子秤。", "Stops at the target weight; a connected scale is required.")
                             : store.tr("本杯仅按咖啡机水量结束，不使用目标液重。", "This shot stops by machine water volume without a weight target."))
                            .font(.system(size: 14 * fs))
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(store.tr("分段参数", "Stage Parameters")).font(.system(size: 16 * fs, weight: .bold))
                    ForEach(0..<min(curve.segmentCount, 4), id: \.self) { i in
                        let isFlow = curve.variableFlowLogic && (i > 0 || curve.firstSegmentFlowMode)
                        HStack {
                            Text(store.tr("第 \(i + 1) 段", "Stage \(i + 1)")).font(.system(size: 15 * fs, weight: .semibold))
                            Spacer()
                            Text("\(String(format: "%.1f", Double(curve.targets[i]) / 10.0)) \(isFlow ? "mL/s" : "bar") · \(curve.segmentFlowMl[i]) mL")
                                .monospacedDigit()
                                .font(.system(size: 15 * fs))
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }

                if let reason = blockReason {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        Text(reason).font(.system(size: 15 * fs))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

            }
            .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { workbenchButton; startButton(blockReason: blockReason) }
                    VStack(spacing: 10) { startButton(blockReason: blockReason); workbenchButton }
                }
                .padding(16)
                .background(.regularMaterial)
            }
            .navigationTitle(store.tr("核对参数并启动", "Review & Start"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.tr("关闭", "Close")) { dismiss() }
                }
            }
        }
    }

    private var workbenchButton: some View {
                    Button(store.tr("前往萃取工作台", "Open Workbench")) {
                        store.activeCurveId = curve.id
                        store.activeSlot = slot
                        store.selectedTab = .extract
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .font(.system(size: 15 * store.fontScale))
                    .frame(minHeight: 48)
    }

    private func startButton(blockReason: String?) -> some View {
                    Button {
                        if store.startExtraction(curve: curve, slot: slot, useWeightMode: useWeightStop) {
                            dismiss()
                        }
                    } label: {
                        Label(store.tr("确认开始萃取", "Confirm & Start"), systemImage: "play.fill")
                            .font(.system(size: 17 * store.fontScale, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(blockReason != nil)
    }
}
