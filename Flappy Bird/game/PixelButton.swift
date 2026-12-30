//
//  PixelButton.swift
//  Flappy Bird
//

import SpriteKit

/// A blank button with an icon on it.
final class PixelButton: SKSpriteNode {

    /// The icons, named after their sprites. Each is as large as the button it
    /// goes on, so that it only has to be centered.
    enum Icon: String {
        // On the small square button.
        case close, confirm, dev, load, pause, resume, rewind, send, star, trash
        // On the wide one.
        case github, home, replays, restart, settings, share, stats
        // On the large one.
        case play, rank

        fileprivate var background: Background {
            switch self {
            case .close, .confirm, .dev, .load, .pause, .resume, .rewind, .send, .star, .trash:
                return .small
            case .github, .home, .replays, .restart, .settings, .share, .stats:
                return .wide
            case .play, .rank:
                return .large
            }
        }

        fileprivate var texture: SKTexture { .pixelArt("icon-\(rawValue)") }
    }

    enum Background: String {
        case small = "button-blank-small"
        case wide = "button-blank"
        case large = "button-blank-large"

        var texture: SKTexture { .pixelArt(rawValue) }
        var size: CGSize { texture.size() }
    }

    /// Only for icons on the same background.
    var icon: Icon {
        didSet { iconNode.texture = icon.texture }
    }

    private let iconNode: SKSpriteNode

    /// - Parameters:
    ///   - size: Stretches the button. Nil for the size of its sprite.
    ///   - tint: The color of an icon that is drawn in white. It also gets a
    ///     shadow, which the others have in their sprites.
    init(_ icon: Icon, size: CGSize? = nil, tint: SKColor? = nil) {
        let background = icon.background.texture
        let size = size ?? background.size()

        self.icon = icon
        iconNode = SKSpriteNode(texture: icon.texture, size: size)
        super.init(texture: background, color: .clear, size: size)

        iconNode.zPosition = 0.1
        addChild(iconNode)

        if let tint {
            iconNode.color = tint
            iconNode.colorBlendFactor = 1

            addChild(
                SKSpriteNode(texture: icon.texture, size: size).then {
                    $0.color = Self.shadowColor
                    $0.colorBlendFactor = 1
                    $0.position.y = -1
                    $0.zPosition = 0.05
                }
            )
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static let starOnColor = SKColor(red: 1, green: 181 / 255, blue: 0, alpha: 1)
    static let starOffColor = SKColor(white: 214 / 255, alpha: 1)
    private static let shadowColor = SKColor(white: 188 / 255, alpha: 1)

    /// A tap finds the icon, not the button below it.
    override var name: String? {
        didSet { children.forEach { $0.name = name } }
    }
}
