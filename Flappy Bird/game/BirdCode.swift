//
//  BirdCode.swift
//  Flappy Bird
//
//  Turns the colors of a bird into a short code, to send to a friend.
//

import Foundation

/// Five bits per letter, without the letters that look like others. First come the
/// version and which colors follow, then these colors, and a checksum against typos.
/// Colors that `BirdColors(body:beak:wing:)` works out the same way are left out, so
/// most codes have 20 letters. Codes are out there: if that changes, add a version.
enum BirdCode {

    private static let version = 1
    private static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// In the order of the bits. Only add to this with a new version.
    private static let optionalParts: [WritableKeyPath<BirdColors, PixelColor>] = [
        \.outline, \.highlight, \.face, \.belly, \.throat, \.wingShade, \.eye, \.eyeShade, \.pupil
    ]

    static func text(for colors: BirdColors) -> String {
        let usual = BirdColors(body: colors.body, beak: colors.beak, wing: colors.wing)
        var bits = [Bool]()

        func add(_ value: Int, count: Int) {
            bits += (0..<count).reversed().map { value >> $0 & 1 == 1 }
        }

        func add(_ color: PixelColor) {
            [color.red, color.green, color.blue].forEach { add(Int($0), count: 8) }
        }

        let changed = optionalParts.filter { colors[keyPath: $0] != usual[keyPath: $0] }

        add(version, count: 3)
        optionalParts.forEach { add(changed.contains($0) ? 1 : 0, count: 1) }
        [colors.body, colors.beak, colors.wing].forEach { add($0) }
        changed.forEach { add(colors[keyPath: $0]) }
        add(checksum(of: bits), count: 16)

        while bits.count % 5 != 0 {
            bits.append(false)
        }

        let text = stride(from: 0, to: bits.count, by: 5).map {
            letters[number(bits[$0..<$0 + 5])]
        }

        return stride(from: 0, to: text.count, by: 4)
            .map { String(text[$0..<min($0 + 4, text.count)]) }
            .joined(separator: "-")
    }

    /// Nil if it isn't a code, or has a typo.
    static func colors(from text: String) -> BirdColors? {
        var bits = [Bool]()

        for letter in text.uppercased() where letter.isLetter || letter.isNumber {
            // What people may have read instead.
            let letter: Character = letter == "O" ? "0" : "IL".contains(letter) ? "1" : letter

            guard let value = letters.firstIndex(of: letter), bits.count < 400 else {
                return nil
            }

            bits += (0..<5).reversed().map { value >> $0 & 1 == 1 }
        }

        let headSize = 3 + optionalParts.count

        guard bits.count >= headSize, number(bits[0..<3]) == version else {
            return nil
        }

        let changed = zip(optionalParts, bits[3..<headSize]).filter(\.1).map(\.0)
        let size = headSize + (3 + changed.count) * 24

        guard bits.count == (size + 16 + 4) / 5 * 5,
              number(bits[size..<size + 16]) == checksum(of: Array(bits[..<size])),
              !bits[(size + 16)...].contains(true) else {
            return nil
        }

        let found = stride(from: headSize, to: size, by: 24).map { start -> PixelColor in
            let parts = (0..<3).map { UInt8(number(bits[start + $0 * 8..<start + $0 * 8 + 8])) }
            return PixelColor(red: parts[0], green: parts[1], blue: parts[2])
        }

        var colors = BirdColors(body: found[0], beak: found[1], wing: found[2])
        zip(changed, found.dropFirst(3)).forEach { colors[keyPath: $0] = $1 }
        return colors
    }

    private static func number(_ bits: ArraySlice<Bool>) -> Int {
        bits.reduce(0) { $0 << 1 | ($1 ? 1 : 0) }
    }

    /// CRC-16, which finds every wrong letter.
    private static func checksum(of bits: [Bool]) -> Int {
        bits.reduce(0xFFFF) { sum, bit in
            let isOdd = (sum >> 15 & 1 == 1) != bit
            return (sum << 1 & 0xFFFF) ^ (isOdd ? 0x1021 : 0)
        }
    }
}
