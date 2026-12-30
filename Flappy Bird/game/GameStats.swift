//
//  GameStats.swift
//  Flappy Bird
//

import Foundation

/// Totals over every round played on this device.
struct GameStats: Codable, Equatable {
    private(set) var rounds = 0
    private(set) var points = 0
    private(set) var flaps = 0
    private(set) var secondsPlayed: TimeInterval = 0

    private static let key = "gameStats"

    static func load(from defaults: UserDefaults = .standard) -> GameStats {
        defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(GameStats.self, from: $0) }
            ?? GameStats()
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    mutating func addRound(score: Int, flaps: Int, seconds: TimeInterval) {
        rounds += 1
        points += score
        self.flaps += flaps
        secondsPlayed += seconds
    }

    // MARK: Text

    var averageText: String {
        String(
            format: "%.1f",
            locale: Localization.locale,
            rounds == 0 ? 0 : Double(points) / Double(rounds)
        )
    }

    var timeText: String {
        let seconds = Int(secondsPlayed)

        return seconds >= 3600
            ? localized("%1$dH %2$dM", seconds / 3600, seconds / 60 % 60)
            : localized("%1$dM %2$dS", seconds / 60, seconds % 60)
    }
}
