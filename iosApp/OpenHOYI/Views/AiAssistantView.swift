import SwiftUI
import UniformTypeIdentifiers

struct AiAssistantView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var inputText = ""
    @State private var attachmentNote: String? = nil
    @State private var attachmentFilename: String? = nil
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
                        Label(store.tr("API 密钥设置", "API Key"), systemImage: "key.fill")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(tokens.paper)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(tokens.line).frame(height: 1)
                }

                if !store.deepSeek.userConsented {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(store.tr("使用前授权说明", "Privacy & Consent"))
                            .font(.system(size: 16 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        Text(store.tr("开启 HOYI.AI 后，仅在你主动发送消息（或勾选自动复盘）时将相关文本发送至 DeepSeek 接口，费用由你填写的账号承担。AI 生成的任何配方都必须经过你手动确认才会保存到曲线库，绝不会自动触发咖啡机动作。",
                                      "Messages and selected context are sent to your DeepSeek API account. AI never triggers machine actions."))
                            .font(.system(size: 14 * fs))
                            .foregroundStyle(tokens.muted)
                        Button {
                            store.deepSeek.userConsented = true
                            store.persistState()
                        } label: {
                            Text(store.tr("我已知悉并同意启用", "Agree & Enable"))
                                .font(.system(size: 14 * fs, weight: .bold))
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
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
                                Text(store.tr("你可以直接提问：", "Try asking:"))
                                    .font(.system(size: 15 * fs, weight: .bold))
                                    .foregroundStyle(tokens.ink)
                                Text(store.tr("• 帮我复盘刚刚那杯萃取流速偏快的原因\n• 针对花香型埃塞浅烘豆生成一条 93°C 变流四段配方\n• 附带豆袋文字或旧配方文件让 AI 调整参数",
                                              "• Review my latest shot\n• Suggest a 4-stage light roast profile"))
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
                                    Text("📎 \(store.tr("已附带参考文本", "Attached context"))（\(att.count) 字）")
                                        .font(.system(size: 12 * fs))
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
                                        Text("\(proposed.temperatureC)°C · 总水量 \(proposed.flowMl)mL · 预浸泡 \(proposed.preinfusionSeconds)s · \(proposed.variableFlowLogic ? "变流" : "变压")")
                                            .font(.system(size: 13 * fs))
                                            .foregroundStyle(tokens.muted)
                                        Button {
                                            store.saveCustomCurve(proposed)
                                            store.showBanner("已保存 AI 配方「\(proposed.name)」到自定义曲线库")
                                        } label: {
                                            Text(store.tr("确认保存到自定义曲线库", "Save to Custom Curves"))
                                                .font(.system(size: 14 * fs, weight: .bold))
                                                .padding(.horizontal, 16)
                                                .frame(minHeight: 42)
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

                if let fname = attachmentFilename {
                    HStack {
                        Label("已附加：\(fname)", systemImage: "paperclip")
                            .font(.system(size: 13 * fs, weight: .medium))
                            .foregroundStyle(tokens.accent)
                        Spacer()
                        Button("移除") {
                            attachmentFilename = nil
                            attachmentNote = nil
                        }
                        .font(.system(size: 12 * fs))
                        .foregroundStyle(tokens.muted)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
                    .background(tokens.activeFill)
                }

                // Composer Bar
                HStack(spacing: 10) {
                    Button {
                        showFilePicker = true
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 18 * fs, weight: .semibold))
                            .frame(width: 46, height: 46)
                            .background(tokens.stableSurface)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    TextField(store.tr("输入萃取问题或想要的咖啡风味...", "Ask about extraction or recipe..."), text: $inputText)
                        .font(.system(size: 15 * fs))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .background(tokens.stableSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                        .onSubmit { submit() }

                    Button {
                        submit()
                    } label: {
                        if store.isAiSending {
                            ProgressView().frame(width: 84, height: 46)
                        } else {
                            Text(store.tr("发送", "Send"))
                                .font(.system(size: 15 * fs, weight: .bold))
                                .frame(width: 84, height: 46)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isAiSending || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

                Text(store.tr("开启后，正常完成的萃取会在历史详情中自动附上简短复盘建议。", "Automatically attaches brief AI advice to completed shots."))
                    .font(.system(size: 12 * fs))
                    .foregroundStyle(tokens.muted)

                Spacer()

                Button {
                    store.aiMessages.removeAll()
                    store.persistState()
                } label: {
                    Text(store.tr("清空对话记录", "Clear Chat"))
                        .font(.system(size: 14 * fs, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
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
                    Section("DeepSeek 接口配置") {
                        SecureField("输入 API Key（sk-...）", text: Binding(
                            get: { store.deepSeek.apiKey },
                            set: { store.deepSeek.apiKey = $0; store.persistState() }
                        ))
                        Picker("模型", selection: Binding(
                            get: { store.deepSeek.model },
                            set: { store.deepSeek.model = $0; store.persistState() }
                        )) {
                            Text("deepseek-chat（推荐）").tag("deepseek-chat")
                            Text("deepseek-reasoner（深度推理）").tag("deepseek-reasoner")
                        }
                    }
                }
                .navigationTitle("DeepSeek 设置")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showKeySheet = false }
                    }
                }
            }
            .frame(minWidth: 460, minHeight: 300)
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.plainText, .json]) { res in
            if case let .success(url) = res {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url),
                   let str = String(data: data.prefix(12000), encoding: .utf8) {
                    attachmentFilename = url.lastPathComponent
                    attachmentNote = str
                }
            }
        }
    }

    private func submit() {
        let prompt = inputText
        let note = attachmentNote
        inputText = ""
        attachmentNote = nil
        attachmentFilename = nil
        Task { await store.sendAiPrompt(prompt, attachmentNote: note) }
    }
}
