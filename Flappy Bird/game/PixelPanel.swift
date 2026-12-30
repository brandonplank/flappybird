//
//  PixelPanel.swift
//  Flappy Bird
//

import SpriteKit

/// A menu panel of any height.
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

    private func addBackground() {
        let background = PanelArt.makePanel(
            size: CGSize(width: Self.width, height: panelHeight)
        )

        // Aligned at the top, in case the height was rounded.
        background.anchorPoint.y = 1
        background.position.y = panelHeight / 2
        addChild(background)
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
        SKSpriteNode(texture: .pixelArt(name))
    }
}

extension SKTexture {
    static func pixelArt(_ name: String) -> SKTexture {
        Assets.shared.sprites.textureNamed(name).then {
            $0.filteringMode = .nearest
        }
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
