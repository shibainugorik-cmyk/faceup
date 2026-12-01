import SwiftUI
import UIKit

@MainActor
final class EditorModel: ObservableObject {
    // Фото
    @Published private(set) var original: UIImage?
    @Published private(set) var history: [UIImage] = []
    @Published private(set) var displayed: UIImage?

    // Выбор инструментов
    @Published var category: ToolCategory = .hair
    @Published var focusedTool: Tool = .hairVolume
    @Published private(set) var selections: [Tool: Int] = [:]
    @Published var customPrompt = ""
    @Published var grain: Double = 0 { didSet { refreshDisplay() } }

    // Состояние
    @Published private(set) var isWorking = false
    @Published var message: String?
    @Published var showSettings = false

    // Настройки
    @Published var apiKey: String = KeyStore.load()
    @Published var modelRaw: String = UserDefaults.standard.string(forKey: "model") ?? AIModel.nanoBanana2.rawValue {
        didSet { UserDefaults.standard.set(modelRaw, forKey: "model") }
    }
    @Published var resolution: String = UserDefaults.standard.string(forKey: "resolution") ?? "1K" {
        didSet { UserDefaults.standard.set(resolution, forKey: "resolution") }
    }

    var model: AIModel { AIModel(rawValue: modelRaw) ?? .nanoBanana2 }
    var current: UIImage? { history.last ?? original }
    var hasImage: Bool { original != nil }
    var hasKey: Bool { !apiKey.trimmingCharacters(in: .whitespaces).isEmpty }
    var canApply: Bool {
        !isWorking && hasImage &&
        (selections.keys.contains { $0.isAI } || !customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    var selectionSummary: String {
        Tool.allCases.compactMap { t in
            selections[t].map { "\(t.title) \(t.levelShort($0))" }
        }.joined(separator: " · ")
    }

    private var displayTask: Task<Void, Never>?

    // MARK: - Выбор

    func selectCategory(_ c: ToolCategory) {
        category = c
        focusedTool = Tool.tools(in: c).first ?? focusedTool
    }

    func level(of tool: Tool) -> Int? { selections[tool] }

    func toggle(_ tool: Tool, level: Int) {
        if selections[tool] == level {
            selections[tool] = nil
            return
        }
        // Импрессии — это разные причёски, одновременно только одна
        if tool.isImpression {
            for other in Tool.impressions where other != tool { selections[other] = nil }
        }
        selections[tool] = level
    }

    func clearSelections() { selections = [:]; customPrompt = "" }

    func saveKey(_ key: String) {
        KeyStore.save(key)
        apiKey = KeyStore.load()
    }

    // MARK: - Фото

    func load(_ data: Data) async {
        isWorking = true
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            UIImage(data: data)?.normalized(maxDimension: 2048)
        }.value
        isWorking = false
        guard let image = image else {
            message = "Не удалось открыть фото"
            return
        }
        original = image
        history = []
        selections = [:]
        customPrompt = ""
        refreshDisplay()
    }

    func undo() {
        guard !history.isEmpty else { return }
        history.removeLast()
        refreshDisplay()
    }

    func backToOriginal() {
        history = []
        refreshDisplay()
    }

    func apply() {
        guard canApply, let base = current else { return }
        guard hasKey else {
            message = "Сначала вставь ключ fal.ai в настройках"
            showSettings = true
            return
        }
        guard let prompt = PromptBuilder.build(selections: selections, custom: customPrompt) else { return }
        isWorking = true
        let key = apiKey, model = self.model, res = resolution
        Task {
            do {
                let result = try await FalClient.edit(image: base, prompt: prompt, model: model,
                                                      resolution: res, apiKey: key)
                history.append(result)
                if history.count > 20 { history.removeFirst() }
                clearSelections()
                refreshDisplay()
            } catch {
                message = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func refreshDisplay() {
        guard let image = current else { displayed = nil; return }
        let amount = grain
        if amount <= 0.001 {
            displayTask?.cancel()
            displayed = image
            return
        }
        displayTask?.cancel()
        displayTask = Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            if Task.isCancelled { return }
            let result = await Task.detached(priority: .userInitiated) {
                Grain.apply(image, amount: amount)
            }.value
            if Task.isCancelled { return }
            displayed = result
        }
    }

    func save() {
        guard let image = current, !isWorking else { return }
        isWorking = true
        let amount = grain
        Task {
            let final = await Task.detached(priority: .userInitiated) {
                Grain.apply(image, amount: amount)
            }.value
            UIImageWriteToSavedPhotosAlbum(final, nil, nil, nil)
            isWorking = false
            message = "Сохранено в «Фото»"
        }
    }
}
