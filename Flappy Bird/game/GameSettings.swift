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
    case randomColors
    case haptics
    case scorePop
    case adaptiveBackground
    /// The only one that isn't on or off. See `GameSettings.flightStyle`.
    case physics = "flightStyle"
    case movingPipes
    case legacySprites
    case saveReplays
    case telemetry

    /// One string per line, in the player's language. See `PixelText` for the
    /// characters available.
    var label: [String] {
        switch self {
        case .sounds: return localizedLines("SOUND")
        case .newBirds: return localizedLines("NEW BIRDS")
        case .randomColors: return localizedLines("RANDOM\nCOLORS")
        case .haptics: return localizedLines("HAPTICS")
        case .scorePop: return localizedLines("SCORE POP")
        case .adaptiveBackground: return localizedLines("ADAPTIVE\nBACKGROUND")
        case .physics: return localizedLines("PHYSICS")
        case .movingPipes: return localizedLines("MOVING\nPIPES")
        case .legacySprites: return localizedLines("LEGACY\nSPRITES")
        case .saveReplays: return localizedLines("SAVE\nREPLAYS")
        case .telemetry: return localizedLines("TELEMETRY")
        }
    }

    /// What the option does, for its tooltip.
    var details: String {
        switch self {
        case .sounds:
            return localized("Plays sounds in the game and the menus.")
        case .newBirds:
            return localized(
                "Adds green, peach and purple birds, and a rare one, " +
                    "to the red, blue and yellow."
            )
        case .randomColors:
            return localized(
                "Paints a bird in brand new colors every round, " +
                    "in place of the usual ones."
            )
        case .haptics:
            return localized("Vibrates when you score, crash or press a button.")
        case .scorePop:
            return localized("Makes the score grow for a moment with every point.")
        case .adaptiveBackground:
            #if os(watchOS)
            return localized("Always night. When off, day or night is random.")
            #else
            return localized(
                "Day in light mode and night in dark mode. When off, " +
                    "it's random."
            )
            #endif
        case .physics:
            return localized(
                "Original flies like version 1.3 of the first game. Legacy " +
                    "and classic are how this app used to fly."
            )
        case .movingPipes:
            return localized(
                "From %d points on, the pipes go up and " +
                    "down. Scores that get there have their own best.",
                PipeMotion.stillPipes
            )
        case .legacySprites:
            return localized("Pipes in the style of the original game.")
        case .saveReplays:
            return localized(
                "Keeps your last %d rounds to watch " +
                    "again. Favorites are never replaced.",
                ReplayStore.limit
            )
        case .telemetry:
            return localized(
                "Sends crash and performance reports to the developer, " +
                    "with your device model and a random ID."
            )
        }
    }

    var defaultValue: Bool {
        switch self {
        case .sounds, .newBirds, .haptics, .scorePop, .movingPipes, .saveReplays, .telemetry:
            return true
        case .randomColors, .adaptiveBackground, .physics, .legacySprites:
            return false
        }
    }

    /// Whether the option does anything on this platform.
    var isAvailable: Bool {
        switch self {
        case .haptics:
            #if os(tvOS)
            return false
            #else
            return true
            #endif
        case .telemetry:
            #if os(watchOS)
            return false
            #else
            return CrashReporting.isConfigured
            #endif
        default:
            return true
        }
    }

    static var available: [GameSetting] {
        allCases.filter(\.isAvailable)
    }
}

/// The ways the bird can move.
enum FlightStyle: String, CaseIterable, Codable {
    /// Like version 1.3 of the original game. See `BirdFlight`.
    case original
    /// What this app did before that. The nose stays up for a moment after each
    /// flap, and the wings never stop.
    case legacy
    /// Older still. The nose follows the speed, and flaps are a little stronger.
    case classic

    var label: String {
        switch self {
        case .original: return localized("ORIGINAL")
        case .legacy: return localized("LEGACY")
        case .classic: return localized("CLASSIC")
        }
    }

    var next: FlightStyle {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// Setting values, saved to UserDefaults and cached because the game reads
/// some of them every frame.
struct GameSettings {
    private var values = [GameSetting: Bool]()

    var flightStyle: FlightStyle {
        didSet {
            UserDefaults.standard.set(flightStyle.rawValue, forKey: GameSetting.physics.rawValue)
        }
    }

    init() {
        // There used to be a switch for classic physics.
        flightStyle = UserDefaults.standard
            .string(forKey: GameSetting.physics.rawValue)
            .flatMap(FlightStyle.init) ??
            (UserDefaults.standard.bool(forKey: "classicPhysics") ? .classic : .original)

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
