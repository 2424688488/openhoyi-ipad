import SwiftUI
import PhotosUI

struct SettingsAppearanceView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("外观、自定义背景与诊断日志").font(.title2.bold())

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 18) {
                    // Color Mode & Palette
                    VStack(alignment: .leading, spacing: 14) {
                        Text("深浅模式与主题配色").font(.headline)
                        Picker("深浅模式", selection: Binding(
                            get: { store.appearance.colorMode },
                            set: { store.appearance.colorMode = $0; store.persistState() }
                        )) {
                            ForEach(AppColorMode.allCases) { m in Text(m.title).tag(m) }
                        }
                        .pickerStyle(.segmented)

                        Text("主题色板").font(.subheadline.bold())
                        HStack(spacing: 12) {
                            ForEach(AppThemePalette.allCases) { palette in
                                let selected = store.appearance.palette == palette
                                Button {
                                    store.appearance.palette = palette
                                    store.persistState()
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(palette.accentColor)
                                            .frame(width: 34, height: 34)
                                            .overlay(
                                                Circle().stroke(Color.primary, lineWidth: selected ? 3 : 0)
                                            )
                                        Text(palette.title).font(.caption)
                                    }
                                    .padding(8)
                                    .background(selected ? palette.softSurfaceColor : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(18)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Custom Background & Mask Opacity
                    VStack(alignment: .leading, spacing: 14) {
                        Text("背景与遮罩（仅保存在本机，不会上传）").font(.headline)
                        Picker("背景样式", selection: Binding(
                            get: { store.appearance.background },
                            set: { store.appearance.background = $0; store.persistState() }
                        )) {
                            ForEach(BuiltInBackground.allCases) { bg in
                                Text(bg.title).tag(bg)
                            }
                        }
                        .pickerStyle(.menu)

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("从相册导入本地背景图", systemImage: "photo.on.rectangle.angled")
                        }
                        .buttonStyle(.borderedProminent)
                        .onChange(of: selectedPhotoItem) { newItem in
                            guard let newItem else { return }
                            Task {
                                if let data = try? await newItem.loadTransferable(type: Data.self) {
                                    store.saveCustomBackgroundImage(data: data)
                                }
                            }
                        }

                        VStack(alignment: .leading) {
                            Text("背景遮罩不透明度：\(Int(store.appearance.maskOpacity * 100))%")
                                .font(.caption)
                            Slider(value: Binding(
                                get: { store.appearance.maskOpacity },
                                set: { store.appearance.maskOpacity = $0; store.persistState() }
                            ), in: 0.1...0.85)
                        }

                        Button("恢复默认纯色背景") {
                            store.appearance.background = .none
                            store.appearance.maskOpacity = 0.55
                            store.persistState()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(18)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                // Diagnostics Log Export
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("BLE 传输与操作诊断日志").font(.headline)
                        Spacer()
                        if let logUrl = store.exportDiagnosticsURL() {
                            ShareLink(item: logUrl) {
                                Label("导出诊断日志", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }
                        Button("清空日志") { store.diagnostics.removeAll() }
                            .buttonStyle(.bordered)
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(store.diagnostics.suffix(80).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 220)
                    .padding(10)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(18)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding(20)
        }
    }
}
