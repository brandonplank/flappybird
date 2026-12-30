#!/usr/bin/env python3
"""Copies the Chinese, Japanese and Korean characters that the game's texts use
from Fusion Pixel Font into PixelGlyphs.swift.

Run it after changing those texts in Localizable.xcstrings:

  1. Download "fusion-pixel-font-12px-proportional-bdf" and unzip it:
     https://github.com/TakWolf/fusion-pixel-font/releases
  2. scripts/make-pixel-glyphs.py path/to/the/unzipped/folder
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "Flappy Bird"
FONTS = {"ja": "ja", "ko": "ko", "zh-Hans": "zh_hans", "zh-Hant": "zh_hant"}

# Each character is drawn in this many rows, from the top. All are at most as
# wide.
ROWS = 12
TOP = 10


def used_characters(language):
    strings = json.loads((ROOT / "Localizable.xcstrings").read_text())["strings"]
    texts = (s["localizations"][language]["stringUnit"]["value"] for s in strings.values())
    # `PixelText` has the rest itself.
    return sorted({c for text in texts for c in text if ord(c) > 0x2000})


def read_font(path, wanted):
    glyphs = {}
    lines = iter(path.read_text().splitlines())

    for line in lines:
        key, _, value = line.partition(" ")
        if key == "ENCODING":
            code = int(value)
        elif key == "DWIDTH":
            advance = int(value.split()[0])
        elif key == "BBX":
            width, height, x, y = map(int, value.split())
        elif key == "BITMAP" and chr(code) in wanted:
            rows = [0] * ROWS
            for index in range(height):
                digits = next(lines)
                bits = int(digits, 16) >> (len(digits) * 4 - width)
                rows[TOP - (y + height) + index] = bits << (ROWS - width - x)
            glyphs[chr(code)] = f"{advance:x}" + "".join(f"{row:03x}" for row in rows)

    return glyphs


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)

    tables = []

    for language, name in FONTS.items():
        wanted = used_characters(language)
        path = Path(sys.argv[1]) / f"fusion-pixel-12px-proportional-{name}.bdf"
        glyphs = read_font(path, set(wanted))
        missing = [c for c in wanted if c not in glyphs]
        if missing:
            sys.exit(f"{language}: the font has no {''.join(missing)}")

        rows = "\n".join(f"            {c}{glyphs[c]}" for c in wanted)
        tables.append(f'        "{language}": """\n{rows}\n            """')
        print(f"{language}: {len(wanted)} characters")

    (ROOT / "Support/PixelGlyphs.swift").write_text(
        """//
//  PixelGlyphs.swift
//  Flappy Bird
//
//  Made by scripts/make-pixel-glyphs.py. Don't edit it by hand.
//
//  The characters come from Fusion Pixel Font, Copyright (c) 2022, TakWolf
//  (https://takwolf.com), under the SIL Open Font License 1.1. See
//  fonts/FusionPixel-OFL.txt.
//

enum PixelGlyphs {
    /// By language, because some characters look different in each. A line has a
    /// character, its width, and three digits for each of its 12 rows. All the
    /// numbers are hexadecimal.
    static let tables: [String: String] = [
"""
        + ",\n".join(tables)
        + "\n    ]\n}\n"
    )


if __name__ == "__main__":
    main()
