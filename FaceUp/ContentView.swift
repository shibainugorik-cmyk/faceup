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
            if model.hasImage {
                controls
            }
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
        .alert(model.message ?? "", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: - Шапка

    private var header: some View {
        HStack(spacing: 20) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "photo.on.rectangle.angled")
            }
            Spacer()
            Text("FaceUp").font(.headline)
            Spacer()
            Button { model.resetAll() } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!model.hasImage)
            Button { model.save() } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .disabled(!model.hasImage)
        }
        .font(.title3)
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    // MARK: - Фото

    private var canvas: some View {
        ZStack {
            if let image = showOriginal ? model.original : (model.preview ?? model.original) {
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
            if model.isBusy {
                ProgressView().controlSize(.large).tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            if showOriginal {
                Text("До")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding()
            }
        }
        .overlay(alignment: .bottom) {
            if model.hasImage && !model.faceFound {
                Text("Лицо не найдено — доступен только «Шум»")
                    .font(.footnote)
                    .padding(8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding()
            }
        }
    }

    // MARK: - Панель инструментов

    private var controls: some View {
        VStack(spacing: 12) {
            sliderRow
            toolsRow
            categoriesRow
        }
        .padding(.vertical, 12)
        .background(Color(white: 0.08).ignoresSafeArea(edges: .bottom))
    }

    private var sliderRow: some View {
        let tool = model.selectedTool
        return HStack(spacing: 10) {
            Text(tool.title)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 110, alignment: .leading)
            Slider(value: Binding(
                get: { model.value(tool) * 100 },
                set: { model.setValue($0 / 100, for: tool) }
            ), in: tool.isBipolar ? -100...100 : 0...100)
            .tint(.pink)
            Text("\(Int((model.value(tool) * 100).rounded()))")
                .font(.subheadline.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
    }

    private var toolsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Tool.tools(in: model.category)) { tool in
                    let selected = model.selectedTool == tool
                    Button { model.selectedTool = tool } label: {
                        HStack(spacing: 5) {
                            Text(tool.title)
                            if model.value(tool) != 0 {
                                Circle().fill(Color.pink).frame(width: 6, height: 6)
                            }
                        }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(selected ? Color.white : Color(white: 0.18), in: Capsule())
                        .foregroundStyle(selected ? Color.black : Color.white)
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
