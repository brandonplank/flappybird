//
//  UpdateCheck.swift
//  Flappy Bird
//
//  Asks GitHub for the newest release, at most once a day. Nothing about the
//  player is sent.
//

import Foundation

enum UpdateCheck {
    static let page = URL(string: "https://github.com/brandonplank/flappybird/releases/latest")!
    private static let latest = URL(
        string: "https://api.github.com/repos/brandonplank/flappybird/releases/latest"
    )!

    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let reminderInterval: TimeInterval = 3 * 24 * 60 * 60

    private enum Key {
        static let latestVersion = "updateLatestVersion"
        static let lastCheck = "updateLastCheck"
        static let skippedVersion = "updateSkippedVersion"
        static let remindAfter = "updateRemindAfter"
    }

    private static var defaults: UserDefaults { .standard }

    static let currentVersion =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private static var isOn: Bool {
        let setting = GameSetting.updateNotices
        let saved = defaults.object(forKey: setting.rawValue) as? Bool
        return setting.isAvailable && (saved ?? setting.defaultValue)
    }

    /// The version to tell the player about, if there is one.
    static var newVersion: String? {
        guard isOn,
              let version = defaults.string(forKey: Key.latestVersion),
              isVersion(version, newerThan: currentVersion),
              // A skipped version stays quiet until there is a newer one.
              isVersion(version, newerThan: defaults.string(forKey: Key.skippedVersion) ?? "0"),
              defaults.double(forKey: Key.remindAfter) < Date().timeIntervalSince1970 else {
            return nil
        }

        return version
    }

    /// Without a connection, it tries again the next time.
    static func refresh() async {
        let sinceLastCheck = Date().timeIntervalSince1970 - defaults.double(forKey: Key.lastCheck)

        // Below zero if the clock was changed.
        guard isOn, !(0..<checkInterval).contains(sinceLastCheck) else {
            return
        }

        struct Release: Decodable {
            let tag_name: String
        }

        let request = URLRequest(
            url: latest,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data) else {
            return
        }

        defaults.set(Date().timeIntervalSince1970, forKey: Key.lastCheck)

        // Other kinds of tags aren't versions to compare.
        if numbers(in: release.tag_name) != nil {
            defaults.set(release.tag_name, forKey: Key.latestVersion)
        }
    }

    static func remindLater() {
        defaults.set(Date().timeIntervalSince1970 + reminderInterval, forKey: Key.remindAfter)
    }

    static func skip(_ version: String) {
        defaults.set(version, forKey: Key.skippedVersion)
    }

    /// After the notices were turned on again: checks right away, and also tells
    /// about a version that was skipped.
    static func startOver() {
        [Key.lastCheck, Key.skippedVersion, Key.remindAfter].forEach(defaults.removeObject)
    }

    // MARK: Versions

    private static func numbers(in version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    /// By number, so that 0.4.10 is newer than 0.4.9.
    static func isVersion(_ version: String, newerThan other: String) -> Bool {
        guard let new = numbers(in: version), let old = numbers(in: other) else {
            return false
        }

        for index in 0..<max(new.count, old.count) {
            let (a, b) = (index < new.count ? new[index] : 0, index < old.count ? old[index] : 0)

            if a != b {
                return a > b
            }
        }

        return false
    }
}
