import SwiftUI
import UIKit
import CoreImage

private struct LoadResult: @unchecked Sendable {
    let full: UIImage
    let preview: UIImage
    let face: Face?
    let mask: CIImage?
}

@MainActor
final class EditorModel: ObservableObject {
    @Published private(set) var original: UIImage?
    @Published private(set) var preview: UIImage?
    @Published private(set) var values: [Tool: Double] = [:]
    @Published var category: ToolCategory = .effects
    @Published var selectedTool: Tool = .noise
    @Published private(set) var faceFound = true
    @Published private(set) var isBusy = false
    @Published var message: String?

    var hasImage: Bool { original != nil }

    private var fullImage: UIImage?
    private var face: Face?
    private var personMask: CIImage?
    private let renderer = Renderer()
    private var isRendering = false
    private var needsRender = false

    func value(_ tool: Tool) -> Double { values[tool] ?? 0 }

    func setValue(_ x: Double, for tool: Tool) {
        let x = (x * 100).rounded() / 100
        if tool.isImpression && x != 0 {
            for other in Tool.impressions where other != tool { values[other] = nil }
        }
        values[tool] = x == 0 ? nil : x
        scheduleRender()
    }

    func selectCategory(_ c: ToolCategory) {
        category = c
        selectedTool = Tool.tools(in: c).first ?? selectedTool
    }

    func resetAll() {
        values = [:]
        scheduleRender()
    }

    func load(_ data: Data) async {
        isBusy = true
        let result = await Task.detached(priority: .userInitiated) { () -> LoadResult? in
            guard let raw = UIImage(data: data) else { return nil }
            let full = raw.normalized(maxDimension: 3000)
            let small = full.normalized(maxDimension: 1200)
            guard let cg = small.cgImage else { return nil }
            let analysis = FaceAnalyzer.analyze(cg)
            return LoadResult(full: full, preview: small, face: analysis.face, mask: analysis.personMask)
        }.value
        isBusy = false

        guard let result = result else {
            message = "Не удалось открыть фото"
            return
        }
        fullImage = result.full
        original = result.preview
        preview = result.preview
        face = result.face
        personMask = result.mask
        faceFound = result.face != nil
        values = [:]
    }

    private func scheduleRender() {
        guard let source = original else { return }
        if isRendering {
            needsRender = true
            return
        }
        isRendering = true
        needsRender = false
        let input = RenderInput(image: source, face: face, personMask: personMask, values: values)
        let renderer = self.renderer
        Task.detached(priority: .userInitiated) {
            let cg = renderer.render(input)
            await MainActor.run {
                if let cg = cg { self.preview = UIImage(cgImage: cg) }
                self.isRendering = false
                if self.needsRender { self.scheduleRender() }
            }
        }
    }

    func save() {
        guard let full = fullImage, !isBusy else { return }
        isBusy = true
        let input = RenderInput(image: full, face: face, personMask: personMask, values: values)
        let renderer = self.renderer
        Task.detached(priority: .userInitiated) {
            let cg = renderer.render(input)
            await MainActor.run {
                self.isBusy = false
                guard let cg = cg else {
                    self.message = "Не удалось сохранить"
                    return
                }
                UIImageWriteToSavedPhotosAlbum(UIImage(cgImage: cg), nil, nil, nil)
                self.message = "Сохранено в «Фото»"
            }
        }
    }
}
