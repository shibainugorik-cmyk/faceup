import SwiftUI
import PhotosUI

struct ContentView: View {
    @StateObject private var model = EditorModel()
    @State private var pickerItem: PhotosPickerItem?
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            header
            canvas
            if model.hasImage { controls }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: pickerItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await model.load(data)
                }
                pickerItem = nil
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
        .alert(model.message ?? "", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
        .onAppear {
            if !model.hasKey { model.showSettings = true }
        }
    }

    // MARK: - Шапка

    private var header: some View {
        HStack(spacing: 18) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "photo.on.rectangle.angled")
            }
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(model.history.isEmpty || model.isWorking)
            Spacer()
            Text("FaceUp").font(.headline)
            Spacer()
            Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
            Button { model.save() } label: { Image(systemName: "square.and.arrow.down") }
                .disabled(!model.hasImage || model.isWorking)
        }
        .font(.title3)
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    // MARK: - Фото

    private var canvas: some View {
        ZStack {
            if let image = showOriginal ? model.original : model.displayed {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .onLongPressGesture(minimumDuration: 0.05, maximumDistance: 60, pressing: { pressing in
                        showOriginal = pressing
                    }, perform: {})
            } else {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    VStack(spacing: 12) {
                        Image(systemName: "face.smiling").font(.system(size: 56))
                        Text("Выбрать фото").font(.headline)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                }
            }
            if model.isWorking {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Нейросеть работает…").font(.subheadline)
                }
                .padding(24)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            if showOriginal {
                badge("До")
            } else if !model.history.isEmpty {
                badge("Правок: \(model.history.count)")
            }
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .padding()
    }

    // MARK: - Панель

    private var controls: some View {
        VStack(spacing: 12) {
            focusedControl
            if !model.selectionSummary.isEmpty || !model.customPrompt.isEmpty {
                applyBar
            }
            toolsRow
            categoriesRow
        }
        .padding(.vertical, 12)
        .background(Color(white: 0.08).ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private var focusedControl: some View {
        let tool = model.focusedTool
        switch tool {
        case .noise:
            HStack(spacing: 10) {
                Text("Шум").font(.subheadline).frame(width: 60, alignment: .leading)
                Slider(value: $model.grain, in: 0...1).tint(.pink)
                Text("\(Int(model.grain * 100))")
                    .font(.subheadline.monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
            }
            .foregroundStyle(.white)
            .padding(.horizontal)
        case .custom:
            TextField("Опиши, что изменить: «рыжие волосы», «улыбка»…", text: $model.customPrompt, axis: .vertical)
                .lineLimit(1...3)
                .padding(10)
                .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
        default:
            HStack(spacing: 8) {
                ForEach(tool.levels, id: \.self) { level in
                    let selected = model.level(of: tool) == level
                    Button { model.toggle(tool, level: level) } label: {
                        Text(tool.levelTitle(level))
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(selected ? Color.pink : Color(white: 0.18), in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private var applyBar: some View {
        HStack(spacing: 10) {
            Button { model.clearSelections() } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.white.opacity(0.6))
            }
            Text(model.selectionSummary.isEmpty ? "Свой запрос" : model.selectionSummary)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.apply() } label: {
                Text("Применить")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(model.canApply ? Color.pink : Color.gray, in: Capsule())
                    .foregroundStyle(.white)
            }
            .disabled(!model.canApply)
        }
        .padding(.horizontal)
    }

    private var toolsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Tool.tools(in: model.category)) { tool in
                    let focused = model.focusedTool == tool
                    let active = model.level(of: tool) != nil || (tool == .noise && model.grain > 0)
                        || (tool == .custom && !model.customPrompt.isEmpty)
                    Button { model.focusedTool = tool } label: {
                        HStack(spacing: 5) {
                            Text(tool.title)
                            if active { Circle().fill(Color.pink).frame(width: 6, height: 6) }
                        }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(focused ? Color.white : Color(white: 0.18), in: Capsule())
                        .foregroundStyle(focused ? Color.black : Color.white)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private var categoriesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(ToolCategory.allCases) { c in
                    let selected = model.category == c
                    Button { model.selectCategory(c) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: c.icon).font(.title3)
                            Text(c.rawValue).font(.caption2)
                        }
                        .foregroundStyle(selected ? Color.pink : Color.white.opacity(0.75))
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

// MARK: - Настройки

struct SettingsView: View {
    @ObservedObject var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Ключ fal.ai", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Вставить из буфера") {
                        if let s = UIPasteboard.general.string { key = s }
                    }
                    if let url = URL(string: "https://fal.ai/dashboard/keys") {
                        Link("Получить ключ на fal.ai", destination: url)
                    }
                } header: {
                    Text("Ключ API")
                } footer: {
                    Text(model.hasKey ? "Ключ сохранён на этом iPhone." : "Ключ хранится только на этом iPhone.")
                }

                Section("Нейросеть") {
                    Picker("Модель", selection: $model.modelRaw) {
                        ForEach(AIModel.allCases) { m in
                            Text(m.title).tag(m.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if model.model.supportsResolution {
                        Picker("Размер результата", selection: $model.resolution) {
                            Text("1K").tag("1K")
                            Text("2K (×1.5 цена)").tag("2K")
                        }
                    }
                }

                Section {
                    Text("Отметь несколько эффектов и нажми «Применить» — они выполнятся за один раз и одну оплату. Зажми фото, чтобы увидеть оригинал. ↩︎ отменяет последнюю правку.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        model.saveKey(key)
                        dismiss()
                    }
                }
            }
            .onAppear { key = model.apiKey }
        }
    }
}
