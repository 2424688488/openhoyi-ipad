import SwiftUI

struct BeanInventoryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var selectedBatchId: String? = nil
    @State private var showAddSheet = false
    @State private var presetSameBean: CoffeeBean? = nil
    @State private var doseInputGrams: String = "18.0"
    @State private var showAdjustSheet = false
    @State private var adjustDeltaGrams: String = ""
    @State private var adjustReason: String = ""

    private var selectedBatch: BeanBatchBalance? {
        store.beanBatches.first { $0.batch.id == selectedBatchId } ?? store.beanBatches.first
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Column: Batch List & Actions
            VStack(spacing: 10) {
                HStack {
                    Text("豆子批次库存 (\(store.beanBatches.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        presetSameBean = nil
                        showAddSheet = true
                    } label: {
                        Label("新增入库", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
                .padding(.top, 12)

                if let warn = store.beanCorruptionWarning {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(warn).font(.caption)
                    }
                    .padding(10)
                    .background(Color.red.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)
                }

                if let pending = store.pendingBeanDose {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(pending.confirmed ? "已确认本次用豆（待关联下一杯）" : "待确认用豆（未扣库存）", systemImage: pending.confirmed ? "checkmark.seal.fill" : "clock.badge.questionmark")
                                .font(.caption.bold())
                                .foregroundStyle(pending.confirmed ? .green : .orange)
                            Spacer()
                            Button("取消") { store.cancelPendingBeanDose() }
                                .font(.caption)
                        }
                        Text("\(pending.beanName) · \(String(format: "%.2f", Double(pending.doseMg) / 1000.0)) g")
                            .font(.subheadline.bold())
                        if !pending.confirmed {
                            Button("确认用豆并扣库存") { store.confirmPendingBeanDose() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                List(store.beanBatches, selection: $selectedBatchId) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(item.batch.bean.name).font(.headline)
                            Spacer()
                            Text("\(String(format: "%.1f", item.balanceGrams)) / \(String(format: "%.0f", item.initialGrams)) g")
                                .font(.subheadline.monospacedDigit().bold())
                        }
                        ProgressView(value: item.remainingRatio)
                            .tint(item.remainingRatio < 0.2 ? .orange : store.appearance.palette.accentColor)
                        HStack {
                            if !item.batch.bean.roaster.isEmpty {
                                Text(item.batch.bean.roaster)
                            }
                            if let r = item.batch.roastedOn {
                                Text("烘焙 \(r.formatted(date: .numeric, time: .omitted))")
                            }
                            Spacer()
                            Text("\(Int(item.remainingRatio * 100))%")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .tag(item.batch.id)
                }
                .listStyle(.insetGrouped)

                HStack {
                    if let url = store.exportBeanInventoryURL() {
                        ShareLink(item: url) {
                            Label("导出库存与流水 JSON", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .frame(minWidth: 360, idealWidth: 420, maxWidth: 460)

            Divider()

            // Right Column: Selected Batch Inspector
            ScrollView {
                if let item = selectedBatch {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.batch.bean.name).font(.title2.bold())
                                Text("批次 \(item.batch.id)\(item.batch.bean.roaster.isEmpty ? "" : " · \(item.batch.bean.roaster)")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("同豆新批次") {
                                presetSameBean = item.batch.bean
                                showAddSheet = true
                            }
                            .buttonStyle(.bordered)
                            Button("调整库存") {
                                adjustDeltaGrams = ""
                                adjustReason = ""
                                showAdjustSheet = true
                            }
                            .buttonStyle(.bordered)
                        }

                        // Remaining Balance & Dates
                        HStack(spacing: 16) {
                            VStack(alignment: .leading) {
                                Text("当前余量").font(.caption).foregroundStyle(.secondary)
                                Text("\(String(format: "%.2f", item.balanceGrams)) g")
                                    .font(.title.bold().monospacedDigit())
                            }
                            Divider().frame(height: 36)
                            VStack(alignment: .leading) {
                                Text("初始入库").font(.caption).foregroundStyle(.secondary)
                                Text("\(String(format: "%.1f", item.initialGrams)) g")
                                    .font(.title3.monospacedDigit())
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                if let d = item.batch.purchasedOn { Text("购买：\(d.formatted(date: .numeric, time: .omitted))") }
                                if let d = item.batch.roastedOn { Text("烘焙：\(d.formatted(date: .numeric, time: .omitted))") }
                                if let d = item.batch.openedOn { Text("开封：\(d.formatted(date: .numeric, time: .omitted))") }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                        // Two-Step Dose Selection ("本次用豆")
                        VStack(alignment: .leading, spacing: 10) {
                            Text("本次用豆（两步确认，保存不扣库存）").font(.headline)
                            HStack(spacing: 12) {
                                TextField("粉重 (g)", text: $doseInputGrams)
                                    .textFieldStyle(.roundedBorder)
                                    .keyboardType(.decimalPad)
                                    .frame(width: 120)
                                Button("读取当前秤重") {
                                    if !store.isExtracting && store.isScaleReady && store.scaleWeightG > 0 {
                                        doseInputGrams = String(format: "%.2f", store.scaleWeightG)
                                    } else {
                                        store.showBanner("需在未萃取、电子秤已连接且读数大于 0 时读取称粉重量")
                                    }
                                }
                                .buttonStyle(.bordered)
                                Button("保存本次用豆") {
                                    if let g = Double(doseInputGrams), g > 0 {
                                        store.savePendingBeanDose(batch: item.batch, grams: g)
                                    } else {
                                        store.showBanner("请输入有效的用豆克数")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Text("说明：仅保存选择不扣减库存；点击左侧「确认用豆并扣库存」后，将通过幂等事件扣减并自动关联下一杯萃取记录（不会自动启动机器）。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                        // Linked Shots ("本批萃取")
                        let linkedShots = store.history.filter { $0.beanBatchId == item.batch.id }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("本批萃取 (\(linkedShots.count))").font(.headline)
                            if linkedShots.isEmpty {
                                Text("暂无已关联到本批次的萃取记录。").font(.caption).foregroundStyle(.secondary)
                            } else {
                                ForEach(linkedShots) { shot in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(shot.curveName).font(.subheadline.bold())
                                            Text(shot.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                .font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if let dose = shot.beanDoseMg {
                                            Text("用豆 \(String(format: "%.1f", Double(dose) / 1000.0))g")
                                                .font(.caption.monospacedDigit())
                                        }
                                        Text("\(shot.durationSec)s · \(String(format: "%.1f", shot.finalWeightG))g")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(10)
                                    .background(.thinMaterial)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }

                        // Batch Ledger ("库存流水")
                        let batchEvents = store.beanEvents.filter { $0.batchId == item.batch.id }.reversed()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("本批库存流水 (\(batchEvents.count))").font(.headline)
                            ForEach(Array(batchEvents)) { ev in
                                HStack {
                                    Text(ev.kind.title)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(ev.deltaMg >= 0 ? Color.green.opacity(0.18) : Color.orange.opacity(0.18))
                                        .clipShape(Capsule())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(ev.deltaMg >= 0 ? "+" : "")\(String(format: "%.2f", Double(ev.deltaMg) / 1000.0)) g → 余 \(String(format: "%.2f", Double(ev.balanceMg) / 1000.0)) g")
                                            .font(.subheadline.monospacedDigit())
                                        if let r = ev.reason, !r.isEmpty {
                                            Text("原因：\(r)").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(ev.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(.thinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "shippingbox")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("暂无豆子批次，点击左侧「新增入库」录入第一批咖啡豆。")
                            .foregroundStyle(.secondary)
                    }
                    .padding(60)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showAddSheet) {
            AddBeanBatchSheet(presetBean: presetSameBean) { name, roaster, grams, purchased, roasted, opened, notes in
                store.addBeanBatch(
                    beanName: name,
                    roaster: roaster,
                    initialGrams: grams,
                    purchasedOn: purchased,
                    roastedOn: roasted,
                    openedOn: opened,
                    notes: notes,
                    existingBeanId: presetSameBean?.id
                )
            }
        }
        .sheet(isPresented: $showAdjustSheet) {
            NavigationStack {
                Form {
                    Section("调整库存（正数增加，负数减少，必填原因）") {
                        TextField("调整克重，例如 +2.0 或 -5.0", text: $adjustDeltaGrams)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("调整原因（必填）", text: $adjustReason)
                    }
                }
                .navigationTitle("调整批次库存")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdjustSheet = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确认调整") {
                            if let item = selectedBatch, let g = Double(adjustDeltaGrams) {
                                store.adjustBeanBatch(batchId: item.batch.id, deltaGrams: g, reason: adjustReason)
                                showAdjustSheet = false
                            } else {
                                store.showBanner("请输入有效的正负克重")
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 460, minHeight: 280)
        }
    }
}

private struct AddBeanBatchSheet: View {
    @Environment(\.dismiss) var dismiss
    let presetBean: CoffeeBean?
    let onSave: (String, String, Double, Date?, Date?, Date?, String) -> Void

    @State private var name: String
    @State private var roaster: String
    @State private var gramsText: String = "250"
    @State private var hasPurchased = true
    @State private var purchasedDate = Date()
    @State private var hasRoasted = true
    @State private var roastedDate = Date()
    @State private var hasOpened = false
    @State private var openedDate = Date()
    @State private var notes = ""

    init(presetBean: CoffeeBean?, onSave: @escaping (String, String, Double, Date?, Date?, Date?, String) -> Void) {
        self.presetBean = presetBean
        self.onSave = onSave
        _name = State(initialValue: presetBean?.name ?? "")
        _roaster = State(initialValue: presetBean?.roaster ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("咖啡豆信息") {
                    TextField("豆名（必填）", text: $name)
                    TextField("烘焙商（可选）", text: $roaster)
                    TextField("入库重量 (g)", text: $gramsText)
                        .keyboardType(.decimalPad)
                }
                Section("日期记录") {
                    Toggle("记录购买日期", isOn: $hasPurchased)
                    if hasPurchased { DatePicker("购买日期", selection: $purchasedDate, displayedComponents: .date) }
                    Toggle("记录烘焙日期", isOn: $hasRoasted)
                    if hasRoasted { DatePicker("烘焙日期", selection: $roastedDate, displayedComponents: .date) }
                    Toggle("记录开封日期", isOn: $hasOpened)
                    if hasOpened { DatePicker("开封日期", selection: $openedDate, displayedComponents: .date) }
                }
                Section("批次备注") {
                    TextEditor(text: $notes).frame(height: 70)
                }
            }
            .navigationTitle(presetBean == nil ? "新增豆子入库" : "同豆新批次入库")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认入库") {
                        let g = Double(gramsText) ?? 0
                        onSave(
                            name,
                            roaster,
                            g,
                            hasPurchased ? purchasedDate : nil,
                            hasRoasted ? roastedDate : nil,
                            hasOpened ? openedDate : nil,
                            notes
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (Double(gramsText) ?? 0) <= 0)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 520)
    }
}
