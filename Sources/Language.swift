import AppKit
import Foundation

enum Language: String, CaseIterable, Identifiable {
    case english = "en"
    case turkish = "tr"

    static let key = "language"
    static var current = Language(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .english

    var id: String { rawValue }
    var title: String { self == .english ? "English" : "Türkçe" }
    var locale: Locale { Locale(identifier: self == .english ? "en_US" : "tr_TR") }

    static func settleMenus() {
        let wanted = [current.rawValue]
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        if domain?["AppleLanguages"] as? [String] != wanted { UserDefaults.standard.set(wanted, forKey: "AppleLanguages") }
    }
}

func say(_ english: @autoclosure () -> String, _ turkish: @autoclosure () -> String) -> String {
    Language.current == .english ? english() : turkish()
}

enum Theme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let key = "theme"
    static var stored: Theme { Theme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .light }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return say("System", "Sistem")
        case .light: return say("Light", "Açık")
        case .dark: return say("Dark", "Koyu")
        }
    }

    func apply() {
        NSApplication.shared.appearance = self == .system ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua)
    }
}

extension String {
    func holds(_ text: String) -> Bool {
        [Language.turkish, .english].contains { range(of: text, options: .caseInsensitive, range: nil, locale: $0.locale) != nil }
    }
}
