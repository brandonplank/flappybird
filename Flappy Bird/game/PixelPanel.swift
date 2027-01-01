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
        addBackground(height: height)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var background: SKNode?

    /// Replaces the background with a shorter one, for a page with fewer rows.
    func setVisibleHeight(_ height: CGFloat) {
        background?.removeFromParent()
        addBackground(height: height)
    }

    private func addBackground(height: CGFloat) {
        let background = PanelArt.makePanel(
            size: CGSize(width: Self.width, height: height)
        )
        self.background = background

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

    /// The name of the button nearest to a point, for small screens where the
    /// controls themselves are hard to hit.
    static func controlName(near point: CGPoint, in buttons: [SKNode]) -> String? {
        func distance(_ button: SKNode) -> CGFloat {
            hypot(
                max(abs(point.x - button.position.x) - button.frame.width / 2, 0),
                max(abs(point.y - button.position.y) - button.frame.height / 2, 0)
            )
        }

        return buttons
            .min { distance($0) < distance($1) }
            .flatMap { distance($0) < 15 ? $0.name : nil }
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
        Theme.texture(name)
    }
}

extension SKNode {
    /// The mark of a verified score, right of a point.
    func addVerifiedMark(at position: CGPoint) {
        addChild(
            SKSpriteNode(texture: .pixelArt("icon-confirm")).then {
                $0.setScale(1.5)
                $0.anchorPoint.x = 4 / 16
                $0.position = position
                $0.zPosition = 1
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
