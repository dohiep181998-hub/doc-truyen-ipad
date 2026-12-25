import SwiftUI

enum ReadingMode: String, CaseIterable, Codable, Identifiable {
    case pageCurl
    case horizontal
    case vertical

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pageCurl: return "Lật sách 3D"
        case .horizontal: return "Lướt ngang"
        case .vertical: return "Cuộn dọc"
        }
    }

    var shortLabel: String {
        switch self {
        case .pageCurl: return "Lật 3D"
        case .horizontal: return "Ngang"
        case .vertical: return "Dọc"
        }
    }

    var iconName: String {
        switch self {
        case .pageCurl: return "book.fill"
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "arrow.up.and.down"
        }
    }

    var next: ReadingMode {
        switch self {
        case .pageCurl: return .horizontal
        case .horizontal: return .vertical
        case .vertical: return .pageCurl
        }
    }
}

enum SpreadPreference: String, CaseIterable, Codable, Identifiable {
    case auto
    case single
    case double

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Tự động (iPad ngang 2 trang)"
        case .single: return "Luôn 1 trang"
        case .double: return "Luôn 2 trang"
        }
    }
}

enum ReaderTheme: String, CaseIterable, Codable, Identifiable {
    case dark
    case oled
    case sepia
    case light

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "Tối"
        case .oled: return "OLED"
        case .sepia: return "Giấy ấm"
        case .light: return "Sáng"
        }
    }

    var backgroundColor: Color {
        switch self {
        case .dark: return Color(red: 0.08, green: 0.09, blue: 0.12)
        case .oled: return .black
        case .sepia: return Color(red: 0.93, green: 0.89, blue: 0.80)
        case .light: return Color(red: 0.94, green: 0.95, blue: 0.97)
        }
    }

    var uiBackgroundColor: UIColor {
        switch self {
        case .dark: return UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
        case .oled: return .black
        case .sepia: return UIColor(red: 0.93, green: 0.89, blue: 0.80, alpha: 1.0)
        case .light: return UIColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1.0)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .dark, .oled: return .dark
        case .sepia, .light: return .light
        }
    }

    var isDark: Bool {
        self == .dark || self == .oled
    }

    var defaultWarmth: Double {
        self == .sepia ? 0.14 : 0.0
    }
}

final class ReaderSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let readingMode = "reader.readingMode"
        static let spreadPreference = "reader.spreadPreference"
        static let theme = "reader.theme"
        static let isRightToLeft = "reader.isRightToLeft"
        static let coverSinglePage = "reader.coverSinglePage"
        static let inkContrast = "reader.inkContrast"
        static let inkSharpness = "reader.inkSharpness"
        static let warmPaperLevel = "reader.warmPaperLevel"
        static let pageDimLevel = "reader.pageDimLevel"
        static let invertPages = "reader.invertPages"
        static let tapEdgesToTurn = "reader.tapEdgesToTurn"
        static let keepScreenAwake = "reader.keepScreenAwake"
    }

    @Published var readingMode: ReadingMode {
        didSet { defaults.set(readingMode.rawValue, forKey: Keys.readingMode) }
    }

    @Published var spreadPreference: SpreadPreference {
        didSet { defaults.set(spreadPreference.rawValue, forKey: Keys.spreadPreference) }
    }

    @Published var theme: ReaderTheme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }

    @Published var isRightToLeft: Bool {
        didSet { defaults.set(isRightToLeft, forKey: Keys.isRightToLeft) }
    }

    @Published var coverSinglePage: Bool {
        didSet { defaults.set(coverSinglePage, forKey: Keys.coverSinglePage) }
    }

    @Published var inkContrast: Double {
        didSet { defaults.set(inkContrast, forKey: Keys.inkContrast) }
    }

    @Published var inkSharpness: Double {
        didSet { defaults.set(inkSharpness, forKey: Keys.inkSharpness) }
    }

    @Published var warmPaperLevel: Double {
        didSet { defaults.set(warmPaperLevel, forKey: Keys.warmPaperLevel) }
    }

    @Published var pageDimLevel: Double {
        didSet { defaults.set(pageDimLevel, forKey: Keys.pageDimLevel) }
    }

    @Published var invertPages: Bool {
        didSet { defaults.set(invertPages, forKey: Keys.invertPages) }
    }

    @Published var tapEdgesToTurn: Bool {
        didSet { defaults.set(tapEdgesToTurn, forKey: Keys.tapEdgesToTurn) }
    }

    @Published var keepScreenAwake: Bool {
        didSet { defaults.set(keepScreenAwake, forKey: Keys.keepScreenAwake) }
    }

    init() {
        let modeRaw = defaults.string(forKey: Keys.readingMode) ?? ""
        self.readingMode = ReadingMode(rawValue: modeRaw) ?? .pageCurl

        let spreadRaw = defaults.string(forKey: Keys.spreadPreference) ?? ""
        self.spreadPreference = SpreadPreference(rawValue: spreadRaw) ?? .auto

        let themeRaw = defaults.string(forKey: Keys.theme) ?? ""
        self.theme = ReaderTheme(rawValue: themeRaw) ?? .dark

        self.isRightToLeft = defaults.object(forKey: Keys.isRightToLeft) as? Bool ?? false
        self.coverSinglePage = defaults.object(forKey: Keys.coverSinglePage) as? Bool ?? true
        self.inkContrast = defaults.object(forKey: Keys.inkContrast) as? Double ?? 1.05
        self.inkSharpness = defaults.object(forKey: Keys.inkSharpness) as? Double ?? 0.15
        self.warmPaperLevel = defaults.object(forKey: Keys.warmPaperLevel) as? Double ?? 0.0
        self.pageDimLevel = defaults.object(forKey: Keys.pageDimLevel) as? Double ?? 0.0
        self.invertPages = defaults.object(forKey: Keys.invertPages) as? Bool ?? false
        self.tapEdgesToTurn = defaults.object(forKey: Keys.tapEdgesToTurn) as? Bool ?? true
        self.keepScreenAwake = defaults.object(forKey: Keys.keepScreenAwake) as? Bool ?? true
    }

    func resetEnhancements() {
        inkContrast = 1.05
        inkSharpness = 0.15
        warmPaperLevel = theme.defaultWarmth
        pageDimLevel = 0.0
        invertPages = false
    }

    var effectiveWarmth: Double {
        max(warmPaperLevel, theme == .sepia ? 0.10 : 0.0)
    }

    var enhancementSignature: String {
        String(format: "%.2f_%.2f_%d", inkContrast, inkSharpness, invertPages ? 1 : 0)
    }
}
