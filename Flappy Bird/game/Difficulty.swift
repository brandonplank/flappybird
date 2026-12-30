//
//  Difficulty.swift
//  Flappy Bird
//
//  The options on the challenge page of the settings that make rounds easier or
//  harder.
//

import CoreGraphics
import Foundation

/// A setting with more than two values. Tapping it goes to the next one.
protocol SettingChoice: CaseIterable, Equatable, RawRepresentable where RawValue == String {
    var label: String { get }
}

extension SettingChoice {
    var next: Self {
        let all = Array(Self.allCases)
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

// Raw values are saved in the settings, the replays and the names of the best
// scores. Don't change them.

enum GameSpeed: String, SettingChoice, Codable {
    case normal = "1"
    case fast = "1.25"
    case faster = "1.5"
    case fastest = "2"
    case slow = "0.75"

    var factor: Double { Double(rawValue)! }
    var label: String { "\(rawValue)X" }
}

/// The room between the halves of a pipe.
enum PipeGap: String, SettingChoice, Codable {
    case normal, narrow, wide

    var height: CGFloat {
        switch self {
        case .normal: return 130
        case .narrow: return 115
        case .wide: return 160
        }
    }

    var label: String {
        switch self {
        case .normal: return localized("NORMAL")
        case .narrow: return localized("NARROW")
        case .wide: return localized("WIDE")
        }
    }
}

/// How far it is from one pipe to the next.
enum PipeSpacing: String, SettingChoice, Codable {
    case normal, close, far

    var distance: CGFloat {
        switch self {
        case .normal: return 200
        case .close: return 170
        // A pipe every 1.3 seconds, like version 1.3 of the original game.
        case .far: return 260
        }
    }

    var label: String {
        switch self {
        case .normal: return localized("NORMAL")
        case .close: return localized("CLOSE")
        case .far: return localized("FAR")
        }
    }
}

/// What a round is played with. It stays the same until the next one.
struct Difficulty: Codable, Equatable {
    var speed = GameSpeed.normal
    var speedsUp = false
    var gap = PipeGap.normal
    var spacing = PipeSpacing.normal

    static let standard = Difficulty()

    private static let pointsPerSpeedUp = 10
    private static let speedUp = 0.05
    private static let topSpeed = 2.5

    /// How fast the round's clock runs. Everything follows it: the bird, the
    /// pipes and the scenery.
    func clockSpeed(score: Int) -> Double {
        guard speedsUp else {
            return speed.factor
        }

        let steps = Double(score / Self.pointsPerSpeedUp)
        return min(speed.factor + steps * Self.speedUp, Self.topSpeed)
    }

    /// What isn't normal, such as "1.5X, PIPE GAP: NARROW". Nil if everything is.
    var summary: String? {
        func text(_ setting: GameSetting, _ value: String? = nil) -> String {
            let label = setting.label.joined(separator: " ")
            return value.map { "\(label): \($0)" } ?? label
        }

        let parts = [
            speed == .normal ? nil : speed.label,
            speedsUp ? text(.speedUp) : nil,
            gap == .normal ? nil : text(.pipeGap, gap.label),
            spacing == .normal ? nil : text(.pipeSpacing, spacing.label)
        ].compactMap { $0 }

        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Added to the name of the best score, because rounds with another
    /// difficulty can't be compared. Empty for the standard one.
    var scoreSuffix: String {
        guard self != .standard else {
            return ""
        }

        return ".\(speed.rawValue)\(speedsUp ? "+" : "").\(gap.rawValue).\(spacing.rawValue)"
    }
}
