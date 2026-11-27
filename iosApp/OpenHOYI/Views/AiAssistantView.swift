import SwiftUI

struct AiAssistantView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var inputText = ""
    @State private var showKeySheet = false

    var body: some View {
        HStack(spacing: 0) {
            // Main Chat Area
            VStack(spacing: 0) {
                HStack {
                    Label("HOYI.AI · DeepSeek 萃取助手", systemImage: "sparkles")
                        .font(.title3.bold())
                    Spacer()
                    Button {
                        showKeySheet = true
                    } label: {
                        Label("DeepSeek API 设置", systemImage: "key.fill")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .background(.ultraThinMaterial)

                if !store.deepSeek.userConsented {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("使用前须知与隐私授权").font(.headline)
                        Text("使用 HOYI.AI 将把你主动发送的消息及你勾选的设备/曲线/历史上下文发送至 DeepSeek API，相关费用由你自己的 API 账户承担。AI 提出的本机配方提案必须经你在原生界面手动确认后才会保存，绝不会自动控制咖啡机。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("我已知悉并同意发送至 DeepSeek") {
                            store.deepSeek.userConsented = true
                            store.persistState()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(18)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding()
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if store.aiMessages.isEmpty {
                            Text("你可以问 HOYI.AI：如何调整研磨度与预浸泡、复盘刚才的萃取曲线，或让它帮你生成一条新的自定义配方。")
                                .foregroundStyle(.secondary)
                                .padding()
                        }
                        ForEach(store.aiMessages) { msg in
                            VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 8) {
                                Text(msg.content)
                                    .padding(14)
                                    .background(msg.role == .user ? store.appearance.palette.accentColor : Color.secondary.opacity(0.15))
                                    .foregroundStyle(msg.role == .user ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))

                                if let proposed = msg.proposedCurve {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label("AI 配方提案：\(proposed.name)", systemImage: "wand.and.stars")
                                            .font(.headline)
                                        Text("\(proposed.temperatureC)°C · 总水量 \(proposed.flowMl)ml · 预浸 \(proposed.preinfusionSeconds)s · \(proposed.variableFlowLogic ? "变流" : "变压")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Button("确认保存到本机自定义配方") {
                                            store.saveCustomCurve(proposed)
                                            store.showBanner("已确认保存 AI 配方：\(proposed.name)")
                                        }
                                        .buttonStyle(.borderedProminent)
                                    }
                                    .padding(14)
                                    .background(.regularMaterial)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
                        }
                    }
                    .padding()
                }

                HStack(spacing: 12) {
                    TextField("输入你的配方或萃取复盘问题...", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { submit() }
                    Button {
                        submit()
                    } label: {
                        if store.isAiSending {
                            ProgressView()
                        } else {
                            Label("发送", systemImage: "paperplane.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isAiSending || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
                .background(.ultraThinMaterial)
            }

            Divider()

            // Right Context Sidebar for 12.9" iPad Pro
            VStack(alignment: .leading, spacing: 14) {
                Text("上下文附带选项").font(.headline)
                Toggle("附带当前机器实时状态", isOn: Binding(
                    get: { store.deepSeek.includeMachineState },
                    set: { store.deepSeek.includeMachineState = $0; store.persistState() }
                ))
                Toggle("附带当前选中曲线", isOn: Binding(
                    get: { store.deepSeek.includeActiveCurve },
                    set: { store.deepSeek.includeActiveCurve = $0; store.persistState() }
                ))
                Toggle("附带最近一杯萃取摘要", isOn: Binding(
                    get: { store.deepSeek.includeRecentHistory },
                    set: { store.deepSeek.includeRecentHistory = $0; store.persistState() }
                ))
                Divider()
                Toggle("萃取结束后自动 AI 评价", isOn: Binding(
                    get: { store.deepSeek.autoReviewAfterShot },
                    set: { store.deepSeek.autoReviewAfterShot = $0; store.persistState() }
                ))
                Text("仅在正常完成且采样充足时后台发送当杯测量数据，不阻塞下一杯。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("清空聊天记录", role: .destructive) {
                    store.aiMessages.removeAll()
                    store.persistState()
                }
                .buttonStyle(.bordered)
            }
            .padding(20)
            .frame(width: 300)
            .background(.regularMaterial)
        }
        .sheet(isPresented: $showKeySheet) {
            NavigationStack {
                Form {
                    Section("DeepSeek API 配置") {
                        SecureField("sk-...", text: Binding(
                            get: { store.deepSeek.apiKey },
                            set: { store.deepSeek.apiKey = $0; store.persistState() }
                        ))
                        Picker("模型", selection: Binding(
                            get: { store.deepSeek.model },
                            set: { store.deepSeek.model = $0; store.persistState() }
                        )) {
                            Text("deepseek-chat").tag("deepseek-chat")
                            Text("deepseek-reasoner").tag("deepseek-reasoner")
                        }
                    }
                }
                .navigationTitle("DeepSeek API Key")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showKeySheet = false }
                    }
                }
            }
            .frame(minWidth: 460, minHeight: 300)
        }
    }

    private func submit() {
        let prompt = inputText
        inputText = ""
        Task { await store.sendAiPrompt(prompt) }
    }
}
