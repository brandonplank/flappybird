//
//  GameSettings.swift
//  Flappy Bird
//

import Foundation

/// The options in the settings panel, in the order they are shown.
///
/// To add one, add a case and fill in the properties below. The panel, input
/// handling and storage all follow from this list. Read it with
/// `settings[.yourCase]` in `GameScene`.
enum GameSetting: String, CaseIterable {
    // Raw values are the UserDefaults keys. Don't rename them.
    case sounds = "playSounds"
    case newBirds
    case haptics
    case scorePop
    case adaptiveBackground
    case classicPhysics
    case legacySprites
    case saveReplays

    /// One string per line. See `PixelText` for the characters available.
    var label: [String] {
        switch self {
        case .sounds: return ["SOUND"]
        case .newBirds: return ["NEW BIRDS"]
        case .haptics: return ["HAPTICS"]
        case .scorePop: return ["SCORE POP"]
        case .adaptiveBackground: return ["ADAPTIVE", "BACKGROUND"]
        case .classicPhysics: return ["CLASSIC", "PHYSICS"]
        case .legacySprites: return ["LEGACY", "SPRITES"]
        case .saveReplays: return ["SAVE", "REPLAYS"]
        }
    }

    var defaultValue: Bool {
        switch self {
        case .sounds, .newBirds, .haptics, .scorePop, .saveReplays: return true
        case .adaptiveBackground, .classicPhysics, .legacySprites: return false
        }
    }

    /// Whether the option does anything on this platform.
    var isAvailable: Bool {
        #if os(tvOS)
        return self != .haptics
        #else
        return true
        #endif
    }

    static var available: [GameSetting] {
        allCases.filter(\.isAvailable)
    }
}

/// Setting values, saved to UserDefaults and cached because the game reads
/// some of them every frame.
struct GameSettings {
    private var values = [GameSetting: Bool]()

    init() {
        for setting in GameSetting.allCases {
            values[setting] = UserDefaults.standard
                .object(forKey: setting.rawValue) as? Bool
        }
    }

    subscript(setting: GameSetting) -> Bool {
        get { values[setting] ?? setting.defaultValue }
        set {
            values[setting] = newValue
            UserDefaults.standard.set(newValue, forKey: setting.rawValue)
        }
    }
}
