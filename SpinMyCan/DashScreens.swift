// DashScreens.swift
// The screens of the dashboard, its fonts and its colour themes.

import UIKit

// MARK: — Ekrany dashboardu

enum DashboardScreen: Int, CaseIterable {
    case classic     = 0
    case lean        = 1
    case snake       = 2
    // 3 was Sudoku (removed in 1.23.0); raw values are saved on the phone, so the gap stays.
    case navigation  = 4
    case performance = 5
    case video       = 6
    case navClassic  = 7    // klasyk z mapą nawigacji na środku (zamiast prędkości)
    case disco       = 8    // tryb disco: duża okładka, RGB paski, motyw z albumu, karaoke lyrics
    case memories    = 9    // wspomnienia: slideshow zdjęć (tego dnia + ulubione + losowe) z przenikaniem
    case hacker      = 10   // terminal: surowe ramki CAN na żywo w stylu „hakera” (HackerScreen.swift)
    case custom      = 11   // put together by the rider (CustomLayout.swift)

    var title: String {
        switch self {
        case .classic:     return String(localized: "Klasyczny")
        case .lean:        return String(localized: "Lean — przechył")
        case .snake:       return String(localized: "Snake 🐍")
        case .navigation:  return String(localized: "Nawigacja 🗺️")
        case .performance: return String(localized: "Pomiary 🏁")
        case .video:       return String(localized: "Wideo 🎬")
        case .navClassic:  return String(localized: "Nawigacja + deska 🧭")
        case .disco:       return String(localized: "Disco 🪩")
        case .memories:    return String(localized: "Wspomnienia 📸")
        case .hacker:      return String(localized: "Terminal CAN 💻")
        case .custom:      return String(localized: "Moja deska 🧩")
        }
    }
    var icon: String {
        switch self {
        case .classic:     return "gauge.with.dots.needle.bottom.50percent"
        case .lean:        return "motorcycle"
        case .snake:       return "gamecontroller"
        case .navigation:  return "map.fill"
        case .performance: return "stopwatch"
        case .video:       return "play.rectangle.fill"
        case .navClassic:  return "location.north.line.fill"
        case .disco:       return "music.note"
        case .memories:    return "photo.stack"
        case .hacker:      return "terminal"
        case .custom:      return "square.grid.3x3.topleft.filled"
        }
    }
}

/// Font of the dashboard screens.
enum DashFont: String, CaseIterable {
    case pixel      // Monocraft — sharp pixel font, 1:1 with the display
    case rounded    // SF Rounded — smooth, heavy digits

    var title: String {
        switch self {
        case .pixel:   return String(localized: "Pikselowa")
        case .rounded: return String(localized: "Zaokrąglona")
        }
    }
}

// MARK: — Colour themes

/// Accent and background of the dashboard. Colours that mean something (left / right lean,
/// warnings, turn arrows) stay the same in every theme.
enum DashTheme: String, CaseIterable {
    case red, blue, amber, violet, mono

    var title: String {
        switch self {
        case .red:    return String(localized: "Czerwony")
        case .blue:   return String(localized: "Niebieski")
        case .amber:  return String(localized: "Bursztynowy")
        case .violet: return String(localized: "Fioletowy")
        case .mono:   return String(localized: "Czarno-biały")
        }
    }

    /// What a theme changes; nil = the standard colour of the dark / light palette.
    struct Colors {
        var accent: UIColor
        var background: (panel: UIColor, center: UIColor, header: UIColor)?
        var text: (main: UIColor, gray: UIColor, dim: UIColor, dimmer: UIColor)?
        var blobs: [UIColor]                    // the slow light behind the screen
    }

    func colors(dark: Bool) -> Colors {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
        switch self {
        case .red:
            return Colors(accent: dark ? c(1, 0.08, 0.02) : c(0.78, 0.08, 0.02), background: nil, text: nil,
                          blobs: [c(1, 0.10, 0.05), c(0.35, 0.15, 0.95), c(0.95, 0.25, 0.55)])
        case .blue:
            return Colors(accent: dark ? c(0.10, 0.50, 1) : c(0.03, 0.28, 0.72),
                          background: dark ? (c(0.02, 0.04, 0.09), c(0.02, 0.03, 0.07), c(0.02, 0.06, 0.12)) : nil, text: nil,
                          blobs: [c(0.05, 0.35, 1), c(0.05, 0.75, 0.90), c(0.25, 0.20, 0.95)])
        case .amber:
            // For the night: no white and no blue, so the eyes stay used to the dark.
            return Colors(accent: dark ? c(1, 0.55, 0.05) : c(0.62, 0.30, 0),
                          background: dark ? (c(0.06, 0.035, 0.01), c(0.045, 0.025, 0.005), c(0.09, 0.05, 0.01)) : nil,
                          text: dark ? (c(1, 0.72, 0.30), c(0.88, 0.58, 0.22), c(0.62, 0.40, 0.14), c(0.48, 0.31, 0.11)) : nil,
                          blobs: [c(1, 0.45, 0.05), c(0.85, 0.25, 0.02), c(1, 0.65, 0.15)])
        case .violet:
            return Colors(accent: dark ? c(0.72, 0.30, 1) : c(0.45, 0.12, 0.72),
                          background: dark ? (c(0.06, 0.02, 0.09), c(0.04, 0.015, 0.07), c(0.09, 0.03, 0.13)) : nil, text: nil,
                          blobs: [c(0.70, 0.15, 1), c(1, 0.15, 0.60), c(0.25, 0.25, 1)])
        case .mono:
            // The highest contrast there is, for full sun or tired eyes.
            return Colors(accent: dark ? .white : .black,
                          background: dark ? (.black, .black, .black) : (.white, .white, UIColor(white: 0.9, alpha: 1)),
                          text: dark ? (.white, UIColor(white: 0.95, alpha: 1), UIColor(white: 0.75, alpha: 1), UIColor(white: 0.62, alpha: 1))
                                     : (.black, UIColor(white: 0.08, alpha: 1), UIColor(white: 0.25, alpha: 1), UIColor(white: 0.35, alpha: 1)),
                          blobs: [])
        }
    }
}
