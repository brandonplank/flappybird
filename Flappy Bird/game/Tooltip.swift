//
//  Tooltip.swift
//  Flappy Bird
//

import SpriteKit

/// A speech bubble with a few lines of text, pointing up or down at something.
final class Tooltip: SKNode {

    private enum Layout {
        /// The size of one pixel of the artwork.
        static let pixel: CGFloat = 2
        static let padding: CGFloat = 10
        static let pointerHeight: CGFloat = 8
    }

    private static let outlineColor = SKColor(
        red: 0x52 / 255, green: 0x3A / 255, blue: 0x47 / 255, alpha: 1
    )
    private static let fillColor = SKColor(
        red: 0xFA / 255, green: 0xFA / 255, blue: 0xFA / 255, alpha: 1
    )

    /// Covers the bubble, for choosing it with a remote or keyboard.
    let touchBox: SKSpriteNode

    /// - Parameters:
    ///   - target: The point to point at.
    ///   - gap: How far from the target the bubble's pointer ends.
    ///   - area: Where the bubble has to fit. It goes below the target if it
    ///     can, and above it otherwise.
    init(text: String, target: CGPoint, gap: CGFloat, in area: CGRect, buttonName: String) {
        let label = PixelText.makeLabel(
            PixelText.wrap(text, width: area.width - Layout.padding * 2),
            style: .dark
        )
        let size = CGSize(
            width: area.width,
            height: label.size.height + Layout.padding * 2
        )
        let reach = gap + Layout.pointerHeight + size.height
        let isBelow = target.y - reach >= area.minY
        let direction: CGFloat = isBelow ? -1 : 1

        touchBox = SKSpriteNode(color: .clear, size: size)
        super.init()

        let center = CGPoint(
            x: area.midX,
            y: target.y + direction * (reach - size.height / 2)
        )

        addBubble(size: size, center: center)
        addPointer(
            tip: CGPoint(x: target.x, y: target.y + direction * gap),
            direction: direction
        )

        label.position = CGPoint(x: area.minX + Layout.padding, y: center.y)
        label.zPosition = 2
        addChild(label)

        touchBox.name = buttonName
        touchBox.position = center
        touchBox.zPosition = 3
        addChild(touchBox)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A box with its corner pixels missing, like the game's buttons.
    private func addBubble(size: CGSize, center: CGPoint) {
        let pixel = Layout.pixel

        for (inset, color) in [(0, Self.outlineColor), (pixel, Self.fillColor)] {
            let width = size.width - inset * 2
            let height = size.height - inset * 2

            addBox(color, CGSize(width: width - pixel * 2, height: height), at: center)
            addBox(color, CGSize(width: width, height: height - pixel * 2), at: center)
        }
    }

    /// A stepped triangle that joins onto the bubble.
    private func addPointer(tip: CGPoint, direction: CGFloat) {
        let pixel = Layout.pixel
        let steps = Int(Layout.pointerHeight / pixel)

        for step in 0...steps {
            let y = tip.y + direction * (CGFloat(step) + 0.5) * pixel
            let position = CGPoint(x: tip.x, y: y)
            let width = CGFloat(step * 2 + 1) * pixel

            // The last step only opens the bubble's outline.
            if step < steps {
                addBox(
                    Self.outlineColor,
                    CGSize(width: width, height: pixel),
                    at: position
                )
            }

            if step > 0 {
                addBox(
                    Self.fillColor,
                    CGSize(width: width - pixel * 2, height: pixel),
                    at: position,
                    zPosition: 1
                )
            }
        }
    }

    private func addBox(
        _ color: SKColor,
        _ size: CGSize,
        at position: CGPoint,
        zPosition: CGFloat = 0
    ) {
        addChild(
            SKSpriteNode(color: color, size: size).then {
                $0.position = position
                $0.zPosition = zPosition + (color == Self.fillColor ? 0.5 : 0)
            }
        )
    }
}
