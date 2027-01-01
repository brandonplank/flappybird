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
    // Each section is a page of the panel, so keep them together.

    // General
    case sounds = "playSounds"
    case haptics
    /// Everything in `Leaderboard`.
    case onlinePlay
    /// See `GameSettings.frameRate`.
    case frameRate
    case showFPS
    /// See `UpdateCheck`.
    case updateNotices
    case telemetry

    // Look
    case newBirds
    case randomColors
    case adaptiveBackground
    case scrollingBackground
    case legacySprites
    /// See `Platform.setClassicIcon`.
    case classicIcon

    // Gameplay
    /// See `GameSettings.flightStyle`.
    case physics = "flightStyle"
    case movingPipes
    case scorePop
    case saveReplays

    // Challenge
    case gameSpeed
    case speedUp
    case pipeGap
    case pipeSpacing
    case timer
    case quickRestart

    enum Section {
        case general, look, gameplay, challenge
        /// Has no settings, only names.
        case credits

        var title: String {
            switch self {
            case .general: return localized("GENERAL")
            case .look: return localized("LOOK")
            case .gameplay: return localized("GAMEPLAY")
            case .challenge: return localized("CHALLENGE")
            case .credits: return localized("CREDITS")
            }
        }
    }

    var section: Section {
        switch self {
        case .sounds, .haptics, .onlinePlay, .frameRate, .showFPS, .updateNotices, .telemetry:
            return .general
        case .newBirds, .randomColors, .adaptiveBackground, .scrollingBackground,
             .legacySprites, .classicIcon:
            return .look
        case .physics, .movingPipes, .scorePop, .saveReplays:
            return .gameplay
        case .gameSpeed, .speedUp, .pipeGap, .pipeSpacing, .timer, .quickRestart:
            return .challenge
        }
    }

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
        case .scrollingBackground: return localizedLines("SCROLLING\nBACKGROUND")
        case .physics: return localizedLines("PHYSICS")
        case .movingPipes: return localizedLines("MOVING\nPIPES")
        case .legacySprites: return localizedLines("LEGACY\nSPRITES")
        case .classicIcon: return localizedLines("CLASSIC\nICON")
        case .saveReplays: return localizedLines("SAVE\nREPLAYS")
        case .onlinePlay: return localizedLines("ONLINE\nPLAY")
        case .frameRate: return localizedLines("FRAME\nRATE")
        case .showFPS: return localizedLines("SHOW FPS")
        case .updateNotices: return localizedLines("UPDATE\nNOTICES")
        case .telemetry: return localizedLines("TELEMETRY")
        case .gameSpeed: return localizedLines("GAME\nSPEED")
        case .speedUp: return localizedLines("SPEED UP")
        case .pipeGap: return localizedLines("PIPE GAP")
        case .pipeSpacing: return localizedLines("PIPE\nSPACING")
        case .timer: return localizedLines("TIMER")
        case .quickRestart: return localizedLines("QUICK\nRESTART")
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
                    "to the red, blue and yellow. Only when the bird is random."
            )
        case .randomColors:
            return localized(
                "Paints a bird in brand new colors every round, " +
                    "in place of the usual ones. Only when the bird is random."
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
        case .scrollingBackground:
            return localized("Moves the sky and the city slowly past the bird.")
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
        case .classicIcon:
            return localized(
                "Keeps the classic app icon in dark mode. Tinted and clear home " +
                    "screens still change its colors."
            )
        case .saveReplays:
            return localized(
                "Keeps your last %d rounds to watch " +
                    "again. Favorites are never replaced.",
                ReplayStore.limit
            )
        case .onlinePlay:
            return localized(
                "Shows the leaderboard and sends your scores if you joined. " +
                    "When off, the game never contacts the leaderboard."
            )
        case .frameRate:
            return localized(
                "How many pictures per second the game draws. 120 is smoother, " +
                    "60 saves battery."
            )
        case .showFPS:
            return localized("Shows the frame rate in the corner of the screen.")
        case .updateNotices:
            return localized(
                "Tells you when there is a new version. Asks GitHub once a day. " +
                    "Turn it on again to see a version you skipped."
            )
        case .telemetry:
            return localized(
                "Sends crash and performance reports to the developer, " +
                    "with your device model and a random ID."
            )
        case .gameSpeed:
            return localized(
                "How fast everything moves. Each speed has its own best score."
            )
        case .speedUp:
            return localized(
                "Gets a little faster every 10 points. Has its own best score."
            )
        case .pipeGap:
            return localized(
                "The room between the upper and lower pipe. Each size has its " +
                    "own best score."
            )
        case .pipeSpacing:
            return localized(
                "How far apart the pipes are. Far is like version 1.3 of the " +
                    "first game. Each distance has its own best score."
            )
        case .timer:
            return localized("Shows how long the round has taken.")
        case .quickRestart:
            return localized(
                "Skips the results after a crash. To get back to the menu, " +
                    "pause a round."
            )
        }
    }

    var defaultValue: Bool {
        switch self {
        case .sounds, .newBirds, .haptics, .scrollingBackground, .scorePop, .movingPipes,
             .saveReplays, .onlinePlay, .updateNotices, .telemetry:
            return true
        case .randomColors, .adaptiveBackground, .physics, .legacySprites,
             .classicIcon, .frameRate, .showFPS, .gameSpeed, .speedUp, .pipeGap, .pipeSpacing, .timer,
             .quickRestart:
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
        case .onlinePlay:
            return Leaderboard.isConfigured
        case .classicIcon:
            return Platform.canChangeIcon
        case .frameRate:
            return Platform.hasFastScreen
        case .showFPS, .updateNotices:
            // A watch gets its updates with the iPhone app.
            #if os(watchOS)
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
enum FlightStyle: String, SettingChoice, Codable {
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
}

/// The most frames per second. The game plays the same with either.
enum FrameRate: String, SettingChoice {
    case fast = "120"
    case normal = "60"

    var framesPerSecond: Int { Int(rawValue)! }
    var label: String { "\(rawValue) FPS" }
}

/// Setting values, saved to UserDefaults and cached because the game reads
/// some of them every frame.
struct GameSettings {
    private var values = [GameSetting: Bool]()

    private(set) var frameRate: FrameRate
    private(set) var flightStyle: FlightStyle
    private var gameSpeed: GameSpeed
    private var pipeGap: PipeGap
    private var pipeSpacing: PipeSpacing

    /// For the next round.
    var difficulty: Difficulty {
        Difficulty(
            speed: gameSpeed,
            speedsUp: self[.speedUp],
            gap: pipeGap,
            spacing: pipeSpacing
        )
    }

    init() {
        // There used to be a switch for classic physics.
        flightStyle = Self.saved(.physics) ??
            (UserDefaults.standard.bool(forKey: "classicPhysics") ? .classic : .original)
        frameRate = Self.saved(.frameRate) ?? .fast
        gameSpeed = Self.saved(.gameSpeed) ?? .normal
        pipeGap = Self.saved(.pipeGap) ?? .normal
        pipeSpacing = Self.saved(.pipeSpacing) ?? .normal

        for setting in GameSetting.allCases {
            values[setting] = UserDefaults.standard
                .object(forKey: setting.rawValue) as? Bool
        }

        #if os(iOS)
        // Whatever was saved, show what the icon really is.
        values[.classicIcon] = Platform.hasClassicIcon
        #endif
    }

    // MARK: Choices

    private static func saved<Choice: SettingChoice>(_ setting: GameSetting) -> Choice? {
        UserDefaults.standard.string(forKey: setting.rawValue).flatMap(Choice.init)
    }

    /// The current choice, or nil for settings that are on or off.
    func choiceLabel(for setting: GameSetting) -> String? {
        switch setting {
        case .frameRate: return frameRate.label
        case .physics: return flightStyle.label
        case .gameSpeed: return gameSpeed.label
        case .pipeGap: return pipeGap.label
        case .pipeSpacing: return pipeSpacing.label
        default: return nil
        }
    }

    /// Goes to the next choice, or switches the setting on or off.
    mutating func change(_ setting: GameSetting) {
        func next<Choice: SettingChoice>(_ choice: inout Choice) {
            choice = choice.next
            UserDefaults.standard.set(choice.rawValue, forKey: setting.rawValue)
        }

        switch setting {
        case .frameRate: next(&frameRate)
        case .physics: next(&flightStyle)
        case .gameSpeed: next(&gameSpeed)
        case .pipeGap: next(&pipeGap)
        case .pipeSpacing: next(&pipeSpacing)
        default: self[setting].toggle()
        }
    }

    // MARK: Switches

    subscript(setting: GameSetting) -> Bool {
        get { values[setting] ?? setting.defaultValue }
        set {
            values[setting] = newValue
            UserDefaults.standard.set(newValue, forKey: setting.rawValue)
        }
    }
}
