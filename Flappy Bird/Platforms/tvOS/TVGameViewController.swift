//
//  TVGameViewController.swift
//  Flappy Bird (tvOS)
//

import SpriteKit
import UIKit

final class TVGameViewController: UIViewController {

    private lazy var scene = Self.makeScene()

    private static func makeScene() -> GameScene {
        GameScene(size: CGSize(width: 1366, height: 768)).then {
            $0.scaleMode = .aspectFill
        }
    }

    private var controllerInput: ControllerInput?
    private var lastMoveTime: TimeInterval = 0

    override func loadView() {
        view = SKView().then {
            $0.ignoresSiblingOrder = true
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        Theme.loadChosen()
        GameScene.hitButton = false
        (view as? SKView)?.presentScene(scene)
        GameScene.replaceScene = { [weak self] in
            guard let self else { return }
            scene = Self.makeScene()
            (view as? SKView)?.presentScene(scene)
            scene.viewDidResize()
        }

        controllerInput = ControllerInput(
            perform: { [weak self] action in
                if case .move(let direction) = action {
                    self?.move(direction, canFlap: false)
                } else {
                    self?.scene.perform(action)
                }
            },
            controllerLost: { [weak self] in self?.pauseGame() }
        )

        // Swiping on the remote. Clicks arrive through `pressesBegan`.
        let directions: [UISwipeGestureRecognizer.Direction] =
            [.up, .down, .left, .right]

        for direction in directions {
            let swipe = UISwipeGestureRecognizer(
                target: self,
                action: #selector(handleSwipe)
            )
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scene.viewDidResize()
    }

    func pauseGame() {
        scene.pauseGame()
    }

    @objc private func handleSwipe(_ swipe: UISwipeGestureRecognizer) {
        switch swipe.direction {
        case .up: scene.moveSelection(.up)
        case .down: scene.moveSelection(.down)
        case .left: scene.moveSelection(.left)
        default: scene.moveSelection(.right)
        }
    }

    override func pressesBegan(
        _ presses: Set<UIPress>,
        with event: UIPressesEvent?
    ) {
        let unhandled = presses.filter { !handle($0) }

        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    private func handle(_ press: UIPress) -> Bool {
        switch press.type {
        case .select:
            scene.primaryAction()

        case .playPause:
            scene.togglePause()

        case .menu:
            // Unhandled, this leaves the app, as tvOS expects.
            return scene.backAction()

        case .upArrow:
            move(.up)

        case .downArrow:
            move(.down)

        case .leftArrow:
            move(.left)

        case .rightArrow:
            move(.right)

        default:
            return false
        }

        return true
    }

    /// Clicking near the edge of the remote's touch surface sends an arrow
    /// press. During play that should still flap.
    private func move(_ direction: GameScene.Direction, canFlap: Bool = true) {
        // The system may send a press for a controller's stick too.
        let time = ProcessInfo.processInfo.systemUptime
        let isDuplicate = time - lastMoveTime < 0.05
        lastMoveTime = time

        guard !isDuplicate else {
            return
        }

        if !scene.moveSelection(direction), canFlap {
            scene.primaryAction()
        }
    }
}
