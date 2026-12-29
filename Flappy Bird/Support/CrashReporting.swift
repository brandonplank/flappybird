//
//  CrashReporting.swift
//  Flappy Bird
//

import Foundation
import Sentry

/// Sends crash reports to Sentry. Not on watchOS, where Sentry can't detect
/// crashes.
enum CrashReporting {

    /// Where to send reports. It isn't in the repository, so only official
    /// builds have one. See the README.
    private static let dsn = Bundle.main.object(
        forInfoDictionaryKey: "SentryDSN"
    ) as? String ?? ""

    static var isConfigured: Bool {
        !dsn.isEmpty
    }

    /// Call this first thing at launch, to catch crashes while starting up.
    /// Does nothing if the player has turned telemetry off.
    static func start() {
        guard isConfigured, GameSettings()[.telemetry] else {
            return
        }

        SentrySDK.start { options in
            options.dsn = dsn
            options.tracesSampleRate = 0.5

            // Don't hold up the game to send more when it's turned off.
            options.shutdownTimeInterval = 0

            #if DEBUG
            options.environment = "development"
            #endif

            #if os(macOS)
            // AppKit swallows these otherwise.
            options.enableUncaughtNSExceptionReporting = true
            #endif
        }
    }

    static func stop() {
        SentrySDK.close()
    }
}
