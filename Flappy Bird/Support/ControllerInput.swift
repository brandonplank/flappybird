//
//  ControllerInput.swift
//  Flappy Bird
//
//  Game controllers. A watch doesn't support them.
//

#if !os(watchOS)
import GameController
#if canImport(UIKit)
import UIKit
#endif

/// Turns the buttons of every connected controller into actions.
final class ControllerInput {

    enum Action {
        /// Chooses the selected button, or flaps.
        case primary
        /// Only flaps.
        case flap
        case move(GameScene.Direction)
        case back
        case pause
        /// Starts the round over.
        case restart
    }

    /// How far a stick has to be pushed to count, and come back to count again.
    private static let pushed: Float = 0.6
    private static let released: Float = 0.35

    private let perform: (Action) -> Void
    private let controllerLost: () -> Void
    private var observers = [NSObjectProtocol]()

    init(perform: @escaping (Action) -> Void, controllerLost: @escaping () -> Void) {
        self.perform = perform
        self.controllerLost = controllerLost

        GCController.controllers().forEach(attach)

        observe(.GCControllerDidConnect) { [weak self] controller in
            self?.attach(controller)
        }
        observe(.GCControllerDidDisconnect) { [weak self] controller in
            guard controller.extendedGamepad != nil else { return }
            self?.updateIdleTimer()
            self?.controllerLost()
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func observe(
        _ name: Notification.Name,
        then handle: @escaping (GCController) -> Void
    ) {
        observers.append(
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { notification in
                (notification.object as? GCController).map(handle)
            }
        )
    }

    func attach(_ controller: GCController) {
        // The remote of an Apple TV is a controller too, but not one of these.
        guard let gamepad = controller.extendedGamepad else {
            return
        }

        on(gamepad.buttonY, .flap)
        on(gamepad.leftShoulder, .flap)
        on(gamepad.rightShoulder, .flap)
        on(gamepad.leftTrigger, .flap)
        on(gamepad.rightTrigger, .flap)
        gamepad.buttonOptions.map { on($0, .restart) }

        // tvOS already sends these like the buttons of its remote.
        #if !os(tvOS)
        on(gamepad.buttonA, .primary)
        on(gamepad.buttonB, .back)
        on(gamepad.buttonX, .flap)
        on(gamepad.buttonMenu, .pause)
        on(gamepad.dpad.up, .move(.up))
        on(gamepad.dpad.down, .move(.down))
        on(gamepad.dpad.left, .move(.left))
        on(gamepad.dpad.right, .move(.right))
        #endif

        var isPushed = false

        gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            let distance = max(abs(x), abs(y))

            if isPushed {
                isPushed = distance > Self.released
            } else if distance > Self.pushed {
                isPushed = true
                self?.perform(
                    .move(abs(x) > abs(y) ? (x > 0 ? .right : .left) : (y > 0 ? .up : .down))
                )
            }
        }

        updateIdleTimer()
    }

    private func on(_ button: GCControllerButtonInput, _ action: Action) {
        button.pressedChangedHandler = { [weak self] _, _, isPressed in
            if isPressed {
                self?.perform(action)
            }
        }
    }

    /// Without touches, the screen would turn off in the middle of a round.
    private func updateIdleTimer() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled =
            GCController.controllers().contains { $0.extendedGamepad != nil }
        #endif
    }
}
#endif
