import SwiftUI
import ImageIO
import PhotosUI
import UniformTypeIdentifiers

struct AiAssistantView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    private var staged: [PreparedAiAttachment] {
        get { store.aiStagedAttachments }
        nonmutating set { store.aiStagedAttachments = newValue }
    }
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showKeySheet = false
    @State private var keyDraft = ""
    @State private var showFilePicker = false
    @State private var showUsage = false
    @State private var showOptions = false
    @State private var showOcrConfirm = false
    @State private var showSendConfirm = false
    @State private var showNewSessionConfirm = false
    @State private var ocrBusy = false

    private func markdown(_ s: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
    }

    private var draftBinding: Binding<String> {
        Binding(get: { store.aiDraft }, set: { store.updateAiDraft($0) })
    }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        GeometryReader { geo in
            let wide = geo.size.width >= 820
            HStack(spacing: 0) {
                chatColumn(tokens: tokens, fs: fs, wide: wide)
                if wide {
                    optionsPanel(tokens: tokens, fs: fs)
                        .frame(width: 304)
                        .background(tokens.paper)
                        .overlay(alignment: .leading) { Rectangle().fill(tokens.line).frame(width: 1) }
                }
            }
        }
        .sheet(isPresented: $showOptions) {
            NavigationStack {
                ScrollView { optionsPanel(tokens: tokens, fs: fs).padding(16) }
                    .navigationTitle(store.tr("AI 设置", "AI Settings"))
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(store.tr("完成", "Done")) { showOptions = false } } }
            }
        }
        .sheet(isPresented: $showKeySheet) { keySheet }
        .sheet(isPresented: $showUsage) { usageSheet(tokens: tokens, fs: fs) }
        .onAppear { store.sendPendingShotReviewIfReady() }
        .onChange(of: store.deepSeek.userConsented) { _ in store.sendPendingShotReviewIfReady() }
        .onChange(of: store.deepSeek.apiKey) { _ in store.sendPendingShotReviewIfReady() }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.plainText, .json, .commaSeparatedText, .pdf, .image, UTType(filenameExtension: "md") ?? .plainText,
                                                                         UTType(filenameExtension: "docx") ?? .data, UTType(filenameExtension: "pptx") ?? .data]) { res in
            if case let .success(url) = res { addFile(url) }
        }
        .alert(store.tr("文档文字识别将产生费用", "Document OCR is billed"), isPresented: $showOcrConfirm) {
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
            Button(store.tr("识别文档文字", "Run OCR")) { Task { await runOcr() } }
        } message: {
            Text(store.tr("第 1 步：将把所选 PDF/DOCX/PPTX 上传到 DeepSeek 做文字识别（仅文字，不理解图表和版式），每份只请求一次、失败不会自动重试，可能产生独立费用。识别成功后会先保存，再请你确认第 2 步聊天费用。",
                          "Step 1 uploads each document to DeepSeek for text-only OCR once, with no automatic retry. A separate fee may apply."))
        }
        .alert(store.tr("确认发送聊天", "Confirm chat request"), isPresented: $showSendConfirm) {
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
            Button(store.tr("确认发送", "Send")) { doSend() }
        } message: {
            Text(store.tr("第 2 步：识别出的文字已安全保存。继续发送会把这些文字与你的问题发给 DeepSeek 并产生聊天费用。",
                          "Step 2: extracted text is saved. Sending will bill the chat request."))
        }
        .alert(store.tr("新建会话？", "Start a new session?"), isPresented: $showNewSessionConfirm) {
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
            Button(store.tr("清空并新建", "Clear & New"), role: .destructive) { staged = []; store.startNewAiSession() }
        } message: {
            Text(store.tr("将清除当前会话与已保存附件，未保存的配方草稿一并作废。", "Clears the current session, saved attachments and unsaved proposals."))
        }
        .onChange(of: store.aiRestore) { payload in
            guard let payload else { return }
            if store.aiDraft.isEmpty { store.updateAiDraft(payload.text) }
            if staged.isEmpty { staged = payload.attachments }
            store.aiRestore = nil
        }
        .onChange(of: selectedPhotoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    do { staged.append(try AiAttachmentProcessor.prepareImage(rawData: data, filename: "photo.jpg", existing: staged.map(\.ref))) }
                    catch { store.showBanner(error.localizedDescription) }
                }
                selectedPhotoItem = nil
            }
        }
    }

    // MARK: Chat column

    private func chatColumn(tokens: OhThemeTokens, fs: CGFloat, wide: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(tokens.accent)
                Text(store.tr("HOYI.AI · 萃取顾问", "HOYI.AI · Espresso Advisor"))
                    .font(.system(size: 20 * fs, weight: .bold)).foregroundStyle(tokens.ink)
                Spacer()
                headerButton(store.tr("用量", "Usage"), "chart.bar", tokens: tokens, fs: fs) { showUsage = true }
                headerButton(store.tr("新会话", "New"), "square.and.pencil", tokens: tokens, fs: fs) { showNewSessionConfirm = true }
                    .disabled(store.isAiSending)
                headerButton(store.tr("密钥", "Key"), "key.fill", tokens: tokens, fs: fs) { showKeySheet = true }
                if !wide { headerButton(store.tr("设置", "Options"), "slider.horizontal.3", tokens: tokens, fs: fs) { showOptions = true } }
            }
            .padding(.horizontal, 22).padding(.vertical, 10)
            .background(tokens.paper)
            .overlay(alignment: .bottom) { Rectangle().fill(tokens.line).frame(height: 1) }

            if !store.deepSeek.userConsented { consentCard(tokens: tokens, fs: fs).padding(20) }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if store.aiMessages.isEmpty && !store.isAiSending { introCard(tokens: tokens, fs: fs) }
                        ForEach(store.aiMessages) { msg in messageView(msg, tokens: tokens, fs: fs) }
                        if store.isAiSending { liveCard(tokens: tokens, fs: fs) }
                        if let n = store.aiCompactNotice { noticeLine(n, icon: "arrow.triangle.2.circlepath", tokens: tokens, fs: fs, color: tokens.accent) }
                        if let n = store.aiNotice { noticeLine(n, icon: "exclamationmark.circle.fill", tokens: tokens, fs: fs, color: .orange) }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(22)
                }
                .onChange(of: store.aiMessages.count) { _ in withAnimation { proxy.scrollTo("bottom") } }
                .onChange(of: store.aiStreamingText) { _ in proxy.scrollTo("bottom") }
            }

            if !staged.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(staged) { item in
                            HStack(spacing: 6) {
                                if item.kind == .image {
                                    AiImageThumb(ref: item.ref, data: item.data, maxWidth: 72, maxHeight: 72)
                                        .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
                                } else {
                                    Text(item.summaryLabel).font(.system(size: 13 * fs, weight: .medium)).foregroundStyle(tokens.ink)
                                }
                                Button { staged.removeAll { $0.id == item.id } } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(tokens.muted).frame(width: 48, height: 48)
                                }.buttonStyle(.plain).accessibilityLabel(store.tr("移除附件", "Remove attachment"))
                            }
                            .padding(.leading, 8)
                            .background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.accent, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 4)
                }
                .background(tokens.activeFill)
            }
            composer(tokens: tokens, fs: fs)
        }
    }

    private func composer(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Image(systemName: "photo.badge.plus").font(.system(size: 18 * fs, weight: .semibold))
                    .frame(width: 48, height: 48).background(tokens.stableSurface).foregroundStyle(tokens.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
            }
            .disabled(store.isAiSending || ocrBusy)

            Button {
                if staged.count >= AiAttachmentPolicy.maxCount { store.showBanner(store.tr("单次最多附带 3 个附件", "Up to 3 attachments")) } else { showFilePicker = true }
            } label: {
                Image(systemName: "paperclip").font(.system(size: 18 * fs, weight: .semibold))
                    .frame(width: 48, height: 48).background(tokens.stableSurface).foregroundStyle(tokens.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
            }
            .buttonStyle(.plain).disabled(store.isAiSending || ocrBusy)

            TextField(store.tr("输入萃取问题，或附带图片/文档…", "Ask about extraction, or attach a photo/file…"), text: draftBinding, axis: .vertical)
                .lineLimit(1...4)
                .font(.system(size: 15 * fs))
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                .submitLabel(.send)
                .onSubmit { if !store.isAiSending { submit() } }

            if store.isAiSending {
                Button { store.cancelAi() } label: {
                    Label(store.tr("停止", "Stop"), systemImage: "stop.fill").font(.system(size: 15 * fs, weight: .bold))
                        .frame(width: 96, height: 48).background(tokens.dangerStop).foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            } else if ocrBusy {
                ProgressView().frame(width: 96, height: 48)
            } else {
                Button { submit() } label: {
                    Text(store.tr("发送", "Send")).font(.system(size: 15 * fs, weight: .bold))
                        .frame(width: 96, height: 48).background(tokens.accent).foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(store.aiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .background(tokens.paper)
        .overlay(alignment: .top) { Rectangle().fill(tokens.line).frame(height: 1) }
    }

    // MARK: Messages

    private func messageView(_ msg: AiChatMessage, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 8) {
            let images = (msg.attachments ?? []).filter { $0.kind == .image }
            if !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(images) { ref in AiImageThumb(ref: ref, data: nil, maxWidth: 240, maxHeight: 180).frame(maxWidth: 240, maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 12)) }
                    }
                }
                .frame(maxWidth: 520, maxHeight: 180, alignment: msg.role == .user ? .trailing : .leading)
            }
            if let att = msg.attachmentSummary, (msg.attachments ?? []).contains(where: { $0.kind != .image }) {
                Text(att).font(.system(size: 12 * fs, weight: .medium)).foregroundStyle(tokens.muted)
            }
            Text(markdown(msg.content))
                .contextMenu {
                    Button { UIPasteboard.general.string = msg.content } label: { Label(store.tr("复制", "Copy"), systemImage: "doc.on.doc") }
                }
                .font(.system(size: 15 * fs))
                .textSelection(.enabled)
                .padding(14)
                .background(msg.role == .user ? tokens.accent : tokens.stableSurface)
                .foregroundStyle(msg.role == .user ? Color.white : tokens.ink)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(msg.role == .user ? Color.clear : tokens.line, lineWidth: 1))
            if msg.incomplete == true {
                Label(store.tr("回答未完成（已停止，未自动续发）", "Incomplete answer (stopped)"), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12 * fs, weight: .semibold)).foregroundStyle(.orange)
            }
            ForEach(msg.curveCardIds ?? [], id: \.self) { cid in
                if let c = store.allCurves.first(where: { $0.id == cid }) { curveCard(c, tokens: tokens, fs: fs) }
            }
            ForEach(msg.proposals ?? []) { p in proposalCard(p, messageId: msg.id, tokens: tokens, fs: fs) }
        }
        .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
    }

    private func curveCard(_ c: HoyiCurve, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        HStack(spacing: 14) {
            CurveStagesMiniBarView(curve: c, barColor: tokens.plotBlue, lineColor: tokens.line).frame(width: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(c.name).font(.system(size: 15 * fs, weight: .bold)).foregroundStyle(tokens.ink)
                Text("\(c.temperatureC)°C · \(c.flowMl)mL · \(c.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure"))")
                    .font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
            }
            Spacer()
            Button {
                store.activeCurveId = c.id; store.persistState(); store.selectedTab = .extract
            } label: {
                Text(store.tr("用于萃取", "Use")).font(.system(size: 13 * fs, weight: .bold)).padding(.horizontal, 14)
                    .frame(minHeight: 48).background(tokens.activeFill).foregroundStyle(tokens.accent).clipShape(RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
        }
        .padding(12).frame(maxWidth: 520)
        .background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
    }

    private func proposalCard(_ p: HoyiCurve, messageId: String, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(store.tr("配方草稿（未保存）：\(p.name)", "Draft (not saved): \(p.name)"), systemImage: "wand.and.stars")
                .font(.system(size: 16 * fs, weight: .bold)).foregroundStyle(tokens.ink)
            Text("\(p.temperatureC)°C · \(p.flowMl)mL · \(store.tr("预浸", "Pre")) \(p.preinfusionSeconds)s · \(p.variableFlowLogic ? store.tr("变流", "Flow") : store.tr("变压", "Pressure")) · \(p.segmentCount) \(store.tr("段", "stages"))")
                .font(.system(size: 13 * fs)).foregroundStyle(tokens.muted)
            Text(store.tr("点击后只会打开预填的编辑器，你核对后点「保存配方」才会入库。", "Opens the prefilled editor; nothing is saved until you press Save there."))
                .font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
            HStack(spacing: 10) {
                Button { store.openAiProposal(messageId: messageId, curveId: p.id) } label: {
                    Text(store.tr("在编辑器中核对", "Review in editor")).font(.system(size: 14 * fs, weight: .bold)).padding(.horizontal, 16)
                        .frame(minHeight: 48).background(tokens.accent).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
                Button { store.dismissAiProposal(messageId: messageId, curveId: p.id) } label: {
                    Text(store.tr("放弃草稿", "Discard")).font(.system(size: 14 * fs, weight: .semibold)).padding(.horizontal, 16)
                        .frame(minHeight: 48).background(tokens.stableSurface).foregroundStyle(tokens.muted)
                        .clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                }.buttonStyle(.plain)
            }
        }
        .padding(16).frame(maxWidth: 560, alignment: .leading)
        .background(tokens.activeFill).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.accent, lineWidth: 1))
    }

    private func liveCard(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                Text(store.aiStatus ?? store.tr("正在处理…", "Working…")).font(.system(size: 13 * fs, weight: .medium)).foregroundStyle(tokens.muted)
            }
            if !store.aiStreamingText.isEmpty {
                Text(markdown(store.aiStreamingText)).font(.system(size: 15 * fs)).foregroundStyle(tokens.ink)
                    .padding(14).background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
            }
        }
    }

    private func noticeLine(_ text: String, icon: String, tokens: OhThemeTokens, fs: CGFloat, color: Color) -> some View {
        Label(text, systemImage: icon).font(.system(size: 13 * fs, weight: .medium)).foregroundStyle(color)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.6), lineWidth: 1))
    }

    private func introCard(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.tr("你可以直接提问或附带图片/文档：", "Try asking or attaching photos/files:")).font(.system(size: 15 * fs, weight: .bold)).foregroundStyle(tokens.ink)
            Text(store.tr("• 拍下 HOYI 配方截图，让 AI 逐项转录成可核对的配方草稿\n• 拍豆袋，联网检索豆子公开资料并推荐曲线\n• 附带 TXT / MD / CSV / JSON / PDF / DOCX / PPTX 做复盘\n• 让 AI 读取你的曲线库与萃取历史，复盘流速偏快、通道效应等",
                          "• Transcribe a HOYI recipe screenshot into a reviewable draft\n• Research a bean bag online and recommend curves\n• Attach TXT/MD/CSV/JSON/PDF/DOCX/PPTX\n• Let AI read your curve library and shot history"))
                .font(.system(size: 14 * fs)).lineSpacing(4).foregroundStyle(tokens.muted)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(tokens.paper).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }

    private func consentCard(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.tr("使用前授权说明（版本 2）", "Privacy & cost notice (v2)")).font(.system(size: 16 * fs, weight: .bold)).foregroundStyle(tokens.ink)
            Text(store.tr("• 仅在你点击发送时，把你的消息、所选附件（图片会重绘去除定位信息）以及模型主动读取的曲线/历史/状态摘要发送到 DeepSeek，费用由你的 API 账号承担。\n• 每次回复最多 4 次联网检索、12 次工具调用；联网检索只发送公开关键词。\n• 对话接近 20 万 token 时会自动做一次摘要压缩（另计费用）。\n• PDF/DOCX/PPTX 需先单独做文字识别（单独计费，只识别文字），识别成功并保存后再次确认才会发送聊天。\n• API 密钥保存在系统钥匙串，会话与附件在本机加密保存，不进入备份、不上传云端。\n• AI 绝不会操作咖啡机；配方草稿必须由你在编辑器中核对并手动保存。",
                          "Messages, selected attachments and tool-read summaries are sent to your DeepSeek account when you tap Send. Up to 4 searches and 12 tool calls per reply; one paid summary near 200K tokens; documents use separate paid OCR. Keys are in Keychain, sessions are encrypted on device. AI never operates the machine."))
                .font(.system(size: 14 * fs)).foregroundStyle(tokens.muted)
            Button { store.deepSeek.userConsented = true; store.persistState() } label: {
                Text(store.tr("我已知悉并同意启用", "Agree & Enable")).font(.system(size: 14 * fs, weight: .bold)).padding(.horizontal, 18)
                    .frame(minHeight: 48).background(tokens.accent).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
        }
        .padding(18).background(tokens.stableSurface).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
    }

    private func headerButton(_ title: String, _ icon: String, tokens: OhThemeTokens, fs: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 14 * fs, weight: .semibold)).padding(.horizontal, 12)
                .frame(minHeight: 48).background(tokens.stableSurface).foregroundStyle(tokens.accent)
                .clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    // MARK: Options (model, reasoning, tool access, auto review)

    private func optionsPanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.tr("模型", "Model")).font(.system(size: 16 * fs, weight: .bold)).foregroundStyle(tokens.ink)
            Picker("", selection: Binding(get: { store.deepSeek.model }, set: { store.setAiModel($0) })) {
                ForEach(AiModelPolicy.models, id: \.id) { m in
                    Text(m.images ? "\(m.label) · \(store.tr("支持图片", "images"))" : "\(m.label) · \(store.tr("仅文字", "text only"))").tag(m.id)
                }
            }
            .pickerStyle(.menu).disabled(store.isAiSending)

            Text(store.tr("推理强度", "Reasoning effort")).font(.system(size: 14 * fs, weight: .semibold)).foregroundStyle(tokens.ink)
            Picker("", selection: Binding(get: { store.deepSeek.effort }, set: { store.setAiEffort($0) })) {
                ForEach(AiReasoningEffort.allCases) { Text($0.label(store.isEn)).tag($0) }
            }
            .pickerStyle(.segmented).disabled(store.isAiSending)
            Text(store.tr("越高越慢，思考计入输出费用。", "Higher is slower and bills more thinking tokens.")).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)

            Divider()
            Text(store.tr("允许 AI 读取", "AI may read")).font(.system(size: 16 * fs, weight: .bold)).foregroundStyle(tokens.ink)
            Toggle(store.tr("咖啡机与秤的当前状态", "Machine & scale status"), isOn: Binding(
                get: { store.deepSeek.includeMachineState }, set: { store.deepSeek.includeMachineState = $0; store.persistState() }))
            Toggle(store.tr("曲线库（含工厂曲线）", "Curve library"), isOn: Binding(
                get: { store.deepSeek.includeActiveCurve }, set: { store.deepSeek.includeActiveCurve = $0; store.persistState() }))
            Toggle(store.tr("萃取历史与采样", "Shot history & samples"), isOn: Binding(
                get: { store.deepSeek.includeRecentHistory }, set: { store.deepSeek.includeRecentHistory = $0; store.persistState() }))
            Text(store.tr("关闭后模型读取该类数据时只会得到“已被用户关闭”。", "Closed sources return “disabled by user”.")).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)

            Divider()
            Toggle(store.tr("每杯结束后自动复盘", "Auto post-shot review"), isOn: Binding(
                get: { store.deepSeek.autoReviewAfterShot }, set: { store.deepSeek.autoReviewAfterShot = $0; store.persistState() }))
                .font(.system(size: 14 * fs, weight: .semibold))
            Text(store.tr("仅发送当杯实测数值，不随历史压缩包导出。", "Sends only that shot's measurements; never exported.")).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
        }
        .font(.system(size: 14 * fs))
        .padding(20)
    }

    private var keySheet: some View {
        NavigationStack {
            Form {
                Section(store.tr("DeepSeek 密钥（系统钥匙串保存，不进备份）", "DeepSeek key (Keychain, excluded from backups)")) {
                    SecureField("sk-…", text: $keyDraft)
                }
                Section(store.tr("更换为另一个密钥会开始新会话；旧会话加密保留但不再显示。", "A different key starts a new session; the old one stays encrypted but hidden.")) { EmptyView() }
            }
            .onAppear { keyDraft = store.deepSeek.apiKey }
            .navigationTitle(store.tr("DeepSeek 设置", "DeepSeek Settings"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(store.tr("取消", "Cancel")) { showKeySheet = false } }
                ToolbarItem(placement: .confirmationAction) { Button(store.tr("保存", "Save")) { store.commitAiKey(keyDraft); showKeySheet = false } }
            }
        }
    }
    private func usageSheet(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        let u = store.aiUsage
        return NavigationStack {
            List {
                Section(store.tr("统计起点：\(u.since.formatted(date: .abbreviated, time: .shortened))", "Since \(u.since.formatted())")) {
                    if u.models.isEmpty { Text(store.tr("暂无记录", "No usage yet")) }
                    ForEach(u.models, id: \.model) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.model).font(.headline)
                            Text(store.tr("请求 \(m.requests) 次（含用量回报 \(m.reported) 次）· 输入 \(m.input) · 输出 \(m.output) token",
                                          "\(m.requests) requests (\(m.reported) reported) · in \(m.input) · out \(m.output)")).font(.footnote)
                            if m.cacheReported > 0 { Text(store.tr("缓存命中 \(m.cacheHit) / 未命中 \(m.cacheMiss)", "Cache hit \(m.cacheHit) / miss \(m.cacheMiss)")).font(.footnote) }
                        }
                    }
                    Text(store.tr("联网检索 \(u.searches) 次：有结果 \(u.searchNonempty) · 无结果 \(u.searchEmpty) · 失败 \(u.searchFailed) · 未知 \(max(0, u.unknownSearch))",
                                  "Searches \(u.searches): ok \(u.searchNonempty) · empty \(u.searchEmpty) · failed \(u.searchFailed)"))
                    if u.unknownChat > 0 { Text(store.tr("有 \(u.unknownChat) 次请求未取得用量回报（中断或失败），统计可能偏低。", "\(u.unknownChat) requests have no usage report.")).foregroundStyle(.orange) }
                    if u.incomplete { Text(store.tr("统计不完整（保存失败或重启中断）。", "Counters are incomplete.")).foregroundStyle(.orange) }
                }
                Section {
                    Text(store.tr("以上为本机计数，不是账单；实际费用以 DeepSeek 账户为准，文档文字识别不计入对话用量。", "Local counters only; not a bill."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(store.tr("清零统计", "Reset counters"), role: .destructive) { store.resetAiUsage() }.frame(minHeight: 48)
                }
            }
            .navigationTitle(store.tr("AI 用量", "AI Usage"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(store.tr("完成", "Done")) { showUsage = false } } }
        }
    }

    // MARK: Actions

    private func addFile(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { store.showBanner(AiAttachmentError(problem: .unavailable).localizedDescription); return }
        do { staged.append(try AiAttachmentProcessor.prepare(rawData: data, filename: url.lastPathComponent, existing: staged.map(\.ref))) }
        catch { store.showBanner(error.localizedDescription) }
    }

    private func submit() {
        if let hint = store.aiAvailabilityHint { store.showBanner(hint); return }
        if staged.contains(where: { $0.kind == .image }) && !AiModelPolicy.accepts(model: store.deepSeek.model, hasImages: true) {
            store.showBanner(AiAttachmentError(problem: .model).localizedDescription); return
        }
        if staged.contains(where: { $0.kind == .document }) { showOcrConfirm = true } else { doSend() }
    }

    private func runOcr() async {
        ocrBusy = true
        let queue = staged
        var converted: [PreparedAiAttachment] = []
        for (idx, a) in queue.enumerated() {
            if a.kind == .document {
                do { converted.append(try await store.recognizeDocument(a)) }
                catch {
                    // No automatic retry: keep what finished and leave this and later items for the user to decide.
                    store.showBanner(error.localizedDescription)
                    staged = converted + Array(queue[idx...])
                    ocrBusy = false
                    return
                }
            } else { converted.append(a) }
        }
        staged = converted
        ocrBusy = false
        showSendConfirm = true
    }
    private func doSend() {
        let atts = staged
        staged = []
        store.sendAi(text: store.aiDraft, attachments: atts)
    }
}

// MARK: - Local image thumbnails (decoded from memory or the encrypted vault, downsampled, cached)

struct AiImageThumb: View {
    let ref: AiAttachmentRef
    let data: Data?
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    @State private var image: UIImage?

    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ZStack { Color.gray.opacity(0.15); ProgressView() }
                    .frame(width: min(maxWidth, 72), height: min(maxHeight, 72))
            }
        }
        .accessibilityLabel(ref.name)
        .task(id: ref.id) { image = await Self.load(ref: ref, data: data) }
    }

    static func load(ref: AiAttachmentRef, data: Data?) async -> UIImage? {
        if let hit = cache.object(forKey: ref.id as NSString) { return hit }
        let img: UIImage? = await Task.detached(priority: .utility) {
            let bytes = data ?? (try? AiAttachmentVault.shared.load(ref))
            guard let bytes, let src = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 512]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }.value
        if let img { cache.setObject(img, forKey: ref.id as NSString) }
        return img
    }
}
