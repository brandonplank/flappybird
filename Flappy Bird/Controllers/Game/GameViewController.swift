//
//  GameViewController.swift
//  Flappy Bird
//
//  Created by Thatcher Clough on 4/30/20.
//  Copyright © 2020 Brandon Plank & Thatcher Clough. All rights reserved.
//

import UIKit
import Foundation
import SpriteKit
import GameplayKit
import Network

class GameViewController: UIViewController {
    public static let shared = GameViewController()
    
    override var shouldAutorotate: Bool { false }
    override var prefersStatusBarHidden: Bool { true }
    override var canBecomeFirstResponder: Bool { true }
    var preferredFramesPerSecond: Int { 120 }
    
    // Wide enough to fill a landscape iPad or an unfolded iPhone Duo without
    // cropping the top and bottom. Narrower screens crop the sides.
    private static let sceneSize = CGSize(width: 1152, height: 768)

    lazy var scene = GameScene(fileNamed: "GameScene")?.then {
        $0.size = Self.sceneSize
        $0.scaleMode = .aspectFill
    }

    private var lastViewSize = CGSize.zero
    private var controllerInput: ControllerInput?
    
    override func loadView() {
        view = SKView().then {
            $0.ignoresSiblingOrder = true
            $0.showsFPS = false
            $0.showsNodeCount = false
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        GameScene.hitButton = false
        guard let scene = scene, let skView = self.view as? SKView else { return }
        skView.presentScene(scene)
        becomeFirstResponder()
        addAutopilotGesture(to: skView)
        controllerInput = scene.makeControllerInput()
        ReplayInbox.open = { [weak scene] in scene?.importReplay(from: $0) }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pauseGame),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
    }

    /// Holding three fingers switches the autopilot on and off.
    private func addAutopilotGesture(to view: UIView) {
        view.addGestureRecognizer(
            UILongPressGestureRecognizer(
                target: self,
                action: #selector(toggleAutopilot)
            ).then {
                $0.numberOfTouchesRequired = 3
                $0.minimumPressDuration = 0.8
                // Fingers drift while they are held down.
                $0.allowableMovement = 40
            }
        )
    }

    @objc private func toggleAutopilot(_ gesture: UIGestureRecognizer) {
        if gesture.state == .began {
            scene?.toggleAutopilot()
        }
    }

    @objc private func pauseGame() {
        scene?.pauseGame()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        scene?.viewDidResize()
    }

    /// The view changes size mid-game when an iPhone Duo is opened or closed,
    /// and in Split View. Pause, because the player just lost their bearings.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        guard view.bounds.size != lastViewSize else { return }

        let isFirstLayout = lastViewSize == .zero
        lastViewSize = view.bounds.size
        scene?.viewDidResize()

        if !isFirstLayout {
            pauseGame()
        }
    }
    
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var didHandleEvent = false
        for press in presses {
            guard let key = press.key else { continue }
            if #available(iOS 13.4, macCatalyst 13.4, *) {
                if key.keyCode == UIKeyboardHIDUsage.keyboardSpacebar { // Space
                    GameScene.shared.keyboardFlapp()
                    didHandleEvent = true
                }
            } else {
            }
        }
        
        if didHandleEvent == false {
            super.pressesBegan(presses, with: event)
        }
    }
}
