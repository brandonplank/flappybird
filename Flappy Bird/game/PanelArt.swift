//
//  PanelArt.swift
//  Flappy Bird
//
//  Draws the scoreboard and the background of the menu panels. Both are the
//  same box, in different sizes.
//

import SpriteKit

enum PanelArt {

    /// Size of one drawn pixel, in units of the scene.
    static let pixelSize: CGFloat = 2

    private static var outline: PixelColor { Theme.color(.panelOutline) }
    private static var highlight: PixelColor { Theme.color(.panelHighlight) }
    private static var fill: PixelColor { Theme.color(.panelFill) }
    private static var shade: PixelColor { Theme.color(.panelShade) }
    private static var dent: PixelColor { Theme.color(.panelDent) }
    private static var text: PixelColor { Theme.color(.scoreboardText) }

    /// A corner, from the edge inward: `#` is the outline and `+` the trim,
    /// which is light at the top and dark at the bottom. The last row and
    /// column go on until the opposite corner.
    private static let corner = [
        "....#",
        "..##+",
        ".#++-",
        ".#---",
        "#+---",
        "#----"
    ].map(Array.init)

    /// How dark the shadow is, from the lowest row up and from the side inward.
    private static let shadow: [[UInt8]] = [
        [0x05, 0x0A, 0x10, 0x16, 0x1A, 0x1D, 0x1F, 0x20],
        [0x0A, 0x12, 0x1A, 0x20, 0x25, 0x28, 0x29],
        [0x10, 0x1A, 0x22, 0x29],
        [0x16, 0x20],
        [0x1A],
        [0x1D]
    ]

    /// How far the shadow sticks out at the bottom.
    private static let shadowHeight = 2

    // MARK: Panels

    /// The background of a panel. Its height is rounded up to whole pixels.
    static func makePanel(size: CGSize) -> SKSpriteNode {
        let image = box(
            width: Int((size.width / pixelSize).rounded(.up)),
            height: Int((size.height / pixelSize).rounded(.up))
        )

        return SKSpriteNode(texture: image.texture, size: image.size)
    }

    /// The drawn words are English. Other languages use `makeScoreboardLabels`.
    private static let hasDrawnWords = Localization.language == "en"

    /// Everything on the scoreboard that doesn't change.
    static func makeScoreboard() -> (texture: SKTexture, size: CGSize) {
        var image = box(width: 113, height: 59)

        image.drawDent(x: 13, y: 21, diameter: 22)

        if hasDrawnWords {
            image.write(medalText, x: 13, y: 9)
            image.write(scoreText, x: 80, y: 9)
            image.write(bestText, x: 85, y: 30)
        }

        return (image.texture, image.size)
    }

    /// The words on the scoreboard, in the same places as the drawn ones.
    static func makeScoreboardLabels() -> [SKNode] {
        guard !hasDrawnWords else {
            return []
        }

        return [
            ("MEDAL", 0.5, CGPoint(x: -65, y: 35)),
            ("SCORE", 1, CGPoint(x: 91, y: 35)),
            ("BEST", 1, CGPoint(x: 91, y: -7))
        ].map { (text: String, anchorX: CGFloat, position: CGPoint) in
            PixelText.makeLabel([localized(text)]).then {
                $0.anchorPoint.x = anchorX
                $0.position = position
            }
        }
    }

    // Narrower than the letters of `PixelText`.
    private static let medalText = [
        "#...#.###.###...##..#..",
        "##.##.#...#..#.#..#.#..",
        "#.#.#.###.#..#.#..#.#..",
        "#...#.#...#..#.####.#..",
        "#...#.###.###..#..#.###"
    ]

    private static let scoreText = [
        ".###..##..##..###..###",
        "#....#...#..#.#..#.#..",
        ".##..#...#..#.#..#.###",
        "...#.#...#..#.###..#..",
        "###...##..##..#..#.###"
    ]

    private static let bestText = [
        "###..###..###.###",
        "#..#.#...#.....#.",
        "###..###..##...#.",
        "#..#.#......#..#.",
        "###..###.###...#."
    ]

    // MARK: Drawing

    private static func box(width: Int, height: Int) -> Canvas {
        var canvas = Canvas(width: width, height: height)
        let bodyHeight = height - shadowHeight
        let (outline, highlight, shade, fill) = (outline, highlight, shade, fill)

        for y in 0..<height {
            let fromBottom = bodyHeight - 1 - y
            let row = min(y, fromBottom, corner.count - 1)

            for x in 0..<width {
                let fromSide = min(x, width - 1 - x)
                let part = row < 0
                    ? "."
                    : corner[row][min(fromSide, corner[row].count - 1)]

                switch part {
                case "#":
                    canvas.set(x, y, outline)
                case "+":
                    canvas.set(x, y, y < fromBottom ? highlight : shade)
                case "-":
                    canvas.set(x, y, fill)
                default:
                    let shadowRow = height - 1 - y

                    if shadowRow < shadow.count {
                        let alphas = shadow[shadowRow]
                        canvas.setShadow(x, y, alphas[min(fromSide, alphas.count - 1)])
                    }
                }
            }
        }

        return canvas
    }

    private struct Canvas {
        let width: Int
        let height: Int
        private var rgba: [UInt8]

        init(width: Int, height: Int) {
            self.width = width
            self.height = height
            rgba = [UInt8](repeating: 0, count: width * height * 4)
        }

        var size: CGSize {
            CGSize(width: width, height: height) * pixelSize
        }

        var texture: SKTexture {
            SKTexture(
                data: Data(rgba),
                size: CGSize(width: width, height: height)
            ).then {
                $0.filteringMode = .nearest
            }
        }

        mutating func set(_ x: Int, _ y: Int, _ color: PixelColor) {
            write(x, y, color.red, color.green, color.blue, 0xFF)
        }

        mutating func setShadow(_ x: Int, _ y: Int, _ alpha: UInt8) {
            write(x, y, 0, 0, 0, alpha)
        }

        private mutating func write(
            _ x: Int, _ y: Int,
            _ red: UInt8, _ green: UInt8, _ blue: UInt8, _ alpha: UInt8
        ) {
            // Texture data starts at the bottom row.
            let offset = ((height - 1 - y) * width + x) * 4
            rgba[offset] = red
            rgba[offset + 1] = green
            rgba[offset + 2] = blue
            rgba[offset + 3] = alpha
        }

        /// Letters with a light edge below them.
        mutating func write(_ rows: [String], x: Int, y: Int) {
            for (offset, color) in [(1, highlight), (0, text)] {
                for (rowIndex, row) in rows.enumerated() {
                    for (column, cell) in row.enumerated() where cell == "#" {
                        set(x + column, y + rowIndex + offset, color)
                    }
                }
            }
        }

        /// The round place for the medal, with a light edge below it.
        mutating func drawDent(x: Int, y: Int, diameter: Int) {
            let center = Double(diameter - 1) / 2
            // A bit less than the real radius, for a rounder outline.
            let limit = pow(Double(diameter) / 2, 2) - 3

            for (offset, color) in [(1, highlight), (0, dent)] {
                for row in 0..<diameter {
                    for column in 0..<diameter
                    where pow(Double(row) - center, 2) + pow(Double(column) - center, 2) < limit {
                        set(x + column, y + row + offset, color)
                    }
                }
            }
        }
    }
}
