//
//  MacAppDelegate.swift
//  Flappy Bird (macOS)
//

import AppKit

@main
final class MacAppDelegate: NSObject, NSApplicationDelegate {

    private let gameViewController = MacGameViewController()
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = MacAppDelegate()

        app.delegate = delegate

        // NSApplication does not retain its delegate.
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        CrashReporting.start()

        NSApp.mainMenu = makeMainMenu()

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 432, height: 768),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Flappy Bird"
        window.isReleasedWhenClosed = false
        window.contentViewController = gameViewController
        window.contentMinSize = NSSize(width: 270, height: 480)
        window.collectionBehavior = .fullScreenPrimary
        window.tabbingMode = .disallowed
        window.setContentSize(NSSize(width: 432, height: 768))
        window.center()
        window.setFrameAutosaveName("GameWindow")
        window.makeKeyAndOrderFront(nil)

        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Replays opened from the Finder or another app.
    func application(_ application: NSApplication, open urls: [URL]) {
        urls.last.map(ReplayInbox.receive)
    }

    func applicationDidResignActive(_ notification: Notification) {
        gameViewController.pauseGame()
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        true
    }

    // MARK: Menu

    private func makeMainMenu() -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About Flappy Bird",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Hide Flappy Bird",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        ).keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Flappy Bird",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            withTitle: "Close",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        windowMenu.addItem(
            withTitle: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(
            withTitle: "Enter Full Screen",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f"
        ).keyEquivalentModifierMask = [.command, .control]

        let mainMenu = NSMenu()

        for menu in [appMenu, windowMenu] {
            let item = NSMenuItem()
            item.submenu = menu
            mainMenu.addItem(item)
        }

        NSApp.windowsMenu = windowMenu
        return mainMenu
    }
}
