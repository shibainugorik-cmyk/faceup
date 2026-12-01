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
    case noise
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
        case .noise: return .effects
        case .hairVolume, .hairBrushing, .impFresh, .impCute, .impMuse, .impSilk, .impCharm, .impPassion: return .hair
        case .smallFace, .bigEyes, .bigLips: return .sizes
        case .smoothness, .tan: return .skin
        case .makeupBase, .makeupSmooth, .makeupRefined, .makeupEyes, .makeupGloss: return .makeup
        case .cheekbones, .chinShape, .groomedLips: return .features
        case .faceWidth, .jawline, .forehead, .noseSize, .chinLength, .eyeDistance: return .shape
        }
    }

    /// Ползунок от −100 до +100 (меньше / больше)
    var isBipolar: Bool { category == .shape }

    /// Импрессии взаимоисключающие — активна только одна
    var isImpression: Bool { Tool.impressions.contains(self) }

    static let impressions: [Tool] = [.impFresh, .impCute, .impMuse, .impSilk, .impCharm, .impPassion]

    static func tools(in category: ToolCategory) -> [Tool] {
        allCases.filter { $0.category == category }
    }
}
