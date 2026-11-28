import SwiftUI

struct BeanInventoryView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedBatchId: String? = nil
    @State private var detailTab: String = "detail" // detail | dose | ledger | shots
    @State private var showAddSheet = false
    @State private var presetSameBean: CoffeeBean? = nil
    @State private var doseInputGrams: String = "18.0"
    @State private var showAdjustSheet = false
    @State private var adjustDeltaGrams: String = ""
    @State private var adjustReason: String = ""

    private var selectedBatch: BeanBatchBalance? {
        store.beanBatches.first { $0.batch.id == selectedBatchId } ?? store.beanBatches.first
    }

    private var totalRemainingGrams: Double {
        store.beanBatches.reduce(0.0) { $0 + $1.balanceGrams }
    }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        GeometryReader { geometry in
        let wide = geometry.size.width >= 900
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let headerLayout = geometry.size.width >= 700 ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        let detailLayout = geometry.size.width - (wide ? 400 : 0) >= 720 ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        VStack(spacing: 0) {
            // Top Summary Bar (Matches Codex 08-豆子库存-离线预览.png)
            headerLayout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.tr("咖啡豆库存与批次台账", "Coffee Bean Inventory"))
                        .font(.system(size: 21 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Text(store.tr("在库 \(store.beanBatches.count) 批 · 总余量 \(String(format: "%.1f", totalRemainingGrams)) g · 流水记录 \(store.beanEvents.count) 条",
                                  "\(store.beanBatches.count) batches · Total \(String(format: "%.1f", totalRemainingGrams)) g"))
                        .font(.system(size: 13 * fs))
                        .monospacedDigit()
                        .foregroundStyle(tokens.muted)
                }
                if geometry.size.width >= 700 { Spacer() }
                HStack(spacing: 12) {
                if let url = store.exportBeanInventoryURL() {
                    ShareLink(item: url) {
                        Label(store.tr("导出库存", "Export"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.ink)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    presetSameBean = nil
                    showAddSheet = true
                } label: {
                    Label(store.tr("新增入库", "Add Batch"), systemImage: "plus")
                        .font(.system(size: 14 * fs, weight: .bold))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .background(tokens.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(tokens.paper)
            .overlay(alignment: .bottom) {
                Rectangle().fill(tokens.line).frame(height: 1)
            }

            layout {
                // Left Column: Pending Dose Card + Batch List
                VStack(spacing: 12) {
                    if let warn = store.beanCorruptionWarning {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            Text(warn).font(.system(size: 12 * fs)).foregroundStyle(tokens.ink)
                        }
                        .padding(12)
                        .background(Color.red.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 16)
                    }

                    if let pending = store.pendingBeanDose {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(pending.confirmed ? store.tr("已扣库存 · 待关联下一杯", "Confirmed · Ready for Shot") : store.tr("本次用豆草稿（未扣库存）", "Draft Dose (Not Deducted)"),
                                      systemImage: pending.confirmed ? "checkmark.seal.fill" : "scalemass.fill")
                                    .font(.system(size: 13 * fs, weight: .bold))
                                    .foregroundStyle(pending.confirmed ? tokens.accent : .orange)
                                Spacer()
                                Button(store.tr("取消", "Clear")) { store.cancelPendingBeanDose() }
                                    .font(.system(size: 12 * fs, weight: .semibold))
                                    .foregroundStyle(tokens.muted)
                            }
                            Text("\(pending.beanName) · \(String(format: "%.1f", Double(pending.doseMg) / 1000.0)) g")
                                .font(.system(size: 16 * fs, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(tokens.ink)
                            if !pending.confirmed {
                                Button {
                                    store.confirmPendingBeanDose()
                                } label: {
                                    Text(store.tr("确认用豆并扣减库存", "Confirm & Deduct Stock"))
                                        .font(.system(size: 14 * fs, weight: .bold))
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(tokens.accent)
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                        .background(tokens.activeFill)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.accent, lineWidth: 1))
                        .padding(.horizontal, 16)
                    }

                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(store.beanBatches) { item in
                                let active = selectedBatch?.batch.id == item.batch.id
                                Button {
                                    selectedBatchId = item.batch.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(item.batch.bean.name)
                                                .font(.system(size: 16 * fs, weight: .bold))
                                                .foregroundStyle(tokens.ink)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(String(format: "%.1f", item.balanceGrams)) / \(String(format: "%.0f", item.initialGrams)) g")
                                                .font(.system(size: 14 * fs, weight: .bold))
                                                .monospacedDigit()
                                                .foregroundStyle(tokens.accent)
                                        }

                                        GeometryReader { barGeo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(tokens.line).frame(height: 7)
                                                Capsule()
                                                    .fill(item.remainingRatio < 0.2 ? Color.orange : tokens.ring)
                                                    .frame(width: max(6, barGeo.size.width * CGFloat(item.remainingRatio)), height: 7)
                                            }
                                        }
                                        .frame(height: 7)

                                        HStack {
                                            Text(item.batch.bean.roaster.isEmpty ? store.tr("自选烘焙", "Roaster") : item.batch.bean.roaster)
                                            if let r = item.batch.roastedOn {
                                                Text("· \(store.tr("烘焙", "Roast")) \(r.formatted(date: .numeric, time: .omitted))")
                                            }
                                            Spacer()
                                            Text("\(Int(item.remainingRatio * 100))%")
                                                .monospacedDigit()
                                        }
                                        .font(.system(size: 12 * fs))
                                        .foregroundStyle(tokens.muted)
                                    }
                                    .padding(14)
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
                .padding(.top, 14)
                .frame(width: wide ? 400 : nil)
                .frame(maxWidth: wide ? nil : .infinity)
                .frame(height: wide ? nil : min(340, geometry.size.height * 0.4))
                .background(tokens.paper)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(tokens.line).frame(width: 1)
                }

                // Right Column: Codex-08 Tabbed Batch Inspector
                ScrollView {
                    if let item = selectedBatch {
                        VStack(alignment: .leading, spacing: 18) {
                            // Batch Header + Same-Bean New Batch + Adjust Stock
                            detailLayout {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.batch.bean.name)
                                        .font(.system(size: 24 * fs, weight: .bold))
                                        .foregroundStyle(tokens.ink)
                                    Text("\(item.batch.bean.roaster.isEmpty ? store.tr("独立批次", "Batch") : item.batch.bean.roaster) · ID: \(item.batch.id)")
                                        .font(.system(size: 13 * fs))
                                        .foregroundStyle(tokens.muted)
                                }
                                Spacer()
                                HStack(spacing: 10) {
                                    Button {
                                        presetSameBean = item.batch.bean
                                        showAddSheet = true
                                    } label: {
                                        Text(store.tr("同豆新批次", "New Batch"))
                                            .font(.system(size: 14 * fs, weight: .semibold))
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 48)
                                            .background(tokens.stableSurface)
                                            .foregroundStyle(tokens.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        adjustDeltaGrams = ""
                                        adjustReason = ""
                                        showAdjustSheet = true
                                    } label: {
                                        Text(store.tr("调整库存", "Adjust Stock"))
                                            .font(.system(size: 14 * fs, weight: .semibold))
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 48)
                                            .background(tokens.stableSurface)
                                            .foregroundStyle(tokens.ink)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            // Codex-08 Action Segment Bar
                            HStack(spacing: 8) {
                                ForEach([
                                    ("detail", store.tr("批次详情", "Details")),
                                    ("dose", store.tr("本次用豆", "Dose")),
                                    ("ledger", store.tr("库存流水", "Ledger")),
                                    ("shots", store.tr("本批萃取", "Shots"))
                                ], id: \.0) { seg in
                                    let active = detailTab == seg.0
                                    Button {
                                        detailTab = seg.0
                                    } label: {
                                        Text(seg.1)
                                            .font(.system(size: 14 * fs, weight: active ? .bold : .medium))
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(active ? tokens.activeFill : tokens.stableSurface)
                                            .foregroundStyle(active ? tokens.accent : tokens.muted)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? tokens.accent : tokens.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            switch detailTab {
                            case "dose":
                                doseCard(item: item, tokens: tokens, fs: fs)
                            case "ledger":
                                ledgerCard(item: item, tokens: tokens, fs: fs)
                            case "shots":
                                linkedShotsCard(item: item, tokens: tokens, fs: fs)
                            default:
                                batchSummaryCard(item: item, tokens: tokens, fs: fs)
                                doseCard(item: item, tokens: tokens, fs: fs)
                            }
                        }
                        .padding(24)
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "circle.circle")
                                .font(.system(size: 42))
                                .foregroundStyle(tokens.muted)
                            Text(store.tr("暂无豆子批次，点击右上角「新增入库」录入第一包咖啡豆", "No coffee bean batches yet — tap Add Batch"))
                                .font(.system(size: 15 * fs))
                                .foregroundStyle(tokens.muted)
                        }
                        .padding(60)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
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
                    Section("调整库存（正数增加，负数扣减，必须填写原因）") {
                        TextField("克数变化，例如 +2.5 或 -4.0", text: $adjustDeltaGrams)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("调整原因（例如：盘点修正 / 磨豆损耗）", text: $adjustReason)
                    }
                }
                .navigationTitle("调整批次余量")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdjustSheet = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确认记录") {
                            if let item = selectedBatch, let g = Double(adjustDeltaGrams) {
                                store.adjustBeanBatch(batchId: item.batch.id, deltaGrams: g, reason: adjustReason)
                                showAdjustSheet = false
                            } else {
                                store.showBanner("请输入有效的克数变化")
                            }
                        }
                    }
                }
            }
        }
    }

    private func batchSummaryCard(item: BeanBatchBalance, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180 * fs), alignment: .leading)], alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.tr("当前剩余克数", "Remaining"))
                        .font(.system(size: 13 * fs))
                        .foregroundStyle(tokens.muted)
                    Text("\(String(format: "%.1f", item.balanceGrams)) g")
                        .font(.system(size: 32 * fs, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(tokens.accent)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.tr("初始入库", "Initial"))
                        .font(.system(size: 13 * fs))
                        .foregroundStyle(tokens.muted)
                    Text("\(String(format: "%.1f", item.initialGrams)) g")
                        .font(.system(size: 22 * fs, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tokens.ink)
                }
                VStack(alignment: .trailing, spacing: 4) {
                    if let d = item.batch.roastedOn {
                        let days = max(0, Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0)
                        Text(store.tr("养豆第 \(days) 天（烘焙 \(d.formatted(date: .numeric, time: .omitted))）", "Day \(days) post-roast"))
                            .font(.system(size: 13 * fs, weight: .medium))
                            .foregroundStyle(tokens.ink)
                    }
                    if let d = item.batch.purchasedOn {
                        Text("\(store.tr("购买日期：", "Purchased: "))\(d.formatted(date: .numeric, time: .omitted))")
                            .font(.system(size: 12 * fs))
                            .foregroundStyle(tokens.muted)
                    }
                    if let d = item.batch.openedOn {
                        Text("\(store.tr("开封日期：", "Opened: "))\(d.formatted(date: .numeric, time: .omitted))")
                            .font(.system(size: 12 * fs))
                            .foregroundStyle(tokens.muted)
                    }
                }
            }
            if !item.batch.notes.isEmpty {
                Divider()
                Text(item.batch.notes)
                    .font(.system(size: 14 * fs))
                    .foregroundStyle(tokens.ink)
            }
        }
        .padding(18)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }

    private func doseCard(item: BeanBatchBalance, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.tr("本次用豆（两步确认，不会误扣库存）", "Prepare Bean Dose (Two-Step Confirmation)"))
                .font(.system(size: 16 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)

            HStack(spacing: 12) {
                TextField("18.0", text: $doseInputGrams)
                    .font(.system(size: 18 * fs, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .keyboardType(.decimalPad)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 130, maxWidth: 130, minHeight: 48)
                    .background(tokens.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))

                Button {
                    if !store.isExtracting && store.isScaleFresh && store.scaleWeightG > 0 {
                        doseInputGrams = String(format: "%.1f", store.scaleWeightG)
                    } else {
                        store.showBanner("请在未萃取、电子秤已连接且读数大于 0 时读取当前粉重")
                    }
                } label: {
                    Label(store.tr("读取秤上粉重", "Read Scale"), systemImage: "scalemass")
                        .font(.system(size: 14 * fs, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(tokens.paper)
                        .foregroundStyle(tokens.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    if let g = Double(doseInputGrams), g > 0 {
                        store.savePendingBeanDose(batch: item.batch, grams: g)
                    } else {
                        store.showBanner("请输入大于 0 的克重")
                    }
                } label: {
                    Text(store.tr("保存用豆草稿", "Save Dose Draft"))
                        .font(.system(size: 14 * fs, weight: .bold))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 48)
                        .background(tokens.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }

            Text(store.tr("第 1 步保存草稿不扣减余量；核对无误后点击左侧「确认用豆并扣减库存」，下一杯萃取完成时将自动写入这包豆子记录。",
                          "Step 1 saves draft without deducting; Step 2 confirms stock deduction and links to your next shot."))
                .font(.system(size: 12 * fs))
                .foregroundStyle(tokens.muted)
        }
        .padding(18)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }

    private func ledgerCard(item: BeanBatchBalance, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let batchEvents = Array(store.beanEvents.filter { $0.batchId == item.batch.id }.reversed())
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.tr("本批库存流水 (\(batchEvents.count))", "Stock Ledger (\(batchEvents.count))"))
                .font(.system(size: 16 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)
            ForEach(batchEvents) { ev in
                HStack {
                    Text(ev.kind.title)
                        .font(.system(size: 12 * fs, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(ev.deltaMg >= 0 ? tokens.activeFill : Color.orange.opacity(0.16))
                        .foregroundStyle(ev.deltaMg >= 0 ? tokens.accent : .orange)
                        .clipShape(Capsule())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ev.deltaMg >= 0 ? "+" : "")\(String(format: "%.1f", Double(ev.deltaMg) / 1000.0)) g → 余 \(String(format: "%.1f", Double(ev.balanceMg) / 1000.0)) g")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(tokens.ink)
                        if let r = ev.reason, !r.isEmpty {
                            Text("原因：\(r)").font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
                        }
                    }
                    Spacer()
                    Text(ev.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 12 * fs))
                        .foregroundStyle(tokens.muted)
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
    }

    private func linkedShotsCard(item: BeanBatchBalance, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let shots = store.history.filter { $0.beanBatchId == item.batch.id }
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.tr("本批关联萃取记录 (\(shots.count))", "Linked Shots (\(shots.count))"))
                .font(.system(size: 16 * fs, weight: .bold))
                .foregroundStyle(tokens.ink)
            if shots.isEmpty {
                Text(store.tr("暂无关联到本批次的萃取记录", "No shots linked to this batch yet"))
                    .font(.system(size: 13 * fs))
                    .foregroundStyle(tokens.muted)
            } else {
                ForEach(shots) { shot in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shot.curveName).font(.system(size: 14 * fs, weight: .bold)).foregroundStyle(tokens.ink)
                            Text(shot.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
                        }
                        Spacer()
                        if let dose = shot.beanDoseMg {
                            Text("粉 \(String(format: "%.1f", Double(dose) / 1000.0))g")
                                .font(.system(size: 13 * fs, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(tokens.accent)
                        }
                        Text("→ 液 \(String(format: "%.1f", shot.finalWeightG))g · \(shot.durationSec)s")
                            .font(.system(size: 13 * fs))
                            .monospacedDigit()
                            .foregroundStyle(tokens.ink)
                    }
                    .padding(12)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                }
            }
        }
        .padding(18)
        .background(tokens.paper)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }
}

private struct AddBeanBatchSheet: View {
    @EnvironmentObject var store: OpenHoyiStore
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
                Section("咖啡豆基本信息") {
                    TextField("豆名（必填）", text: $name)
                    TextField("烘焙品牌 / 工坊（可选）", text: $roaster)
                    TextField("入库净重 (g)", text: $gramsText)
                        .keyboardType(.decimalPad)
                }
                Section("日期记录") {
                    Toggle("记录烘焙日期", isOn: $hasRoasted)
                    if hasRoasted { DatePicker("烘焙日期", selection: $roastedDate, displayedComponents: .date) }
                    Toggle("记录购买日期", isOn: $hasPurchased)
                    if hasPurchased { DatePicker("购买日期", selection: $purchasedDate, displayedComponents: .date) }
                    Toggle("记录开封日期", isOn: $hasOpened)
                    if hasOpened { DatePicker("开封日期", selection: $openedDate, displayedComponents: .date) }
                }
                Section("风味描述与备注") {
                    TextEditor(text: $notes).frame(height: 72)
                }
            }
            .navigationTitle(presetBean == nil ? "新增咖啡豆入库" : "同豆新批次入库")
            .font(.system(size: 16 * store.fontScale))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认入库") {
                        onSave(
                            name,
                            roaster,
                            Double(gramsText) ?? 0,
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
    }
}
