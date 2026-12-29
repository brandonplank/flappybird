//
//  PixelText.swift
//  Flappy Bird
//
//  Draws text in the pixel lettering of the original settings panel, so that
//  labels don't need a sprite each.
//

import SpriteKit

enum PixelText {

    private typealias RGBA = (UInt8, UInt8, UInt8, UInt8)

    private static let textColor: RGBA = (0xFC, 0x78, 0x58, 0xFF)
    private static let shadowColor: RGBA = (0xEF, 0xEA, 0xA9, 0xFF)
    private static let darkColor: RGBA = (0x52, 0x3A, 0x47, 0xFF)

    enum Style {
        /// For the menu panels.
        case panel
        /// For light backgrounds.
        case dark
    }

    private static let glyphHeight = 5
    private static let lineHeight = 7
    private static let spaceWidth = 4

    /// Size of one font pixel, in the panel's units.
    private static let pixelSize: CGFloat = 2

    /// A left-aligned label. Characters without a glyph are left blank.
    static func makeLabel(_ lines: [String], style: Style = .panel) -> SKSpriteNode {
        var pixels = [(x: Int, y: Int)]()
        var width = 1

        for (lineIndex, line) in lines.enumerated() {
            var x = 0

            for character in line.uppercased() {
                let rows = glyphs[character] ?? []

                for (y, row) in rows.enumerated() {
                    for (column, cell) in row.enumerated() where cell == "#" {
                        pixels.append((x + column, lineIndex * lineHeight + y))
                    }
                }

                x += (rows.first?.count ?? spaceWidth) + 1
            }

            width = max(width, x - 1)
        }

        // One extra row for the shadow under the last line.
        let height = max(lines.count - 1, 0) * lineHeight + glyphHeight + 1
        var data = [UInt8](repeating: 0, count: width * height * 4)

        func fill(_ x: Int, _ y: Int, _ color: RGBA) {
            // Texture data starts at the bottom row.
            let offset = ((height - 1 - y) * width + x) * 4
            data[offset] = color.0
            data[offset + 1] = color.1
            data[offset + 2] = color.2
            data[offset + 3] = color.3
        }

        if style == .panel {
            pixels.forEach { fill($0.x, $0.y + 1, shadowColor) }
        }

        let color = style == .panel ? textColor : darkColor
        pixels.forEach { fill($0.x, $0.y, color) }

        let texture = SKTexture(
            data: Data(data),
            size: CGSize(width: width, height: height)
        )
        texture.filteringMode = .nearest

        return SKSpriteNode(
            texture: texture,
            size: CGSize(
                width: CGFloat(width) * pixelSize,
                height: CGFloat(height) * pixelSize
            )
        ).then {
            $0.anchorPoint = CGPoint(x: 0, y: 0.5)
        }
    }

    /// Splits text into lines that fit a width.
    static func wrap(_ text: String, width: CGFloat) -> [String] {
        var lines = [String]()

        for word in text.split(separator: " ") {
            if let last = lines.last, self.width(of: "\(last) \(word)") <= width {
                lines[lines.count - 1] = "\(last) \(word)"
            } else {
                lines.append(String(word))
            }
        }

        return lines
    }

    private static func width(of line: String) -> CGFloat {
        let pixels = line.uppercased().reduce(-1) {
            $0 + (glyphs[$1]?.first?.count ?? spaceWidth) + 1
        }

        return CGFloat(pixels) * pixelSize
    }

    private static let glyphs: [Character: [String]] = [
        "A": [".##.", "#..#", "####", "#..#", "#..#"],
        "B": ["###.", "#..#", "###.", "#..#", "###."],
        "C": [".##", "#..", "#..", "#..", ".##"],
        "D": ["###.", "#..#", "#..#", "#..#", "###."],
        "E": ["####", "#...", "###.", "#...", "####"],
        "F": ["####", "#...", "###.", "#...", "#..."],
        "G": [".##.", "#...", "#.##", "#..#", ".##."],
        "H": ["#..#", "#..#", "####", "#..#", "#..#"],
        "I": ["###", ".#.", ".#.", ".#.", "###"],
        "J": ["..##", "...#", "...#", "#..#", ".##."],
        "K": ["#..#", "#.#.", "##..", "#.#.", "#..#"],
        "L": ["#...", "#...", "#...", "#...", "####"],
        "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"],
        "N": ["#..#", "##.#", "#.##", "#..#", "#..#"],
        "O": [".##.", "#..#", "#..#", "#..#", ".##."],
        "P": [".##.", "#..#", "#..#", "###.", "#..."],
        "Q": [".##.", "#..#", "#..#", "#.#.", ".#.#"],
        "R": ["###.", "#..#", "###.", "#..#", "#..#"],
        "S": [".###", "#...", ".##.", "...#", "###."],
        "T": ["###", ".#.", ".#.", ".#.", ".#."],
        "U": ["#..#", "#..#", "#..#", "#..#", ".##."],
        "V": ["#...#", "#...#", "#...#", ".#.#.", "..#.."],
        "W": ["#...#", "#...#", "#.#.#", "#.#.#", ".#.#."],
        "X": ["#..#", "#..#", ".##.", "#..#", "#..#"],
        "Y": ["#.#", "#.#", ".#.", ".#.", ".#."],
        "Z": ["####", "...#", ".##.", "#...", "####"],
        "0": [".##.", "#..#", "#..#", "#..#", ".##."],
        "1": [".#.", "##.", ".#.", ".#.", "###"],
        "2": ["###.", "...#", ".##.", "#...", "####"],
        "3": ["###.", "...#", ".##.", "...#", "###."],
        "4": ["#..#", "#..#", "####", "...#", "...#"],
        "5": ["####", "#...", "###.", "...#", "###."],
        "6": [".##.", "#...", "###.", "#..#", ".##."],
        "7": ["####", "...#", "..#.", ".#..", ".#.."],
        "8": [".##.", "#..#", ".##.", "#..#", ".##."],
        "9": [".##.", "#..#", ".###", "...#", ".##."],
        "-": ["...", "...", "###", "...", "..."],
        ".": [".", ".", ".", ".", "#"],
        ":": [".", "#", ".", "#", "."],
        ",": ["..", "..", "..", ".#", "#."],
        "'": ["#", "#", ".", ".", "."],
        "/": ["..#", "..#", ".#.", "#..", "#.."],
        ">": ["#..", "##.", "###", "##.", "#.."],
        "?": ["###.", "...#", ".##.", "....", ".#.."]
    ]
}
