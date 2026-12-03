import CoreText
import SwiftUI

enum BoardTheme: String, CaseIterable, Identifiable {
    case light = "Светлая"
    case dark = "Тёмная"

    var id: Self { self }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

enum BoardAccent: String, CaseIterable, Identifiable {
    case red = "Красный"
    case orange = "Оранжевый"
    case blue = "Синий"
    case green = "Зелёный"
    case pink = "Розовый"

    var id: Self { self }

    fileprivate var shades: (light: UInt32, dark: UInt32, lightText: UInt32, darkText: UInt32) {
        switch self {
        case .red: (0xF2173E, 0xFF4962, 0xC10023, 0xFF7890)
        case .orange: (0xEF5000, 0xFF7600, 0xB13800, 0xFF9A45)
        case .blue: (0x0055FF, 0x5795FF, 0x0047D0, 0x91BAFF)
        case .green: (0x5C9400, 0xB4FF00, 0x3E6E00, 0xC1FF49)
        case .pink: (0xE60083, 0xFF38B0, 0xB90069, 0xFF7FD0)
        }
    }
}

struct BoardPalette {
    let theme: BoardTheme
    let accent: BoardAccent

    private var dark: Bool { theme == .dark }

    var background: Color { Color(hex: dark ? 0x202124 : 0xFFFFFF) }
    var ink: Color { Color(hex: dark ? 0xF5F6F8 : 0x202124) }
    var surface: Color { Color(hex: dark ? 0x36383D : 0xF2F3F5) }
    var separator: Color { Color(hex: dark ? 0x505258 : 0xDFE1E5) }
    var highlight: Color { Color(hex: dark ? accent.shades.dark : accent.shades.light) }
    var strongAccent: Color { Color(hex: dark ? accent.shades.darkText : accent.shades.lightText) }
    var courtLine: Color { Color(hex: dark ? 0x737881 : 0x8D929B) }
    var courtDot: Color { Color(hex: dark ? 0x575960 : 0xBDC1C9) }
}

enum BoardStyle {
    static let inset: CGFloat = 8
    static let playerSize: CGFloat = 30
    static let touchSize: CGFloat = 44

    private static let regular = register(file: "Plex-400", name: "IBMPlexMono")
    private static let semibold = register(file: "Plex-600", name: "IBMPlexMono-SmBld")

    static let title = font(semibold, size: 14, relativeTo: .subheadline, fallbackWeight: .semibold)
    static let text = font(regular, size: 14, relativeTo: .subheadline, fallbackWeight: .regular)
    static let caption = font(semibold, size: 12, relativeTo: .caption, fallbackWeight: .semibold)

    // A player number must fit in the fixed-size marker at every board scale.
    static let playerNumber = semibold.map { Font.custom($0, fixedSize: 17) }
        ?? .system(size: 17, weight: .semibold, design: .monospaced)

    private static func register(file: String, name: String) -> String? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "otf"),
              CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) else { return nil }
        return name
    }

    private static func font(
        _ name: String?, size: CGFloat, relativeTo style: Font.TextStyle, fallbackWeight: Font.Weight
    ) -> Font {
        guard let name else { return .system(style, design: .monospaced, weight: fallbackWeight) }
        return .custom(name, size: size, relativeTo: style)
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
