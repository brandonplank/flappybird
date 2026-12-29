//
//  CrashReporting.swift
//  Flappy Bird
//

import Foundation
import Sentry

/// Sends crash reports to Sentry. Not on watchOS, where Sentry can't detect
/// crashes.
enum CrashReporting {

    /// Call this first thing at launch, to catch crashes while starting up.
    ///
    /// Does nothing unless the build has a `SENTRY_DSN`. It isn't in the
    /// repository, so only official builds send reports. See the README.
    static func start() {
        guard let dsn = Bundle.main.object(
            forInfoDictionaryKey: "SentryDSN"
        ) as? String, !dsn.isEmpty else {
            return
        }

        SentrySDK.start { options in
            options.dsn = dsn
            options.tracesSampleRate = 0.5

            #if DEBUG
            options.environment = "development"
            #endif

            #if os(macOS)
            // AppKit swallows these otherwise.
            options.enableUncaughtNSExceptionReporting = true
            #endif
        }
    }
}
