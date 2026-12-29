//
//  ReplayControls.swift
//  Flappy Bird
//

import SpriteKit

/// The buttons shown while watching a replay.
final class ReplayControls: SKNode {

    static let restartButtonName = "replayRestart"
    static let pauseButtonName = "replayPause"
    static let speedButtonName = "replaySpeed"

    /// In the order the speed button goes through them, starting at normal.
    private static let speeds: [Double] = [1, 2, 4, 0.25, 0.5]

    private enum Layout {
        #if os(watchOS)
        static let smallScale: CGFloat = 5.5
        static let speedScale: CGFloat = 2.4
        static let spacing: CGFloat = 126
        #else
        static let smallScale: CGFloat = 2.7
        static let speedScale: CGFloat = 1.2
        static let spacing: CGFloat = 70
        #endif
    }

    private(set) var isReplayPaused = false
    private(set) var replaySpeed = 1.0

    private let restartButton = SKSpriteNode.pixelArt("smallrestart").then {
        $0.name = ReplayControls.restartButtonName
        $0.setScale(Layout.smallScale)
        $0.position.x = -Layout.spacing
    }

    private let pauseButton = SKSpriteNode.pixelArt("smallpause").then {
        $0.name = ReplayControls.pauseButtonName
        $0.setScale(Layout.smallScale)
        $0.position.x = Layout.spacing
    }

    private let speedButton = SKSpriteNode.pixelArt("button-blank").then {
        $0.name = ReplayControls.speedButtonName
        $0.setScale(Layout.speedScale)
    }

    private var speedLabel: SKSpriteNode?

    override init() {
        super.init()
        [restartButton, speedButton, pauseButton].forEach(addChild)
        showSpeed()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The first one is selected by default on a TV.
    var buttons: [SKNode] {
        [pauseButton, speedButton, restartButton]
    }

    func setPaused(_ isPaused: Bool) {
        isReplayPaused = isPaused
        pauseButton.texture = SKSpriteNode
            .pixelArt(isPaused ? "smallresume" : "smallpause").texture
    }

    func nextSpeed() {
        let index = Self.speeds.firstIndex(of: replaySpeed) ?? 0
        replaySpeed = Self.speeds[(index + 1) % Self.speeds.count]
        showSpeed()
    }

    private func showSpeed() {
        speedLabel?.removeFromParent()

        // "1X", "0.25X"
        let label = PixelText.makeLabel([String(format: "%gX", replaySpeed)])
        label.name = Self.speedButtonName
        label.anchorPoint.x = 0.5
        label.zPosition = 1

        speedButton.addChild(label)
        speedLabel = label
    }
}
