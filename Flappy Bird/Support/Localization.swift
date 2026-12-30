//
//  Localization.swift
//  Flappy Bird
//
//  Translations are in Localizable.xcstrings. The English text is the key.
//  After changing Chinese, Japanese or Korean, run scripts/make-pixel-glyphs.py.
//

import Foundation

enum Localization {
    /// The language the texts are in, such as "de" or "zh-Hans".
    static let language = Bundle.main.preferredLocalizations.first ?? "en"

    static let locale = Locale(identifier: language)
}

/// The text in the player's language, or in English if there's no translation.
func localized(_ text: String) -> String {
    Bundle.main.localizedString(forKey: text, value: text, table: nil)
}

/// For labels that can have several lines.
func localizedLines(_ text: String) -> [String] {
    localized(text).components(separatedBy: "\n")
}

/// For texts with numbers in them.
func localized(_ format: String, _ arguments: CVarArg...) -> String {
    // The pixel lettering only has 0 to 9.
    String(
        format: localized(format),
        locale: Locale(identifier: "en_US_POSIX"),
        arguments: arguments
    )
}
