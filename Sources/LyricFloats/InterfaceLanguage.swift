import Foundation
import LyricFloatsCore

enum InterfaceLanguage: String, CaseIterable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    private static let chineseBundle = Bundle.main.path(forResource: "zh-Hans", ofType: "lproj")
        .flatMap(Bundle.init(path:))

    private var usesChinese: Bool {
        switch self {
        case .system:
            Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } == "zh"
        case .simplifiedChinese: true
        case .english: false
        }
    }

    var locale: Locale {
        self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue)
    }

    func text(_ key: String) -> String {
        guard usesChinese, let bundle = Self.chineseBundle else { return key }
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    func name(for choice: Self) -> String {
        switch choice {
        case .system: text("Follow System")
        case .simplifiedChinese: "简体中文"
        case .english: "English"
        }
    }

    func name(for style: ChineseLyricsStyle) -> String {
        switch style {
        case .original: text("Original")
        case .simplified: text("Simplified Chinese")
        case .traditional: text("Traditional Chinese")
        }
    }
}
