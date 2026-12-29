//
//  ScoreLabel.swift
//  Flappy Bird
//
//  A number made of the `score-0` to `score-9` sprites.
//

import SpriteKit

/// Centered on its position, with the digits standing on it.
final class ScoreLabel: SKNode {

    /// Between digits, in sprite pixels.
    private static let gap: CGFloat = 2

    var value = 0 {
        didSet {
            if value != oldValue {
                layOutDigits()
            }
        }
    }

    /// How large each pixel of the sprites is drawn.
    private let pixelSize: CGFloat
    private let textures: [SKTexture]
    private var digits = [SKSpriteNode]()

    /// Smoothing is for digits drawn smaller than the sprites, where thin
    /// lines would otherwise go missing.
    init(pixelSize: CGFloat, isSmooth: Bool = false) {
        self.pixelSize = pixelSize
        textures = (0...9).map {
            Assets.shared.sprites.textureNamed("score-\($0)").then {
                $0.filteringMode = isSmooth ? .linear : .nearest
            }
        }
        super.init()
        layOutDigits()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func layOutDigits() {
        let textures = String(max(value, 0)).compactMap(\.wholeNumberValue).map {
            self.textures[$0]
        }

        while digits.count < textures.count {
            let digit = SKSpriteNode()
            digit.anchorPoint = .zero
            digits.append(digit)
            addChild(digit)
        }

        while digits.count > textures.count {
            digits.removeLast().removeFromParent()
        }

        let gap = Self.gap * pixelSize
        let widths = textures.map { $0.size().width * pixelSize }
        var x = -(widths.reduce(0, +) + gap * CGFloat(widths.count - 1)) / 2

        for (index, digit) in digits.enumerated() {
            digit.texture = textures[index]
            digit.size = CGSize(
                width: widths[index],
                height: textures[index].size().height * pixelSize
            )
            digit.position.x = x
            x += widths[index] + gap
        }
    }
}
