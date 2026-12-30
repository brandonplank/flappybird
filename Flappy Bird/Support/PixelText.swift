//
//  PixelText.swift
//  Flappy Bird
//
//  Draws text in the pixel lettering of the original settings panel, so that
//  labels don't need a sprite each.
//
//  Chinese, Japanese and Korean characters come from `PixelGlyphs`. They need
//  more detail to be readable, so their pixels are half the size.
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
        /// White, for small dark boxes.
        case tag
        /// White with a black shadow, on top of the game.
        case banner
    }

    /// Measures are in the small pixels of the detailed characters. A pixel of
    /// a letter is `letterScale` of them, and one of them is a unit of the scene.
    private static let letterScale = 2
    private static let bodyHeight = 10
    private static let lineHeight = 14
    /// Leaves room for accents, or some air between detailed characters.
    private static let tallLineHeight = 17
    private static let accentHeight = 6
    private static let spaceWidth = 8

    private struct Glyph {
        /// From the top left of a letter without its accent.
        var pixels = [(x: Int, y: Int)]()
        /// Includes the gap to the next character.
        var advance = 0
        var hasAccent = false
        var isDetailed = false
    }

    private static var glyphCache = [Character: Glyph]()

    /// Whether the status font, which only has Latin letters, can't show a text.
    static func needsPixelText(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value >= 0x370 }
    }

    /// A left-aligned label. Characters without a glyph are left blank.
    static func makeLabel(_ lines: [String], style: Style = .panel) -> SKSpriteNode {
        let lines = lines.map(glyphs)
        let lineHeight = lineHeight(of: lines)
        var pixels = [(x: Int, y: Int)]()
        var width = 1

        for (lineIndex, line) in lines.enumerated() {
            var x = 0

            for glyph in line {
                pixels += glyph.pixels.map { (x + $0.x, lineIndex * lineHeight + $0.y) }
                x += glyph.advance
            }

            width = max(width, self.width(of: line))
        }

        // The shadow is as thick as the strokes.
        let isDetailed = lines.joined().contains(where: \.isDetailed)
        let shadowOffset = isDetailed && style != .banner ? 1 : letterScale
        let sideShadow = style == .banner ? shadowOffset : 0

        // Accents and tails stick out, without moving the letters.
        let body = max(lines.count - 1, 0) * lineHeight + bodyHeight + letterScale
        let top = max(-(pixels.map(\.y).min() ?? 0), 0)
        let bottom = max((pixels.map(\.y).max() ?? 0) + 1 + shadowOffset - body, 0)
        let height = top + body + bottom
        let textureWidth = width + sideShadow
        var data = [UInt8](repeating: 0, count: textureWidth * height * 4)

        func fill(_ x: Int, _ y: Int, _ color: RGBA) {
            // Texture data starts at the bottom row.
            let offset = ((height - 1 - top - y) * textureWidth + x) * 4
            data[offset] = color.0
            data[offset + 1] = color.1
            data[offset + 2] = color.2
            data[offset + 3] = color.3
        }

        let colors: (text: RGBA, shadow: RGBA?)

        switch style {
        case .panel: colors = (textColor, shadowColor)
        case .dark: colors = (darkColor, nil)
        case .tag: colors = ((0xFF, 0xFF, 0xFF, 0xFF), nil)
        case .banner: colors = ((0xFF, 0xFF, 0xFF, 0xFF), (0, 0, 0, 0xFF))
        }

        if let shadow = colors.shadow {
            pixels.forEach { fill($0.x + sideShadow, $0.y + shadowOffset, shadow) }
        }

        pixels.forEach { fill($0.x, $0.y, colors.text) }

        let size = CGSize(width: textureWidth, height: height)
        let texture = SKTexture(data: Data(data), size: size)
        texture.filteringMode = .nearest

        return SKSpriteNode(texture: texture, size: size).then {
            $0.anchorPoint = CGPoint(
                x: 0,
                y: (CGFloat(bottom) + CGFloat(body) / 2) / CGFloat(height)
            )
        }
    }

    private static func lineHeight(of lines: [[Glyph]]) -> Int {
        lines.joined().contains { $0.hasAccent || $0.isDetailed }
            ? tallLineHeight
            : lineHeight
    }

    // MARK: Wrapping

    /// Splits text into lines that fit a width.
    static func wrap(_ text: String, width: CGFloat) -> [String] {
        var lines = [String]()

        for word in text.split(separator: " ") {
            for (index, part) in breakableParts(of: word).enumerated() {
                let joined = lines.last.map { $0 + (index == 0 ? " " : "") + part }

                if let joined, self.width(of: joined) <= width {
                    lines[lines.count - 1] = joined
                } else {
                    lines.append(part)
                }
            }
        }

        return lines
    }

    /// Chinese and Japanese have no spaces. Lines can end after any character,
    /// unless the next one is punctuation or belongs to the one before it.
    private static func breakableParts(of word: Substring) -> [String] {
        var parts = [String]()
        var previous: Character?

        for character in word {
            let canBreak = previous.map {
                (isIdeographic($0) || isIdeographic(character)) &&
                    !noBreakBefore.contains(character)
            } ?? true

            if canBreak {
                parts.append(String(character))
            } else {
                parts[parts.count - 1].append(character)
            }

            previous = character
        }

        return parts
    }

    private static let noBreakBefore = Set("、。，！？）ーっゃゅょッャュョァィゥェォ,.!?):")

    private static func isIdeographic(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0x3000...0x9FFF).contains($0.value) || $0.value >= 0xFF00 } ?? false
    }

    private static func width(of line: String) -> CGFloat {
        CGFloat(width(of: glyphs(line)))
    }

    /// Without the gap after the last character.
    private static func width(of line: [Glyph]) -> Int {
        let gap = line.last?.isDetailed == true ? 1 : letterScale
        return max(line.reduce(0) { $0 + $1.advance } - gap, 0)
    }

    // MARK: Glyphs

    private static func glyphs(_ line: String) -> [Glyph] {
        line.uppercased().map { character in
            if let glyph = glyphCache[character] {
                return glyph
            }

            let glyph = detailedGlyph(character) ?? letterGlyph(character)
            glyphCache[character] = glyph
            return glyph
        }
    }

    private static func letterGlyph(_ character: Character) -> Glyph {
        // Splits an accented letter into the letter and its accent.
        let scalars = String(character).decomposedStringWithCanonicalMapping.unicodeScalars
        let base = scalars.first.map(Character.init) ?? character

        guard let rows = letters[lookalikes[base] ?? base], let first = rows.first else {
            return Glyph(advance: spaceWidth + letterScale)
        }

        var glyph = Glyph(advance: (first.count + 1) * letterScale)

        func add(_ rows: [String], x: Int = 0, y: Int = 0) {
            for (row, cells) in rows.enumerated() {
                for (column, cell) in cells.enumerated() where cell == "#" {
                    for offset in 0..<letterScale * letterScale {
                        glyph.pixels.append((
                            (x + column) * letterScale + offset % letterScale,
                            (y + row) * letterScale + offset / letterScale
                        ))
                    }
                }
            }
        }

        add(rows)

        for scalar in scalars.dropFirst() {
            if let accent = accents[scalar] {
                add(accent[first.count > 3 ? 1 : 0], y: -3)
                glyph.hasAccent = true
            } else if scalar == cedilla {
                add([".#"], y: rows.count)
            }
        }

        return glyph
    }

    private static func detailedGlyph(_ character: Character) -> Glyph? {
        guard let digits = detailedCharacters[character],
              let advance = digits.first?.hexDigitValue else {
            return nil
        }

        var glyph = Glyph(advance: advance, isDetailed: true)

        for (index, digit) in digits.dropFirst().enumerated() {
            for bit in 0..<4 where (digit.hexDigitValue ?? 0) & (8 >> bit) != 0 {
                glyph.pixels.append((index % 3 * 4 + bit, index / 3))
            }
        }

        return glyph
    }

    /// Only for the language in use. Others don't have any.
    private static let detailedCharacters: [Character: Substring] = {
        let lines = PixelGlyphs.tables[Localization.language]?.split(separator: "\n") ?? []

        return Dictionary(uniqueKeysWithValues: lines.compactMap { line in
            line.first.map { ($0, line.dropFirst()) }
        })
    }()

    private static let letters: [Character: [String]] = [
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
        "_": ["...", "...", "...", "...", "###"],
        "+": ["...", ".#.", "###", ".#.", "..."],
        ".": [".", ".", ".", ".", "#"],
        ":": [".", "#", ".", "#", "."],
        ",": ["..", "..", "..", ".#", "#."],
        "'": ["#", "#", ".", ".", "."],
        "/": ["..#", "..#", ".#.", "#..", "#.."],
        ">": ["#..", "##.", "###", "##.", "#.."],
        "?": ["###.", "...#", ".##.", "....", ".#.."],
        "!": ["#", "#", "#", ".", "#"],
        "(": [".#", "#.", "#.", "#.", ".#"],
        ")": ["#.", ".#", ".#", ".#", "#."],

        // Russian. The missing letters look like English ones.
        "Б": ["####", "#...", "###.", "#..#", "###."],
        "Г": ["###", "#..", "#..", "#..", "#.."],
        "Д": [".###.", ".#.#.", ".#.#.", "#####", "#...#"],
        "Ж": ["#.#.#", ".###.", "..#..", ".###.", "#.#.#"],
        "З": ["###.", "...#", ".##.", "...#", "###."],
        "И": ["#..#", "#..#", "#.##", "##.#", "#..#"],
        "Л": ["..##", ".#.#", ".#.#", ".#.#", "#..#"],
        "П": ["####", "#..#", "#..#", "#..#", "#..#"],
        "У": ["#..#", "#..#", ".###", "...#", ".##."],
        "Ф": [".###.", "#.#.#", "#.#.#", ".###.", "..#.."],
        "Ц": ["#..#.", "#..#.", "#..#.", "#####", "....#"],
        "Ч": ["#..#", "#..#", ".###", "...#", "...#"],
        "Ш": ["#.#.#", "#.#.#", "#.#.#", "#.#.#", "#####"],
        "Щ": ["#.#.#.", "#.#.#.", "#.#.#.", "######", ".....#"],
        "Ъ": ["##...", ".#...", ".###.", ".#..#", ".###."],
        "Ы": ["#....#", "#....#", "###..#", "#..#.#", "###..#"],
        "Ь": ["#...", "#...", "###.", "#..#", "###."],
        "Э": ["###.", "...#", ".###", "...#", "###."],
        "Ю": ["#..#.", "#.#.#", "###.#", "#.#.#", "#..#."],
        "Я": [".###", "#..#", ".###", "#..#", "#..#"]
    ]

    private static let lookalikes: [Character: Character] = [
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H",
        "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X"
    ]

    /// Accents, for letters that are 3 and 4 pixels wide. They have two rows,
    /// with an empty one between them and the letter.
    private static let accents: [Unicode.Scalar: [[String]]] = [
        "\u{300}": [["#..", ".#."], [".#..", "..#."]],
        "\u{301}": [["..#", ".#."], ["..#.", ".#.."]],
        "\u{302}": [[".#.", "#.#"], [".##.", "#..#"]],
        "\u{303}": [["##.", ".##"], [".#.#", "#.#."]],
        "\u{306}": [["#.#", ".#."], ["#..#", ".##."]],
        "\u{308}": [["...", "#.#"], ["....", "#..#"]]
    ]

    private static let cedilla: Unicode.Scalar = "\u{327}"
}
