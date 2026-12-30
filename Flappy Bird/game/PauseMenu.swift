//
//  PauseMenu.swift
//  Flappy Bird
//

import SpriteKit

/// The title and buttons shown while a round is paused. Its origin is the
/// center of the scene.
final class PauseMenu: SKNode {

    static let resumeButtonName = "resume"
    static let restartButtonName = "pauseRestart"
    static let homeButtonName = "pauseHome"
    static let settingsButtonName = "pauseSettings"

    /// Everything that can be chosen, starting with the default.
    let buttons: [SKNode]

    /// - Parameters:
    ///   - resumePosition: Where the play button is on the other menus.
    ///   - rowY: The height of the row of small buttons.
    init(
        resumePosition: CGPoint,
        resumeScale: CGFloat,
        rowY: CGFloat,
        buttonScale: CGFloat,
        spacing: CGFloat
    ) {
        func makeButton(
            _ icon: PixelButton.Icon,
            named name: String,
            at position: CGPoint,
            scale: CGFloat
        ) -> SKSpriteNode {
            #if os(watchOS)
            // All as large as the play button.
            let size: CGSize? = PixelButton.Background.large.size
            #else
            let size: CGSize? = nil
            #endif

            return PixelButton(icon, size: size).then {
                $0.name = name
                $0.position = position
                $0.setScale(scale)
            }
        }

        let resume = makeButton(
            .play,
            named: Self.resumeButtonName,
            at: resumePosition,
            scale: resumeScale
        )

        #if os(watchOS)
        // Two rows of two, to keep them large.
        let positions = [
            CGPoint(x: resumePosition.x, y: rowY),
            CGPoint(x: -resumePosition.x, y: rowY),
            CGPoint(x: -resumePosition.x, y: resumePosition.y)
        ]
        #else
        let positions = [-1, 0, 1].map { CGPoint(x: $0 * spacing, y: rowY) }
        #endif

        let others: [(PixelButton.Icon, String)] = [
            (.restart, Self.restartButtonName),
            (.home, Self.homeButtonName),
            (.settings, Self.settingsButtonName)
        ]

        buttons = [resume] + zip(others, positions).map {
            makeButton($0.0, named: $0.1, at: $1, scale: buttonScale)
        }

        super.init()

        // Where "Get Ready!" goes, below the score.
        let title = SKSpriteNode.pixelArt("paused")
        title.setScale(1.5)
        title.position.y = 125

        addChild(title)
        buttons.forEach(addChild)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
