import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct AiAssistantView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var inputText = ""
    @State private var stagedAttachments: [PreparedAiAttachment] = []
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showKeySheet = false
    @State private var showFilePicker = false

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        HStack(spacing: 0) {
            // Left Main Chat Stage
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(tokens.accent)
                        Text(store.tr("HOYI.AI · 萃取顾问与配方生成", "HOYI.AI · Espresso Advisor"))
                            .font(.system(size: 20 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                    }
                    Spacer()
                    Button {
                        showKeySheet = true
                    } label: {
                        Label(store.tr("API 密钥（系统钥匙串保护）", "API Key (Keychain)"), systemImage: "key.fill")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(tokens.paper)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(tokens.line).frame(height: 1)
                }

                if !store.deepSeek.userConsented {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(store.tr("使用前授权说明", "Privacy & Consent"))
                            .font(.system(size: 16 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        Text(store.tr("开启 HOYI.AI 后，仅在你主动发送消息（或勾选自动复盘）时将相关文本/已脱敏压缩图片发送至 DeepSeek 接口，费用由你填写的账号承担。API 密钥加密保存在系统钥匙串中，不写入备份文件。AI 生成的任何配方都必须经过你手动确认才会保存到曲线库，绝不会自动触发咖啡机动作。",
                                      "Messages and selected context/attachments are sent to your DeepSeek API account. API Key is stored in iOS Keychain and excluded from backups."))
                            .font(.system(size: 14 * fs))
                            .foregroundStyle(tokens.muted)
                        Button {
                            store.deepSeek.userConsented = true
                            store.persistState()
                        } label: {
                            Text(store.tr("我已知悉并同意启用", "Agree & Enable"))
                                .font(.system(size: 14 * fs, weight: .bold))
                                .padding(.horizontal, 18)
                                .frame(minHeight: 48)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(18)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
                    .padding(20)
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if store.aiMessages.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(store.tr("你可以直接提问或附带图片/文档：", "Try asking or attaching photos/files:"))
                                    .font(.system(size: 15 * fs, weight: .bold))
                                    .foregroundStyle(tokens.ink)
                                Text(store.tr("• 拍照/选择豆袋或曲线截图（自动去除定位元数据并压缩），让 AI 生成对应配方\n• 附带 TXT / CSV / JSON / PDF 烘焙或冲煮记录协助复盘\n• 询问流速偏快、通道效应或预浸泡调整建议",
                                              "• Attach a bean bag photo, curve screenshot, or TXT/JSON/PDF note\n• Review your latest shot and refine grind or stages"))
                                    .font(.system(size: 14 * fs))
                                    .lineSpacing(4)
                                    .foregroundStyle(tokens.muted)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(tokens.paper)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
                        }

                        ForEach(store.aiMessages) { msg in
                            VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 8) {
                                if let att = msg.attachmentSummary {
                                    Text(att)
                                        .font(.system(size: 12 * fs, weight: .medium))
                                        .foregroundStyle(tokens.muted)
                                }
                                Text(msg.content)
                                    .font(.system(size: 15 * fs))
                                    .padding(14)
                                    .background(msg.role == .user ? tokens.accent : tokens.stableSurface)
                                    .foregroundStyle(msg.role == .user ? Color.white : tokens.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .stroke(msg.role == .user ? Color.clear : tokens.line, lineWidth: 1)
                                    )

                                if let proposed = msg.proposedCurve {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Label(store.tr("AI 配方提案：\(proposed.name)", "Proposed Curve: \(proposed.name)"), systemImage: "wand.and.stars")
                                            .font(.system(size: 16 * fs, weight: .bold))
                                            .foregroundStyle(tokens.ink)
                                        Text("\(proposed.temperatureC)°C · 总水量 \(proposed.flowMl)mL · 预浸泡 \(proposed.preinfusionSeconds)s · \(proposed.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure"))")
                                            .font(.system(size: 13 * fs))
                                            .foregroundStyle(tokens.muted)
                                        Button {
                                            store.saveCustomCurve(proposed)
                                            store.showBanner("已保存 AI 配方「\(proposed.name)」到自定义曲线库")
                                        } label: {
                                            Text(store.tr("确认保存到自定义曲线库", "Save to Custom Curves"))
                                                .font(.system(size: 14 * fs, weight: .bold))
                                                .padding(.horizontal, 16)
                                                .frame(minHeight: 48)
                                                .background(tokens.accent)
                                                .foregroundStyle(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(16)
                                    .background(tokens.activeFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.accent, lineWidth: 1))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
                        }
                    }
                    .padding(22)
                }

                // Staged Attachments Bar (Up to 3: Image / Text / PDF)
                if !stagedAttachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(stagedAttachments) { item in
                                HStack(spacing: 8) {
                                    Text(item.summaryLabel)
                                        .font(.system(size: 13 * fs, weight: .medium))
                                        .foregroundStyle(tokens.ink)
                                    Button {
                                        stagedAttachments.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(tokens.muted)
                                            .frame(width: 48, height:  48)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.leading, 12)
                                .padding(.trailing, 6)
                                .frame(minHeight: 48)
                                .background(tokens.stableSurface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(tokens.accent, lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    }
                    .background(tokens.activeFill)
                }

                // Composer Bar (Touch Targets >= 48pt)
                HStack(spacing: 10) {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 18 * fs, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .onChange(of: selectedPhotoItem) { newItem in
                        guard let newItem else { return }
                        Task {
                            if stagedAttachments.count >= AiAttachmentProcessor.maxAttachments {
                                store.showBanner(store.tr("单次最多附带 3 个附件", "Up to 3 attachments per message"))
                                return
                            }
                            if let data = try? await newItem.loadTransferable(type: Data.self) {
                                do {
                                    let att = try AiAttachmentProcessor.prepareImage(rawData: data, filename: "photo.jpg")
                                    stagedAttachments.append(att)
                                } catch {
                                    store.showBanner(error.localizedDescription)
                                }
                            }
                            selectedPhotoItem = nil
                        }
                    }

                    Button {
                        if stagedAttachments.count >= AiAttachmentProcessor.maxAttachments {
                            store.showBanner(store.tr("单次最多附带 3 个附件", "Up to 3 attachments per message"))
                        } else {
                            showFilePicker = true
                        }
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 18 * fs, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    TextField(store.tr("输入萃取问题，或附带图片/文档分析...", "Ask about extraction or attach photo/file..."), text: $inputText)
                        .font(.system(size: 15 * fs))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                        .onSubmit { submit() }

                    Button {
                        submit()
                    } label: {
                        if store.isAiSending {
                            ProgressView().frame(width: 88, height: 48)
                        } else {
                            Text(store.tr("发送", "Send"))
                                .font(.system(size: 15 * fs, weight: .bold))
                                .frame(width: 88, height: 48)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isAiSending || (inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && stagedAttachments.isEmpty))
                }
                .padding(16)
                .background(tokens.paper)
                .overlay(alignment: .top) {
                    Rectangle().fill(tokens.line).frame(height: 1)
                }
            }

            // Right Context Sidebar
            VStack(alignment: .leading, spacing: 16) {
                Text(store.tr("提问附带信息", "Included Context"))
                    .font(.system(size: 16 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                Toggle(store.tr("当前咖啡机与秤状态", "Machine & Scale State"), isOn: Binding(
                    get: { store.deepSeek.includeMachineState },
                    set: { store.deepSeek.includeMachineState = $0; store.persistState() }
                ))
                .font(.system(size: 14 * fs))

                Toggle(store.tr("当前选中的萃取曲线", "Active Curve"), isOn: Binding(
                    get: { store.deepSeek.includeActiveCurve },
                    set: { store.deepSeek.includeActiveCurve = $0; store.persistState() }
                ))
                .font(.system(size: 14 * fs))

                Toggle(store.tr("最近一杯萃取摘要", "Latest Shot Summary"), isOn: Binding(
                    get: { store.deepSeek.includeRecentHistory },
                    set: { store.deepSeek.includeRecentHistory = $0; store.persistState() }
                ))
                .font(.system(size: 14 * fs))

                Divider()

                Toggle(store.tr("每杯结束后自动生成复盘", "Auto Post-Shot Review"), isOn: Binding(
                    get: { store.deepSeek.autoReviewAfterShot },
                    set: { store.deepSeek.autoReviewAfterShot = $0; store.persistState() }
                ))
                .font(.system(size: 14 * fs, weight: .semibold))

                Text(store.tr("开启后，正常完成的萃取会在历史详情中自动附上简短复盘建议（不会随历史压缩包导出）。", "Attaches brief AI advice to completed shots (never exported in history ZIP)."))
                    .font(.system(size: 12 * fs))
                    .foregroundStyle(tokens.muted)

                Spacer()

                Button {
                    store.aiMessages.removeAll()
                    store.persistState()
                } label: {
                    Text(store.tr("清空对话记录", "Clear Chat"))
                        .font(.system(size: 14 * fs, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(tokens.stableSurface)
                        .foregroundStyle(tokens.dangerStop)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .frame(width: 296)
            .background(tokens.paper)
            .overlay(alignment: .leading) {
                Rectangle().fill(tokens.line).frame(width: 1)
            }
        }
        .sheet(isPresented: $showKeySheet) {
            NavigationStack {
                Form {
                    Section(store.tr("DeepSeek 接口配置（密钥存入系统钥匙串）", "DeepSeek Configuration (Stored in Keychain)")) {
                        SecureField("输入 API Key（sk-...）", text: Binding(
                            get: { store.deepSeek.apiKey },
                            set: { store.deepSeek.apiKey = $0; store.persistState() }
                        ))
                        Picker(store.tr("模型", "Model"), selection: Binding(
                            get: { store.deepSeek.model },
                            set: { store.deepSeek.model = $0; store.persistState() }
                        )) {
                            Text("deepseek-chat").tag("deepseek-chat")
                            Text("deepseek-reasoner").tag("deepseek-reasoner")
                        }
                    }
                }
                .navigationTitle(store.tr("DeepSeek 设置", "DeepSeek Settings"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.tr("完成", "Done")) { showKeySheet = false }
                    }
                }
            }
            .frame(minWidth: 460, minHeight: 300)
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.plainText, .json, .commaSeparatedText, .pdf, .image]) { res in
            if case let .success(url) = res {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return }
                let ext = url.pathExtension.lowercased()
                do {
                    let att: PreparedAiAttachment
                    if ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) {
                        att = try AiAttachmentProcessor.prepareImage(rawData: data, filename: url.lastPathComponent)
                    } else if ext == "pdf" {
                        att = try AiAttachmentProcessor.preparePdf(rawData: data, filename: url.lastPathComponent)
                    } else {
                        att = try AiAttachmentProcessor.prepareText(rawData: data, filename: url.lastPathComponent, ext: ext.isEmpty ? "txt" : ext)
                    }
                    stagedAttachments.append(att)
                } catch {
                    store.showBanner(error.localizedDescription)
                }
            }
        }
    }

    private func submit() {
        let prompt = inputText
        let atts = stagedAttachments
        inputText = ""
        stagedAttachments.removeAll()
        Task { await store.sendAiPrompt(prompt, attachments: atts) }
    }
}
