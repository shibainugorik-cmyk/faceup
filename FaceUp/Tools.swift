import Foundation

enum ToolCategory: String, CaseIterable, Identifiable {
    case effects = "Эффекты"
    case hair = "Причёски"
    case sizes = "Размеры"
    case skin = "Кожа"
    case makeup = "Макияж"
    case features = "Черты"
    case shape = "Форма"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .effects: return "sparkles"
        case .hair: return "wind"
        case .sizes: return "arrow.up.left.and.arrow.down.right"
        case .skin: return "drop"
        case .makeup: return "paintbrush"
        case .features: return "face.smiling"
        case .shape: return "oval"
        }
    }
}

enum Tool: String, CaseIterable, Identifiable {
    // Эффекты
    case noise, custom
    // Причёски
    case hairVolume, hairBrushing
    case impFresh, impCute, impMuse, impSilk, impCharm, impPassion
    // Размеры
    case smallFace, bigEyes, bigLips
    // Кожа
    case smoothness, tan
    // Макияж
    case makeupBase, makeupSmooth, makeupRefined, makeupEyes, makeupGloss
    // Черты
    case cheekbones, chinShape, groomedLips
    // Форма
    case faceWidth, jawline, forehead, noseSize, chinLength, eyeDistance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .noise: return "Шум"
        case .custom: return "Свой запрос"
        case .hairVolume: return "Объём"
        case .hairBrushing: return "Брашинг"
        case .impFresh: return "Свежесть"
        case .impCute: return "Мило"
        case .impMuse: return "Муза"
        case .impSilk: return "Шёлк"
        case .impCharm: return "Шарм"
        case .impPassion: return "Страсть"
        case .smallFace: return "Маленькое лицо"
        case .bigEyes: return "Большие глаза"
        case .bigLips: return "Большие губы"
        case .smoothness: return "Гладкость"
        case .tan: return "Загар"
        case .makeupBase: return "Основа"
        case .makeupSmooth: return "Гладкий"
        case .makeupRefined: return "Утончённый"
        case .makeupEyes: return "Глаза"
        case .makeupGloss: return "Блеск"
        case .cheekbones: return "Скулы"
        case .chinShape: return "Форма подбородка"
        case .groomedLips: return "Ухоженные губы"
        case .faceWidth: return "Ширина лица"
        case .jawline: return "Овал"
        case .forehead: return "Лоб"
        case .noseSize: return "Нос"
        case .chinLength: return "Подбородок"
        case .eyeDistance: return "Межглазье"
        }
    }

    var category: ToolCategory {
        switch self {
        case .noise, .custom: return .effects
        case .hairVolume, .hairBrushing, .impFresh, .impCute, .impMuse, .impSilk, .impCharm, .impPassion: return .hair
        case .smallFace, .bigEyes, .bigLips: return .sizes
        case .smoothness, .tan: return .skin
        case .makeupBase, .makeupSmooth, .makeupRefined, .makeupEyes, .makeupGloss: return .makeup
        case .cheekbones, .chinShape, .groomedLips: return .features
        case .faceWidth, .jawline, .forehead, .noseSize, .chinLength, .eyeDistance: return .shape
        }
    }

    /// Инструменты, которые выполняет нейросеть (всё, кроме шума и своего запроса)
    var isAI: Bool { self != .noise && self != .custom }

    var isBipolar: Bool { category == .shape }

    static let impressions: [Tool] = [.impFresh, .impCute, .impMuse, .impSilk, .impCharm, .impPassion]
    var isImpression: Bool { Tool.impressions.contains(self) }

    static func tools(in category: ToolCategory) -> [Tool] {
        allCases.filter { $0.category == category }
    }

    /// Уровни силы: 1…3 — слегка/средне/сильно; для «Формы»: −2, −1, +1, +2
    var levels: [Int] { isBipolar ? [-2, -1, 1, 2] : [1, 2, 3] }

    func levelTitle(_ level: Int) -> String {
        if isBipolar {
            switch level {
            case -2: return "−− меньше"
            case -1: return "− меньше"
            case 1: return "+ больше"
            default: return "++ больше"
            }
        }
        switch level {
        case 1: return "Слегка"
        case 2: return "Средне"
        default: return "Сильно"
        }
    }

    func levelShort(_ level: Int) -> String {
        if isBipolar { return level < 0 ? (level == -2 ? "−−" : "−") : (level == 2 ? "++" : "+") }
        return ["", "слегка", "средне", "сильно"][max(0, min(3, level))]
    }

    // MARK: - Инструкции для нейросети (на английском — так точнее)

    private var instruction: String {
        switch self {
        case .noise, .custom: return ""
        case .hairVolume:
            return "give the hair more volume: fuller and bouncier at the roots and crown, same hair color and length"
        case .hairBrushing:
            return "style the hair as a fresh salon blowout (brushing): smooth, glossy, polished, with softly curved ends, same color and length"
        case .impFresh:
            return "restyle the hair into a fresh, light, airy hairstyle with soft natural movement and healthy shine; the person looks rested and fresh"
        case .impCute:
            return "restyle the hair into a cute, soft, romantic hairstyle with gentle waves and face-framing strands"
        case .impMuse:
            return "restyle the hair into an artistic 'muse' look: loose textured effortless waves, slightly undone, editorial"
        case .impSilk:
            return "restyle the hair to be sleek and silky straight with a mirror-like glossy shine"
        case .impCharm:
            return "restyle the hair into an elegant glamorous hairstyle with big soft Hollywood waves"
        case .impPassion:
            return "restyle the hair into a bold, sensual hairstyle with voluminous tousled waves and rich color depth"
        case .smallFace:
            return "make the face look smaller and slimmer relative to the head and body, natural proportions"
        case .bigEyes:
            return "make the eyes larger and more open, still natural and realistic"
        case .bigLips:
            return "make the lips fuller and plumper, keeping a natural lip shape"
        case .smoothness:
            return "smooth the skin: even out texture, reduce pores, blemishes, redness and fine lines, while keeping realistic skin texture"
        case .tan:
            return "give the skin a natural sun-kissed golden tan on the face and all visible skin"
        case .makeupBase:
            return "apply natural foundation makeup: even skin tone, concealed redness and under-eye circles, fresh natural finish"
        case .makeupSmooth:
            return "apply flawless smooth makeup: soft-focus foundation with a satin finish, airbrushed yet realistic"
        case .makeupRefined:
            return "apply refined elegant makeup with soft contouring and highlighting: sculpted cheekbones, defined nose, subtle highlighter"
        case .makeupEyes:
            return "apply eye makeup: soft eyeshadow, a defined lash line with eyeliner, mascara and neatly groomed brows"
        case .makeupGloss:
            return "apply glossy makeup: dewy glowing skin and shiny lip gloss on the lips"
        case .cheekbones:
            return "make the cheekbones more defined and lifted with slightly sculpted cheeks below, natural"
        case .chinShape:
            return "refine the chin and jawline into a slimmer, more defined V-shape"
        case .groomedLips:
            return "make the lips look well-groomed: smooth, hydrated, even color and a crisp, well-defined lip contour"
        case .faceWidth, .jawline, .forehead, .noseSize, .chinLength, .eyeDistance:
            return ""
        }
    }

    private func bipolarInstruction(more: Bool) -> String {
        switch self {
        case .faceWidth: return more ? "make the face wider" : "make the face narrower"
        case .jawline: return more ? "make the face oval rounder and fuller" : "make the face oval slimmer, with a softer V-shaped jaw"
        case .forehead: return more ? "make the forehead larger and higher" : "make the forehead smaller and lower"
        case .noseSize: return more ? "make the nose bigger" : "make the nose smaller and narrower"
        case .chinLength: return more ? "make the chin longer" : "make the chin shorter"
        case .eyeDistance: return more ? "set the eyes slightly farther apart" : "set the eyes slightly closer together"
        default: return ""
        }
    }

    func promptLine(level: Int) -> String {
        if isBipolar {
            let degree = abs(level) >= 2 ? "noticeable" : "subtle"
            return "\(bipolarInstruction(more: level > 0)) (intensity: \(degree))"
        }
        let degree = level >= 3 ? "strong" : (level == 2 ? "moderate" : "subtle")
        return "\(instruction) (intensity: \(degree))"
    }
}

enum PromptBuilder {
    static func build(selections: [Tool: Int], custom: String) -> String? {
        var lines = Tool.allCases.compactMap { tool -> String? in
            guard tool.isAI, let level = selections[tool] else { return nil }
            return "- " + tool.promptLine(level: level)
        }
        let extra = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty { lines.append("- " + extra) }
        guard !lines.isEmpty else { return nil }
        return """
        Edit this photo of a person. Apply ONLY these changes:
        \(lines.joined(separator: "\n"))

        Keep everything else exactly the same: the same person with the same recognizable identity, \
        face, expression, pose, clothing, background, lighting, colors and framing. \
        The result must be photorealistic, like a professionally retouched real photo, \
        with natural skin texture — no plastic, painted or cartoon look.
        """
    }
}

/// Модели fal.ai
enum AIModel: String, CaseIterable, Identifiable {
    case nanoBanana2 = "fal-ai/nano-banana-2/edit"
    case nanoBanana = "fal-ai/nano-banana/edit"
    case nanoBananaPro = "fal-ai/nano-banana-pro/edit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nanoBanana2: return "Nano Banana 2 — рекомендую (~$0.08)"
        case .nanoBanana: return "Nano Banana — дешевле (~$0.04)"
        case .nanoBananaPro: return "Nano Banana Pro — максимум качества (дороже)"
        }
    }

    var supportsResolution: Bool { self != .nanoBanana }
}
