import SwiftUI
import Charts

struct CurveLibraryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var searchText = ""
    @State private var filter: String = "all"
    @State private var selectedCurveId: String? = "factory-v3-001"
    @State private var showEditor = false
    @State private var editingCurve: HoyiCurve? = nil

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
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(searchText) || $0.tips.localizedCaseInsensitiveContains(searchText) }
    }

    private var selectedCurve: HoyiCurve? {
        store.allCurves.first { $0.id == (selectedCurveId ?? store.activeCurveId) } ?? filteredCurves.first
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Column: Filter + List
            VStack(spacing: 10) {
                HStack {
                    TextField("搜索 100 条工厂曲线或自建配方...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        editingCurve = nil
                        showEditor = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
                .padding(.top, 12)

                Picker("分类", selection: $filter) {
                    Text("全部").tag("all")
                    Text("自建").tag("custom")
                    Text("深烘").tag("dark")
                    Text("中烘").tag("medium")
                    Text("浅烘").tag("light")
                    Text("极限").tag("super")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                List(filteredCurves, selection: $selectedCurveId) { curve in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(curve.name).font(.headline)
                            Spacer()
                            Text(curve.isFactory ? curve.category.title : "自建")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        Text("\(curve.temperatureC)°C · \(curve.flowMl)ml · 预浸 \(curve.preinfusionSeconds)s · \(curve.variableFlowLogic ? "变流" : "变压")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .tag(curve.id)
                }
                .listStyle(.insetGrouped)
            }
            .frame(minWidth: 360, idealWidth: 420, maxWidth: 460)

            Divider()

            // Right Column: Curve Inspector & Preview Chart
            ScrollView {
                if let curve = selectedCurve {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(curve.name).font(.title2.bold())
                                Text("ID: \(curve.id) · \(curve.isFactory ? "工厂曲线 (\(curve.category.title))" : "本机自定义配方")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("设为当前萃取曲线") {
                                store.activeCurveId = curve.id
                                store.persistState()
                                store.showBanner("已切换当前曲线：\(curve.name)")
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        // Curve Profile Chart
                        let pts = curve.previewPoints()
                        Chart {
                            ForEach(Array(pts.enumerated()), id: \.offset) { _, pt in
                                AreaMark(x: .value("时间", pt.x), y: .value("目标", pt.y))
                                    .foregroundStyle(store.appearance.palette.accentColor.opacity(0.18))
                                LineMark(x: .value("时间", pt.x), y: .value("目标", pt.y))
                                    .foregroundStyle(store.appearance.palette.accentColor)
                                    .lineStyle(StrokeStyle(lineWidth: 3))
                            }
                        }
                        .chartYScale(domain: 0...12)
                        .frame(height: 240)
                        .padding()
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                        // Bind to Quick Slots 1-5
                        VStack(alignment: .leading, spacing: 8) {
                            Text("绑定到首页快捷槽位").font(.headline)
                            HStack(spacing: 10) {
                                ForEach(0..<5, id: \.self) { idx in
                                    Button("槽位 \(idx + 1)") {
                                        store.setQuickSlot(index: idx, curveId: curve.id)
                                        store.showBanner("已将「\(curve.name)」绑定到快捷槽位 \(idx + 1)")
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }

                        // Segment Table
                        VStack(alignment: .leading, spacing: 8) {
                            Text("分段参数（共 \(curve.segmentCount) 段）").font(.headline)
                            ForEach(0..<min(curve.segmentCount, 4), id: \.self) { i in
                                HStack {
                                    Text("第 \(i + 1) 段").font(.subheadline.bold())
                                    Spacer()
                                    Text("目标：\(String(format: "%.1f", Double(curve.targets[i]) / 10.0)) \(curve.variableFlowLogic ? "ml/s" : "bar")")
                                    Text("· 水量：\(curve.segmentFlowMl[i]) ml")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(.thinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }

                        if !curve.tips.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("配方说明与研磨建议").font(.headline)
                                Text(curve.tips).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .padding()
                            .background(.regularMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        HStack {
                            if !curve.isFactory {
                                Button("编辑配方") {
                                    editingCurve = curve
                                    showEditor = true
                                }
                                .buttonStyle(.bordered)

                                Button("删除配方", role: .destructive) {
                                    store.deleteCustomCurve(id: curve.id)
                                }
                                .buttonStyle(.bordered)
                            }
                            if let json = encodeCurveJson(curve) {
                                ShareLink(item: json) {
                                    Label("分享配方 JSON", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(24)
                } else {
                    Text("请在左侧选择一条萃取曲线").foregroundStyle(.secondary).padding(40)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showEditor) {
            CustomCurveEditorSheet(initial: editingCurve) { saved in
                store.saveCustomCurve(saved)
                selectedCurveId = saved.id
            }
        }
    }

    private func encodeCurveJson(_ curve: HoyiCurve) -> String? {
        let enc = JSONEncoder()
        enc.outputFormatting = .prettyPrinted
        guard let data = try? enc.encode(curve) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

struct CustomCurveEditorSheet: View {
    @Environment(\.dismiss) var dismiss
    let onSave: (HoyiCurve) -> Void

    @State private var id: String
    @State private var name: String
    @State private var category: CurveCategory
    @State private var temperatureC: Int
    @State private var preinfusionSeconds: Int
    @State private var variableFlowLogic: Bool
    @State private var segmentCount: Int
    @State private var targets: [Int]
    @State private var segmentFlowMl: [Int]
    @State private var tips: String

    init(initial: HoyiCurve?, onSave: @escaping (HoyiCurve) -> Void) {
        self.onSave = onSave
        _id = State(initialValue: initial?.id ?? "custom-\(UUID().uuidString.prefix(8))")
        _name = State(initialValue: initial?.name ?? "我的 iPad 自定义配方")
        _category = State(initialValue: initial?.category ?? .medium)
        _temperatureC = State(initialValue: initial?.temperatureC ?? 92)
        _preinfusionSeconds = State(initialValue: initial?.preinfusionSeconds ?? 5)
        _variableFlowLogic = State(initialValue: initial?.variableFlowLogic ?? false)
        _segmentCount = State(initialValue: initial?.segmentCount ?? 3)
        _targets = State(initialValue: initial?.targets ?? [30, 90, 60, 0])
        _segmentFlowMl = State(initialValue: initial?.segmentFlowMl ?? [15, 35, 15, 0])
        _tips = State(initialValue: initial?.tips ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("配方名称", text: $name)
                    Picker("烘焙分类", selection: $category) {
                        ForEach(CurveCategory.allCases) { c in Text(c.title).tag(c) }
                    }
                    Toggle("变流模式（关闭为变压模式）", isOn: $variableFlowLogic)
                    Stepper("冲煮温度：\(temperatureC) °C", value: $temperatureC, in: 75...105)
                    Stepper("预浸泡时长：\(preinfusionSeconds) 秒", value: $preinfusionSeconds, in: 0...30)
                    Stepper("分段数：\(segmentCount) 段", value: $segmentCount, in: 2...4)
                }

                Section("各段目标（\(variableFlowLogic ? "0.1 ml/s 单位" : "0.1 bar 单位")）与水量") {
                    ForEach(0..<segmentCount, id: \.self) { i in
                        HStack {
                            Text("第 \(i + 1) 段")
                            Spacer()
                            Stepper(
                                "目标 \(String(format: "%.1f", Double(targets[i]) / 10.0))",
                                value: $targets[i],
                                in: 10...(variableFlowLogic ? 100 : 120),
                                step: 5
                            )
                            Stepper("水量 \(segmentFlowMl[i])ml", value: $segmentFlowMl[i], in: 5...150, step: 5)
                        }
                    }
                }

                Section("备注") {
                    TextEditor(text: $tips).frame(height: 80)
                }
            }
            .navigationTitle("编辑自定义曲线")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let totalMl = segmentFlowMl.prefix(segmentCount).reduce(0, +)
                        let curve = HoyiCurve(
                            id: id,
                            isFactory: false,
                            category: category,
                            name: name.isEmpty ? "自定义配方" : name,
                            tips: tips,
                            flowMl: max(totalMl, 10),
                            weightTenthsGram: 360,
                            weightCompensationTenthsGram: 0,
                            preinfusionSeconds: preinfusionSeconds,
                            temperatureC: temperatureC,
                            pressureLogic: variableFlowLogic,
                            variableFlowLogic: variableFlowLogic,
                            segmentCount: segmentCount,
                            targets: targets,
                            segmentFlowMl: segmentFlowMl,
                            firstDurationSeconds: 5
                        )
                        onSave(curve)
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 540)
    }
}
