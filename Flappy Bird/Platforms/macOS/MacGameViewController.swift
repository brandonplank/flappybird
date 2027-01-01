//
//  MacGameViewController.swift
//  Flappy Bird (macOS)
//

import AppKit
import SpriteKit

final class MacGameViewController: NSViewController {

    private static let sceneHeight: CGFloat = 768

    /// The scene is as wide as the widest screen needs, and `.aspectFill`
    /// crops its sides. A narrow window plays like an iPhone, and widening it
    /// shows more of the world.
    private lazy var scene = Self.makeScene()

    private static func makeScene() -> GameScene {
        let widestAspect = NSScreen.screens
            .map { $0.frame.width / $0.frame.height }
            .max() ?? 0

        let scene = GameScene(
            size: CGSize(
                width: (sceneHeight * max(widestAspect, 16 / 9)).rounded(.up),
                height: sceneHeight
            )
        )
        scene.scaleMode = .aspectFill
        return scene
    }

    private let skView = SKView(
        frame: NSRect(x: 0, y: 0, width: 432, height: 768)
    )

    private var controllerInput: ControllerInput?

    override func loadView() {
        skView.ignoresSiblingOrder = true
        view = skView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        Theme.loadChosen()
        GameScene.hitButton = false
        showScene()
        GameScene.replaceScene = { [weak self] in
            self?.scene = Self.makeScene()
            self?.showScene()
        }
        ReplayInbox.open = { [weak self] in self?.scene.importReplay(from: $0) }
    }

    private func showScene() {
        skView.presentScene(scene)
        controllerInput = scene.makeControllerInput()
        scene.viewDidResize()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(skView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        scene.viewDidResize()
    }

    func pauseGame() {
        scene.pauseGame()
    }
}
