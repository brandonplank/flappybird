//
//  Platform.swift
//  Flappy Bird
//
//  Thin wrappers over the APIs that differ between iOS, macOS, tvOS and watchOS.
//

import SpriteKit

#if os(watchOS)
import WatchKit
#elseif os(macOS)
import AppKit
#else
import UIKit
#endif

/// Plays haptics on hardware that has them. Does nothing on Apple TV.
final class Haptics {
    #if os(iOS)
    private let impactFeedback = UIImpactFeedbackGenerator()
    private let notificationFeedback = UINotificationFeedbackGenerator()
    #endif

    func impact() {
        #if os(iOS)
        impactFeedback.impactOccurred()
        #elseif os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        #elseif os(watchOS)
        WKInterfaceDevice.current().play(.click)
        #endif
    }

    func error() {
        #if os(iOS)
        notificationFeedback.notificationOccurred(.error)
        #elseif os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        #elseif os(watchOS)
        WKInterfaceDevice.current().play(.failure)
        #endif
    }
}

enum Platform {
    /// Apple TV and Apple Watch have no web browser to open links in.
    static var canOpenLinks: Bool {
        #if os(tvOS) || os(watchOS)
        return false
        #else
        return true
        #endif
    }

    /// Whether there is a share sheet. See `Sharing`.
    static var canShare: Bool {
        #if os(iOS) || os(macOS)
        return true
        #else
        return false
        #endif
    }

    /// Whether a screen can show more than 60 frames per second.
    static var hasFastScreen: Bool {
        #if os(iOS)
        return UIScreen.main.maximumFramesPerSecond > 60
        #elseif os(macOS)
        return NSScreen.screens.contains { $0.maximumFramesPerSecond > 60 }
        #else
        return false
        #endif
    }

    static func open(_ url: URL) {
        #if os(iOS)
        UIApplication.shared.open(url)
        #elseif os(macOS)
        NSWorkspace.shared.open(url)
        #endif
    }
}
