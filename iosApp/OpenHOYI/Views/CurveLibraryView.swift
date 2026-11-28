import SwiftUI
import Charts

struct CurveLibraryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchText = ""
    @State private var filter: String = "all"
    @State private var selectedCurveId: String = "factory-v3-001"
    @State private var showEditor = false
    @State private var editingCurve: HoyiCurve? = nil
    @State private var importedCandidate: HoyiCurve? = nil
    @State private var confirmLeverWriteSlot: Int? = nil

    private var filteredCurves: [HoyiCurve] {
        let base: [HoyiCurve] = {
            switch filter {
            case "custom": return store.customCurves
            case "dark": return store.factoryCurves.filter { $0.category == .dark }
            case "medium": return store.factoryCurves.filter { $0.category == .medium }
            case "light": return store.factoryCurves.filter { $0.category == .light }
            case "super": return store.factoryCurves.filter { $0.category == .super }
            default: return store.customCurves + store.factoryCurves
            }
        }()
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.tips.localizedCaseInsensitiveContains(q) }
    }

    private var selectedCurve: HoyiCurve? {
        store.allCurves.first { $0.id == selectedCurveId } ?? filteredCurves.first ?? store.activeCurve
    }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        GeometryReader { geometry in
        let wide = geometry.size.width >= 900
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let detailWide = geometry.size.width - (wide ? 410 : 0) >= 720
        let detailLayout = detailWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            // Left Browser Column
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(tokens.muted)
                        TextField(store.tr("搜索 100 条工厂曲线或自建配方...", "Search 100 factory or custom curves..."), text: $searchText)
                            .font(.system(size: 14 * fs))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))

                    Button {
                        editingCurve = nil
                        showEditor = true
                    } label: {
                        Label(store.tr("新建", "New"), systemImage: "plus")
                            .font(.system(size: 14 * fs, weight: .bold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(tokens.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // Category Filter Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([
                            ("all", store.tr("全部", "All")),
                            ("custom", store.tr("自建 (\(store.customCurves.count))", "Custom (\(store.customCurves.count))")),
                            ("dark", store.tr("深烘", "Dark")),
                            ("medium", store.tr("中烘", "Medium")),
                            ("light", store.tr("浅烘", "Light")),
                            ("super", store.tr("极限", "Super")),
                            ("legacy", store.tr("旧版只读", "Legacy"))
                        ], id: \.0) { item in
                            let active = filter == item.0
                            Button {
                                filter = item.0
                            } label: {
                                Text(item.1)
                                    .font(.system(size: 13 * fs, weight: active ? .bold : .medium))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 48)
                                    .background(active ? tokens.activeFill : tokens.stableSurface)
                                    .foregroundStyle(active ? tokens.accent : tokens.muted)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(active ? tokens.accent : tokens.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Clipboard Import Bar
                HStack {
                    Button {
                        do {
                            importedCandidate = try store.parseClipboardCurveCandidate()
                        } catch {
                            store.showBanner(error.localizedDescription)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.clipboard")
                            Text(store.tr("从剪贴板导入配方", "Import from Clipboard"))
                        }
                        .font(.system(size: 13 * fs, weight: .semibold))
                        .foregroundStyle(tokens.accent)
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(store.tr("共 \(filteredCurves.count) 条", "\(filteredCurves.count) curves"))
                        .font(.system(size: 12 * fs))
                        .foregroundStyle(tokens.muted)
                }
                .padding(.horizontal, 18)

                if filter == "legacy" {
                    legacyCurveListView(tokens: tokens, fs: fs)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredCurves) { curve in
                                let active = selectedCurve?.id == curve.id
                                Button {
                                    selectedCurveId = curve.id
                                } label: {
                                    HStack(spacing: 12) {
                                        CurveStagesMiniBarView(
                                            curve: curve,
                                            barColor: tokens.plotBlue,
                                            lineColor: tokens.line
                                        )
                                        .frame(width: 54)

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text(curve.name)
                                                    .font(.system(size: 15 * fs, weight: .bold))
                                                    .foregroundStyle(tokens.ink)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(curve.isFactory ? curve.category.title(store.isEn) : store.tr("自建", "Custom"))
                                                    .font(.system(size: 11 * fs, weight: .bold))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(tokens.panel)
                                                    .foregroundStyle(tokens.accent)
                                                    .clipShape(Capsule())
                                            }
                                            Text("\(curve.temperatureC)°C · \(curve.flowMl)mL · \(curve.weightTenthsGram > 0 ? String(format: "%.1fg · ", curve.targetWeightGrams) : "")\(curve.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure"))")
                                                .font(.system(size: 12 * fs))
                                                .foregroundStyle(tokens.muted)
                                        }
                                    }
                                    .padding(12)
                                    .background(active ? tokens.activeFill : tokens.stableSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(active ? tokens.accent : tokens.line, lineWidth: active ? 1.5 : 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                }
            }
            .frame(width: wide ? 410 : nil)
            .frame(maxWidth: wide ? nil : .infinity)
            .frame(height: wide ? nil : min(380, geometry.size.height * 0.48))
            .background(tokens.paper)
            .overlay(alignment: .trailing) {
                Rectangle().fill(tokens.line).frame(width: 1)
            }

            // Right Inspector Column
            ScrollView {
                if let curve = selectedCurve, filter != "legacy" {
                    VStack(alignment: .leading, spacing: 18) {
                        detailLayout {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(curve.name)
                                    .font(.system(size: 24 * fs, weight: .bold))
                                    .foregroundStyle(tokens.ink)
                                Text("\(curve.isFactory ? store.tr("官方内置配方", "Built-in Factory Profile") : store.tr("本机自定义配方", "Custom Profile")) · \(curve.variableFlowLogic ? store.tr("变流控制", "Flow Mode") : store.tr("变压控制", "Pressure Mode")) · \(curve.temperatureC) °C")
                                    .font(.system(size: 14 * fs))
                                    .foregroundStyle(tokens.muted)
                            }
                            Spacer()
                            HStack(spacing: 10) {
                                Button {
                                    store.copyCurveToClipboard(curve)
                                } label: {
                                    Label(store.tr("复制配方", "Copy JSON"), systemImage: "doc.on.doc")
                                        .font(.system(size: 14 * fs, weight: .semibold))
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 48)
                                        .background(tokens.stableSurface)
                                        .foregroundStyle(tokens.ink)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.activeCurveId = curve.id
                                    store.activeSlot = 7
                                    store.persistState()
                                    store.selectedTab = .extract
                                } label: {
                                    Label(store.tr("去萃取工作台", "Open in Brew"), systemImage: "play.circle.fill")
                                        .font(.system(size: 15 * fs, weight: .bold))
                                        .padding(.horizontal, 18)
                                        .frame(minHeight: 48)
                                        .background(tokens.accent)
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Target Curve Preview Chart
                        let pts = curve.previewPoints()
                        VStack(alignment: .leading, spacing: 10) {
                            detailLayout {
                                Text(store.tr("分段目标轨迹预览", "Stage Target Profile"))
                                    .font(.system(size: 16 * fs, weight: .bold))
                                    .foregroundStyle(tokens.ink)
                                Spacer()
                                Text(store.tr("总水量上限 \(curve.flowMl) mL · 目标液重 \(String(format: "%.1f", curve.targetWeightGrams)) g · 预浸泡 \(curve.preinfusionSeconds)s",
                                              "Max \(curve.flowMl) mL · Target \(String(format: "%.1f", curve.targetWeightGrams)) g · Preinfusion \(curve.preinfusionSeconds)s"))
                                    .font(.system(size: 13 * fs))
                                    .foregroundStyle(tokens.muted)
                            }
                            Chart {
                                ForEach(Array(pts.enumerated()), id: \.offset) { _, pt in
                                    AreaMark(x: .value("时间", pt.x), y: .value("目标", pt.y))
                                        .foregroundStyle(tokens.plotBlue.opacity(0.16))
                                    LineMark(x: .value("时间", pt.x), y: .value("目标", pt.y))
                                        .foregroundStyle(tokens.plotBlue)
                                        .lineStyle(StrokeStyle(lineWidth: 3))
                                }
                            }
                            .chartYScale(domain: 0...12)
                            .frame(height: 230)
                        }
                        .padding(18)
                        .background(tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

                        // Quick Slot Binding & Machine Lever Slot Write
                        VStack(alignment: .leading, spacing: 12) {
                            Text(store.tr("绑定到首页 5 个快捷槽位", "Assign to Home Quick Slots"))
                                .font(.system(size: 16 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                                ForEach(0..<5, id: \.self) { idx in
                                    let bound = idx < store.quickSlotIds.count && store.quickSlotIds[idx] == curve.id
                                    Button {
                                        store.setQuickSlot(index: idx, curveId: curve.id)
                                        store.showBanner("已将「\(curve.name)」设为首页槽位 \(idx + 1)")
                                    } label: {
                                        Text(bound ? store.tr("槽位 \(idx + 1) ✓", "Slot \(idx + 1) ✓") : store.tr("设为槽位 \(idx + 1)", "Slot \(idx + 1)"))
                                            .font(.system(size: 14 * fs, weight: .semibold))
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(bound ? tokens.activeFill : tokens.stableSurface)
                                            .foregroundStyle(bound ? tokens.accent : tokens.ink)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(bound ? tokens.accent : tokens.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Divider()

                            detailLayout {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.tr("写入咖啡机机身拨杆配方槽位", "Save to Machine Lever Slot"))
                                        .font(.system(size: 14 * fs, weight: .semibold))
                                        .foregroundStyle(tokens.ink)
                                    Text(store.tr("将配方保存到机器槽位 1–5，供机身拨杆离线使用（需连接就绪）", "Stores recipe in machine memory slot 1–5"))
                                        .font(.system(size: 12 * fs))
                                        .foregroundStyle(tokens.muted)
                                }
                                Spacer()
                                HStack(spacing: 8) {
                                ForEach(1...5, id: \.self) { slot in
                                    Button("\(slot)") {
                                        confirmLeverWriteSlot = slot
                                    }
                                    .font(.system(size: 14 * fs, weight: .bold))
                                    .frame(width: 48, height: 48)
                                    .background(tokens.stableSurface)
                                    .foregroundStyle(tokens.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                                    .buttonStyle(.plain)
                                }
                                }
                            }
                        }
                        .padding(18)
                        .background(tokens.paper)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

                        // Stage Breakdown
                        VStack(alignment: .leading, spacing: 10) {
                            Text(store.tr("分段控制明细（共 \(curve.segmentCount) 段）", "Stage Parameters (\(curve.segmentCount) Stages)"))
                                .font(.system(size: 16 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                            ForEach(0..<min(curve.segmentCount, 4), id: \.self) { i in
                                let isFlow = curve.variableFlowLogic && (i > 0 || (!curve.isFactory && curve.firstSegmentFlowMode))
                                HStack {
                                    Text(store.tr("第 \(i + 1) 段", "Stage \(i + 1)"))
                                        .font(.system(size: 14 * fs, weight: .bold))
                                        .foregroundStyle(tokens.ink)
                                    if i == 0 && curve.firstDurationSeconds > 0 {
                                        Text(store.tr("首段时长 \(curve.firstDurationSeconds)s", "1st Duration \(curve.firstDurationSeconds)s"))
                                            .font(.system(size: 12 * fs))
                                            .foregroundStyle(tokens.muted)
                                    }
                                    Spacer()
                                    Text("\(String(format: "%.1f", Double(curve.targets[i]) / 10.0)) \(isFlow ? "mL/s" : "bar") · \(curve.segmentFlowMl[i]) mL")
                                        .font(.system(size: 14 * fs, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(tokens.accent)
                                }
                                .padding(12)
                                .background(tokens.stableSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                            }
                        }
                        .padding(18)
                        .background(tokens.paper)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

                        if !curve.tips.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(store.tr("冲煮建议与风味说明", "Brewing Notes"))
                                    .font(.system(size: 16 * fs, weight: .bold))
                                    .foregroundStyle(tokens.ink)
                                Text(curve.tips)
                                    .font(.system(size: 14 * fs))
                                    .foregroundStyle(tokens.muted)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(tokens.paper)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
                        }

                        // Edit / Clone / Delete Actions
                        HStack(spacing: 12) {
                            Button {
                                var copy = curve
                                if curve.isFactory {
                                    copy.id = "draft-\(UUID().uuidString.lowercased())"
                                    copy.isFactory = false
                                    copy.name = "\(curve.name) (副本)"
                                }
                                editingCurve = copy
                                showEditor = true
                            } label: {
                                Label(curve.isFactory ? store.tr("基于此曲线创建自建配方", "Clone as Custom Curve") : store.tr("编辑自定义配方", "Edit Custom Curve"),
                                      systemImage: "slider.horizontal.3")
                                    .font(.system(size: 14 * fs, weight: .semibold))
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 48)
                                    .background(tokens.stableSurface)
                                    .foregroundStyle(tokens.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            if !curve.isFactory {
                                Button {
                                    store.deleteCustomCurve(id: curve.id)
                                    selectedCurveId = store.activeCurveId
                                } label: {
                                    Label(store.tr("删除配方", "Delete"), systemImage: "trash")
                                        .font(.system(size: 14 * fs, weight: .semibold))
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 48)
                                        .background(tokens.stableSurface)
                                        .foregroundStyle(tokens.dangerStop)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(24)
                }
            }
            .frame(maxWidth: .infinity)
        }
        }
        .onAppear {
            selectedCurveId = store.activeCurveId
            if let c = store.pendingEditorCurve { editingCurve = c; showEditor = true; store.pendingEditorCurve = nil }
        }
        .onChange(of: store.pendingEditorCurve) { c in
            if let c { editingCurve = c; showEditor = true; store.pendingEditorCurve = nil }
        }
        .sheet(isPresented: $showEditor) {
            CustomCurveEditorSheet(initial: editingCurve) { saved in
                store.saveCustomCurve(saved)
                selectedCurveId = saved.id
            }
            .environmentObject(store)
        }
        .sheet(item: $importedCandidate) { cand in
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text(cand.name).font(.title3.bold())
                    Text("\(cand.variableFlowLogic ? "变流" : "变压") · \(cand.temperatureC)°C · 水量 \(cand.flowMl)mL · 目标液重 \(String(format: "%.1f", cand.targetWeightGrams))g")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(24)
                .navigationTitle("确认导入剪贴板配方")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { importedCandidate = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            store.saveCustomCurve(cand)
                            selectedCurveId = cand.id
                            importedCandidate = nil
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            store.tr("确认写入咖啡机拨杆槽位 \(confirmLeverWriteSlot ?? 1)？", "Write to Machine Lever Slot?"),
            isPresented: Binding(get: { confirmLeverWriteSlot != nil }, set: { if !$0 { confirmLeverWriteSlot = nil } }),
            titleVisibility: .visible
        ) {
            if let slot = confirmLeverWriteSlot, let curve = selectedCurve {
                Button(store.tr("确认写入槽位 \(slot)", "Write Slot \(slot)")) {
                    store.writeStoredLeverRecipe(curve: curve, slot: slot)
                    confirmLeverWriteSlot = nil
                }
            }
            Button(store.tr("取消", "Cancel"), role: .cancel) { confirmLeverWriteSlot = nil }
        }
    }

    @ViewBuilder
    private func legacyCurveListView(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let items = store.legacyCurves?.curves ?? []
        if items.isEmpty {
            VStack(spacing: 10) {
                Text(store.tr("尚未导入旧版只读曲线 JSON", "No legacy curves imported"))
                    .font(.system(size: 14 * fs))
                    .foregroundStyle(tokens.muted)
                Text(store.tr("可在「历史」或「设置 → 备份与恢复」中导入旧版曲线文件", "Import legacy JSON in History or Settings"))
                    .font(.system(size: 12 * fs))
                    .foregroundStyle(tokens.muted)
            }
            .padding(32)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.system(size: 15 * fs, weight: .bold)).foregroundStyle(tokens.ink)
                            Text("槽位 #\(item.index + 1) · \(item.temperatureC.map { "\($0)°C" } ?? "--") · \(item.waterMl.map { "\($0)mL" } ?? "--") · 只读")
                                .font(.system(size: 12 * fs))
                                .foregroundStyle(tokens.muted)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(16)
            }
        }
    }
}

struct CustomCurveEditorSheet: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.dismiss) var dismiss
    let onSave: (HoyiCurve) -> Void

    @State private var id: String
    @State private var name: String
    @State private var category: CurveCategory
    @State private var temperatureC: Int
    @State private var preinfusionSeconds: Int
    @State private var firstDurationSeconds: Int
    @State private var variableFlowLogic: Bool
    @State private var firstSegmentFlowMode: Bool
    @State private var pressureLogic: Bool
    @State private var segmentCount: Int
    @State private var targets: [Int]
    @State private var segmentFlowMl: [Int]
    @State private var totalWaterLimitMl: Int
    @State private var targetWeightTenthsG: Int
    @State private var weightCompTenthsG: Int
    @State private var tips: String

    init(initial: HoyiCurve?, onSave: @escaping (HoyiCurve) -> Void) {
        self.onSave = onSave
        let rawId = initial?.id ?? "draft-\(UUID().uuidString.lowercased())"
        _id = State(initialValue: rawId.hasPrefix("draft-") ? rawId : "draft-\(UUID().uuidString.lowercased())")
        _name = State(initialValue: initial?.name ?? "我的自定义配方")
        _category = State(initialValue: initial?.category ?? .medium)
        _temperatureC = State(initialValue: initial?.temperatureC ?? 92)
        _preinfusionSeconds = State(initialValue: initial?.preinfusionSeconds ?? 5)
        _firstDurationSeconds = State(initialValue: initial?.firstDurationSeconds ?? 5)
        _variableFlowLogic = State(initialValue: initial?.variableFlowLogic ?? false)
        _firstSegmentFlowMode = State(initialValue: initial?.firstSegmentFlowMode ?? false)
        _pressureLogic = State(initialValue: initial?.pressureLogic ?? false)
        _segmentCount = State(initialValue: initial?.segmentCount ?? 3)
        _targets = State(initialValue: Array(((initial?.targets ?? [30, 90, 60, 0]) + [0, 0, 0, 0]).prefix(4)))
        _segmentFlowMl = State(initialValue: Array(((initial?.segmentFlowMl ?? [15, 35, 15, 0]) + [0, 0, 0, 0]).prefix(4)))
        _totalWaterLimitMl = State(initialValue: initial?.flowMl ?? 65)
        _targetWeightTenthsG = State(initialValue: initial?.weightTenthsGram ?? 360)
        _weightCompTenthsG = State(initialValue: initial?.weightCompensationTenthsGram ?? 0)
        _tips = State(initialValue: initial?.tips ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本参数与控制模式") {
                    TextField("配方名称", text: $name)
                    Picker("烘焙度标签", selection: $category) {
                        ForEach(CurveCategory.allCases) { c in Text(c.title(store.isEn)).tag(c) }
                    }
                    Toggle("变流控制模式（关闭为变压控制）", isOn: $variableFlowLogic)
                        .onChange(of: variableFlowLogic) { isFlow in
                            if isFlow && segmentCount < 2 { segmentCount = 2 }
                        }
                    Toggle(variableFlowLogic ? "变流逻辑：快速 Hs（关闭为慢速 Ls）" : "压力逻辑：跟随（关闭为恒压）", isOn: $pressureLogic)
                    if variableFlowLogic {
                        Toggle("第 1 段也使用流速目标（默认第 1 段按压力建压）", isOn: $firstSegmentFlowMode)
                    }
                    Stepper("冲泡水温：\(temperatureC) °C", value: $temperatureC, in: 75...105)
                    Stepper("预浸泡时长：\(preinfusionSeconds) 秒", value: $preinfusionSeconds, in: 0...30)
                    Stepper("第 1 段保持时长：\(firstDurationSeconds) 秒", value: $firstDurationSeconds, in: 0...60)
                    Stepper("启用分段数：\(segmentCount) 段", value: $segmentCount, in: (variableFlowLogic ? 2 : 1)...4)
                }

                Section("目标液重与总水量上限") {
                    Stepper("目标液重：\(String(format: "%.1f", Double(targetWeightTenthsG) / 10.0)) g（0 为不设液重）", value: $targetWeightTenthsG, in: 0...1500, step: 10)
                    Stepper("停水提前量补偿：\(String(format: "%.1f", Double(weightCompTenthsG) / 10.0)) g", value: $weightCompTenthsG, in: 0...50, step: 5)
                    Stepper("咖啡机总水量上限：\(totalWaterLimitMl) mL", value: $totalWaterLimitMl, in: 15...250, step: 5)
                }

                Section("各段目标与分配水量") {
                    ForEach(0..<segmentCount, id: \.self) { i in
                        let isFlow = variableFlowLogic && (i > 0 || firstSegmentFlowMode)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("第 \(i + 1) 段（\(isFlow ? "流速 mL/s" : "压力 bar")）").font(.subheadline.bold())
                            Stepper("目标值：\(String(format: "%.1f", Double(targets[i]) / 10.0)) \(isFlow ? "mL/s" : "bar")",
                                    value: $targets[i],
                                    in: 10...(isFlow ? 80 : 120),
                                    step: 5)
                            Stepper("本段水量：\(segmentFlowMl[i]) mL", value: $segmentFlowMl[i], in: 5...150, step: 5)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("风味与研磨建议") {
                    TextEditor(text: $tips).frame(height: 80)
                }
            }
            .navigationTitle("编辑自定义配方")
            .font(.system(size: 16 * store.fontScale))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存配方") {
                        let sumMl = segmentFlowMl.prefix(segmentCount).reduce(0, +)
                        let curve = HoyiCurve(
                            id: id,
                            isFactory: false,
                            category: category,
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自定义配方" : name,
                            tips: tips,
                            flowMl: max(totalWaterLimitMl, sumMl),
                            weightTenthsGram: targetWeightTenthsG,
                            weightCompensationTenthsGram: weightCompTenthsG,
                            preinfusionSeconds: preinfusionSeconds,
                            temperatureC: temperatureC,
                            pressureLogic: pressureLogic,
                            variableFlowLogic: variableFlowLogic,
                            firstSegmentFlowMode: variableFlowLogic && firstSegmentFlowMode,
                            segmentCount: segmentCount,
                            targets: targets,
                            segmentFlowMl: segmentFlowMl,
                            firstDurationSeconds: firstDurationSeconds
                        )
                        onSave(curve)
                        dismiss()
                    }
                }
            }
        }
    }
}
