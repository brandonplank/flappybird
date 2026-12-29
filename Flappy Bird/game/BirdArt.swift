//
//  BirdArt.swift
//  Flappy Bird
//
//  Paints birds in any colors. They all share one drawing, and a bird is just
//  a list of colors to fill it with.
//

import SpriteKit

/// A color without transparency. Write one as `0xRRGGBB`.
struct PixelColor: Codable, Equatable, ExpressibleByIntegerLiteral {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(integerLiteral value: UInt32) {
        self.init(
            red: UInt8(truncatingIfNeeded: value >> 16),
            green: UInt8(truncatingIfNeeded: value >> 8),
            blue: UInt8(truncatingIfNeeded: value)
        )
    }

    /// Hue, saturation and brightness from 0 to 1. The hue wraps around.
    init(hue: Double, saturation: Double, brightness: Double) {
        func channel(_ offset: Double) -> UInt8 {
            let position = (offset + hue * 6).truncatingRemainder(dividingBy: 6)
            let amount = max(0, min(position, 4 - position, 1))
            let value = brightness * (1 - saturation * amount)
            return UInt8((min(max(value, 0), 1) * 255).rounded())
        }

        self.init(red: channel(5), green: channel(3), blue: channel(1))
    }

    /// Part of the way from this color to another: 0 is this, 1 is the other.
    func mixed(with other: PixelColor, _ amount: Double) -> PixelColor {
        func mix(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8((Double(a) + (Double(b) - Double(a)) * min(max(amount, 0), 1)).rounded())
        }

        return PixelColor(
            red: mix(red, other.red),
            green: mix(green, other.green),
            blue: mix(blue, other.blue)
        )
    }
}

/// The colors of each part of a bird.
struct BirdColors: Codable, Equatable {
    var outline: PixelColor = 0x533846
    /// The top of the head.
    var highlight: PixelColor
    var body: PixelColor
    /// The part of the body next to the eye and beak.
    var face: PixelColor
    var belly: PixelColor
    /// The front of the belly, below the face.
    var throat: PixelColor
    var wing: PixelColor = 0xFAFAFA
    var wingShade: PixelColor = 0xD7E6CC
    var eye: PixelColor = 0xFAFAFA
    var eyeShade: PixelColor = 0xD7E6CC
    var pupil: PixelColor = 0x533846
    var beak: PixelColor
}

extension BirdColors {
    /// Works out the shading from a few colors. Any part can be changed
    /// afterward.
    init(body: PixelColor, beak: PixelColor, wing: PixelColor = 0xFAFAFA) {
        let belly = body.mixed(with: 0x000000, 0.18)

        self.init(
            highlight: body.mixed(with: 0xFFFFFF, 0.3),
            body: body,
            face: body,
            belly: belly,
            throat: belly,
            wing: wing,
            wingShade: wing.mixed(with: body, 0.25),
            beak: beak
        )
    }

    static func random() -> BirdColors {
        let hue = Double.random(in: 0..<1)

        // Far enough around the color wheel to stand out from the body.
        let beakHue = hue + .random(in: 0.25...0.75)

        let body = PixelColor(
            hue: hue,
            saturation: .random(in: 0.45...0.9),
            brightness: .random(in: 0.75...1)
        )

        return BirdColors(
            body: body,
            beak: PixelColor(
                hue: beakHue,
                saturation: .random(in: 0.6...0.95),
                brightness: .random(in: 0.85...1)
            ),
            // Mostly white, with a hint of any color.
            wing: PixelColor(
                hue: .random(in: 0..<1),
                saturation: .random(in: 0...0.3),
                brightness: 0.98
            )
        )
    }
}

// MARK: - The Game's Birds

extension BirdColors {
    static let yellow = BirdColors(
        outline: 0x533846,
        highlight: 0xFAD78C,
        body: 0xF8B733,
        face: 0xF8B733,
        belly: 0xE0802C,
        throat: 0xE0802C,
        wing: 0xFAFAFA,
        wingShade: 0xFAD78C,
        eye: 0xFAFAFA,
        eyeShade: 0xD7E6CC,
        pupil: 0x533846,
        beak: 0xFC3800
    )

    static let red = BirdColors(
        outline: 0x533846,
        highlight: 0xFC730F,
        body: 0xFC3800,
        face: 0xFC3800,
        belly: 0xD32F00,
        throat: 0xD32F00,
        wing: 0xFAFAFA,
        wingShade: 0xD7E6CC,
        eye: 0xFAFAFA,
        eyeShade: 0xD7E6CC,
        pupil: 0x533846,
        beak: 0xF8B733
    )

    static let blue = BirdColors(
        outline: 0x533846,
        highlight: 0x54D1FF,
        body: 0x4BC1F8,
        face: 0x4BC1F8,
        belly: 0x40A4D2,
        throat: 0x40A4D2,
        wing: 0xFAFAFA,
        wingShade: 0xD7E6CC,
        eye: 0xFAFAFA,
        eyeShade: 0xD7E6CC,
        pupil: 0x533846,
        beak: 0xE46018
    )

    static let green = BirdColors(
        outline: 0x533846,
        highlight: 0x89D187,
        body: 0x50D34D,
        face: 0x50D34D,
        belly: 0x30BD41,
        throat: 0x30BD41,
        wing: 0xFAFAFA,
        wingShade: 0xD7E6CC,
        eye: 0xFAFAFA,
        eyeShade: 0xD7E6CC,
        pupil: 0x533846,
        beak: 0xF8B733
    )

    static let peach = BirdColors(
        outline: 0x533846,
        highlight: 0xEDC7AE,
        body: 0xE9B695,
        face: 0xE9B695,
        belly: 0xEE9E80,
        throat: 0xEE9E80,
        wing: 0xFAFAFA,
        wingShade: 0xEEE0D7,
        eye: 0xFAFAFA,
        eyeShade: 0xEEE0D7,
        pupil: 0x533846,
        beak: 0xEFA3B1
    )

    static let purple = BirdColors(
        outline: 0x533846,
        highlight: 0xBA54FF,
        body: 0xB24BF8,
        face: 0xB24BF8,
        belly: 0x9740D2,
        throat: 0x9740D2,
        wing: 0xFAFAFA,
        wingShade: 0xD7E6CC,
        eye: 0xFAFAFA,
        eyeShade: 0xD7E6CC,
        pupil: 0x533846,
        beak: 0xF8B733
    )

    static let kup = BirdColors(
        outline: 0x533846,
        highlight: 0xE2E2E2,
        body: 0xE2E2E2,
        face: 0x5A5757,
        belly: 0xE2E2E2,
        throat: 0x5A5757,
        wing: 0xFAFAFA,
        wingShade: 0xC8C8C8,
        eye: 0xFAFAFA,
        eyeShade: 0xC8C8C8,
        pupil: 0x533846,
        beak: 0xEFA3B1
    )

    static let superBird = BirdColors(
        outline: 0x543100,
        highlight: 0xFFEAAE,
        body: 0xF6CD90,
        face: 0xF6CD90,
        belly: 0xC79D5D,
        throat: 0xC79D5D,
        wing: 0xFFFFD5,
        wingShade: 0xFFEAAE,
        eye: 0xFFFFD5,
        eyeShade: 0xFFF3B7,
        pupil: 0x543100,
        beak: 0x825A1E
    )

    /// The birds chosen by name. Replays store the names, so don't change them.
    private static let named = [
        "yellow": yellow,
        "red": red,
        "blue": blue,
        "green": green,
        "peach": peach,
        "purple": purple,
        "kup": kup
    ]

    init(named name: String) {
        self = Self.named[name] ?? .yellow
    }
}

// MARK: - Painting

enum BirdArt {

    static let frameCount = 3

    /// How many texture pixels wide each pixel of the drawing is.
    private static let pixelSize = 2

    /// The three wing positions of a flap. The letters are the parts in
    /// `color(for:in:)`.
    private static let frames = [
        [
            "......OOOOOO.....",
            "....OOHHHOEEO....",
            "...OHHBBOEEEEO...",
            ".OOOOBBFOeEEPEO..",
            "OWWWWOBFOeEEPEO..",
            "OWWWWWOFFOeEEEO..",
            "OwWWWwOFFFOOOOOO.",
            ".OwwwOBFFOKKKKKKO",
            "..OOOLMMOKOOOOOO.",
            "..OLLLMMMOKKKKKO.",
            "...OOMMMMMOOOOO..",
            ".....OOOOO......."
        ],
        [
            "......OOOOOO.....",
            "....OOHHHOEEO....",
            "...OHHBBOEEEEO...",
            "..OHBBBFOeEEPEO..",
            ".OBBBBBFOeEEPEO..",
            ".OOOOOBFFOeEEEO..",
            "OWWWWWOFFFOOOOOO.",
            "OwWWWwOFFOKKKKKKO",
            ".OOOOOMMOKOOOOOO.",
            "..OLLLMMMOKKKKKO.",
            "...OOMMMMMOOOOO..",
            ".....OOOOO......."
        ],
        [
            "......OOOOOO.....",
            "....OOHHHOEEO....",
            "...OHHBBOEEEEO...",
            "..OHBBBFOeEEPEO..",
            ".OBBBBBFOeEEPEO..",
            ".OBBBBBFFOeEEEO..",
            ".OOOOOBFFFOOOOOO.",
            "OwWWWwOFFOKKKKKKO",
            "OWWWWOMMOKOOOOOO.",
            "OWWwOLMMMOKKKKKO.",
            ".OOOOMMMMMOOOOO..",
            ".....OOOOO......."
        ]
    ]

    private static func color(for part: Character, in colors: BirdColors) -> PixelColor? {
        switch part {
        case "O": return colors.outline
        case "H": return colors.highlight
        case "B": return colors.body
        case "F": return colors.face
        case "L": return colors.belly
        case "M": return colors.throat
        case "W": return colors.wing
        case "w": return colors.wingShade
        case "E": return colors.eye
        case "e": return colors.eyeShade
        case "P": return colors.pupil
        case "K": return colors.beak
        default: return nil
        }
    }

    static func textures(_ colors: BirdColors) -> [SKTexture] {
        (0..<frameCount).map { frame in
            let image = pixels(frame: frame, colors: colors)

            return SKTexture(
                data: Data(image.rgba),
                size: CGSize(width: image.width, height: image.height)
            ).then {
                $0.filteringMode = .nearest
            }
        }
    }

    /// One frame as RGBA bytes, starting with the bottom row, as textures do.
    static func pixels(
        frame: Int,
        colors: BirdColors
    ) -> (rgba: [UInt8], width: Int, height: Int) {
        let rows = frames[frame]
        var rgba = [UInt8]()

        for row in rows.reversed() {
            var line = [UInt8]()

            for part in row {
                let pixel: [UInt8]

                if let color = color(for: part, in: colors) {
                    pixel = [color.red, color.green, color.blue, 0xFF]
                } else {
                    pixel = [0, 0, 0, 0]
                }

                for _ in 0..<pixelSize {
                    line += pixel
                }
            }

            for _ in 0..<pixelSize {
                rgba += line
            }
        }

        return (rgba, rows[0].count * pixelSize, rows.count * pixelSize)
    }
}
