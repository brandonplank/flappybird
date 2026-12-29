//
//  PixelPanel.swift
//  Flappy Bird
//

import SpriteKit

/// A menu panel of any height, built from the settings panel's tiles.
class PixelPanel: SKNode {
    static let width: CGFloat = 230

    let panelHeight: CGFloat

    init(height: CGFloat) {
        panelHeight = height
        super.init()
        addBackground()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A fixed top and bottom, with the plain middle stretched between them.
    private func addBackground() {
        let top = SKSpriteNode.pixelArt("settings-panel-top")
        let middle = SKSpriteNode.pixelArt("settings-panel-middle")
        let bottom = SKSpriteNode.pixelArt("settings-panel-bottom")

        top.anchorPoint.y = 1
        top.position.y = panelHeight / 2

        bottom.anchorPoint.y = 0
        bottom.position.y = -panelHeight / 2

        middle.anchorPoint.y = 0
        middle.position.y = bottom.position.y + bottom.size.height
        middle.size = CGSize(
            width: Self.width,
            height: panelHeight - top.size.height - bottom.size.height
        )

        [top, middle, bottom].forEach(addChild)
    }

    /// The red arrow, pointing left or right.
    func makeArrow(
        at position: CGPoint,
        scale: CGFloat,
        pointsRight: Bool = false
    ) -> SKSpriteNode {
        SKSpriteNode.pixelArt("back-button").then {
            $0.size *= scale
            $0.xScale = pointsRight ? -1 : 1
            $0.position = position
            $0.zPosition = 1
        }
    }

    /// An invisible button, usually a little bigger than what it covers.
    func makeTouchBox(
        named name: String,
        at position: CGPoint,
        size: CGSize
    ) -> SKSpriteNode {
        SKSpriteNode(color: .clear, size: size).then {
            $0.name = name
            $0.position = position
            $0.zPosition = 2
        }
    }
}

extension SKSpriteNode {
    static func pixelArt(_ name: String) -> SKSpriteNode {
        SKSpriteNode(
            texture: Assets.shared.sprites.textureNamed(name).then {
                $0.filteringMode = .nearest
            }
        )
    }
}

extension CGSize {
    static func * (size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }

    static func *= (size: inout CGSize, scale: CGFloat) {
        size = size * scale
    }
}
