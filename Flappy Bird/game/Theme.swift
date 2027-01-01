//
//  Theme.swift
//  Flappy Bird
//
//  Everything that the game looks and sounds like. The game's own look is a
//  theme too, in the `theme` folder, and anything that another theme leaves out
//  comes from there. THEMES.md describes the format.
//

import CoreText
import ImageIO
import SpriteKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// What `theme.json` has. Only the name is required.
struct ThemeManifest: Decodable {
    static let fileName = "theme.json"
    /// Higher in themes that need a newer version of the game.
    static let newestFormat = 1

    var format: Int?
    let name: String
    var author: String?
    var version: String?

    /// Whether to smooth the sprites, for art that isn't made of large pixels.
    var smooth: Bool?

    /// Colors are written as `#RRGGBB`.
    var colors: [String: String]?
    /// The colors of each part of a bird, by the name of the bird.
    var birds: [String: [String: String]]?
    /// Three wing positions, as rows of letters. See `BirdArt`.
    var birdShape: [[String]]?
    /// Rows of `#` and `.` for a character.
    var letters: [String: [String]]?

    // Paths of files, from the folder that the theme is in.
    var sprites: [String: String]?
    var sounds: [String: String]?
    var font: String?
}

/// The colors that aren't part of a picture. The names are those in `theme.json`.
enum ThemeColor: String, CaseIterable {
    // The panels and the scoreboard
    case panelOutline, panelHighlight, panelFill, panelShade, panelDent, scoreboardText
    // `PixelText`
    case text, textShadow, darkText, tagText, bannerText, bannerShadow
    // Tooltips, and whatever is chosen
    case bubbleOutline, bubbleFill
    // The small boxes on the leaderboard
    case tag, optionTag
    // Icons that are drawn in white
    case starOn, starOff, iconShadow
    // On top of the game
    case statusText, statusShadow, pauseOverlay, selection
}

enum ThemeSound: String, CaseIterable {
    case flap, point, hit, die, swoosh
}

/// Why a theme can't be used.
enum ThemeProblem: Error {
    case offline
    /// There's no theme at the address.
    case notFound
    /// For a newer version of the game.
    case tooNew
    /// What is wrong with it, in English, for whoever makes the theme.
    case broken(String)
}

final class Theme {

    /// Finds the file of a theme: a path in its manifest, and what it's for.
    typealias FileFinder = (_ path: String, _ key: String) -> URL?

    let id: String
    let manifest: ThemeManifest
    private let file: FileFinder

    init(id: String, manifest: ThemeManifest, file: @escaping FileFinder) {
        self.id = id
        self.manifest = manifest
        self.file = file
    }

    // MARK: The Chosen Theme

    static let classicID = "classic"
    private static let choiceKey = "theme"

    /// The game's own.
    static let classic: Theme = {
        let folder = Bundle.main.resourceURL!.appendingPathComponent("theme")

        do {
            let data = try Data(contentsOf: folder.appendingPathComponent(ThemeManifest.fileName))
            let manifest = try JSONDecoder().decode(ThemeManifest.self, from: data)
            return Theme(id: classicID, manifest: manifest) { path, _ in
                folder.appendingPathComponent(path)
            }
        } catch {
            fatalError("The theme in the app is broken: \(error)")
        }
    }()

    private(set) static var current = classic

    /// Starts with the theme that was chosen last, if it's still there.
    static func loadChosen() {
        if let id = UserDefaults.standard.string(forKey: choiceKey), id != classicID,
           let theme = ThemeStore.installedTheme(id) {
            use(theme)
        }
    }

    /// The scene has to be made again afterward. See `GameScene.replaceScene`.
    static func use(_ theme: Theme) {
        current.setFontRegistered(false)
        current = theme
        theme.setFontRegistered(true)
        PixelText.themeChanged()
        UserDefaults.standard.set(theme.id, forKey: choiceKey)

        #if os(macOS)
        // Only Macs let an app show any icon it likes.
        NSApp.applicationIconImage = theme.appIcon
        #endif
    }

    private var isClassic: Bool { id == Self.classicID }

    // MARK: Colors

    private lazy var colors: [ThemeColor: PixelColor] = {
        var colors = isClassic ? [:] : Self.classic.colors

        for (name, text) in manifest.colors ?? [:] {
            if let name = ThemeColor(rawValue: name), let color = PixelColor(hex: text) {
                colors[name] = color
            }
        }

        return colors
    }()

    static func color(_ name: ThemeColor) -> PixelColor {
        current.colors[name] ?? 0
    }

    // MARK: Birds

    private lazy var birds: [String: BirdColors] = {
        var birds = isClassic ? [:] : Self.classic.birds

        for (name, parts) in manifest.birds ?? [:] {
            birds[name] = BirdColors(parts.compactMapValues(PixelColor.init(hex:)), basedOn: birds[name])
        }

        return birds
    }()

    static func birdColors(_ name: String) -> BirdColors {
        current.colors(ofBird: name)
    }

    func colors(ofBird name: String) -> BirdColors {
        birds[name] ?? birds["yellow"] ?? BirdColors(body: 0xF8B733, beak: 0xFC3800)
    }

    private(set) lazy var birdShape: [[[Character]]] = {
        if let shape = manifest.birdShape, Self.problem(withShape: shape) == nil {
            return shape.map { $0.map(Array.init) }
        }

        return isClassic ? [] : Self.classic.birdShape
    }()

    /// Pictures of a bird, for themes that don't just color the shape.
    static func birdPictures(_ name: String) -> [SKTexture]? {
        let pictures = birdPictureKeys(name).compactMap { current.ownTexture($0, isSmooth: false) }
        return pictures.count == BirdArt.frameCount ? pictures : nil
    }

    private static func birdPictureKeys(_ name: String) -> [String] {
        (1...BirdArt.frameCount).map { "bird-\(name)-\($0)" }
    }

    // MARK: Letters

    private(set) lazy var letters: [Character: [String]] = {
        var letters = isClassic ? [:] : Self.classic.letters

        for (text, rows) in manifest.letters ?? [:] {
            if let character = text.first, Self.problem(withLetter: text, rows) == nil {
                letters[character] = rows
            }
        }

        return letters
    }()

    /// The font of the small texts on top of the game.
    static var fontName: String { current.ownFontName ?? "KongtextRegular" }

    private var fontFile: URL? { manifest.font.flatMap { file($0, "font") } }

    private lazy var ownFontName: String? = fontFile.flatMap(Self.fontName)

    private static func fontName(of file: URL) -> String? {
        let fonts = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor]
        return fonts?.first.flatMap {
            CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String
        }
    }

    private func setFontRegistered(_ isRegistered: Bool) {
        guard let fontFile else {
            return
        }

        if isRegistered {
            CTFontManagerRegisterFontsForURL(fontFile as CFURL, .process, nil)
        } else {
            CTFontManagerUnregisterFontsForURL(fontFile as CFURL, .process, nil)
        }
    }

    // MARK: Sprites

    private struct TextureKey: Hashable {
        let name: String
        let isSmooth: Bool
    }

    private var textures = [TextureKey: SKTexture]()

    /// - Parameter isSmooth: For sprites that scroll, or are drawn in odd sizes, where
    ///   the edges of pixels would flicker. The pixels stay sharp anyway.
    static func texture(_ name: String, isSmooth: Bool = false) -> SKTexture {
        current.ownTexture(name, isSmooth: isSmooth)
            ?? classic.ownTexture(name, isSmooth: isSmooth)
            ?? SKTexture()
    }

    private struct PipeKey: Hashable {
        let parts: PipeParts
        let isSmooth: Bool
    }

    private var pipeTextures = [PipeKey: SKTexture]()

    /// A whole pipe, with the head on top.
    static func pipeTexture(_ parts: PipeParts, isSmooth: Bool = false) -> SKTexture {
        var parts = parts

        // A theme with its own pipe doesn't want the old one from another theme.
        if parts == .legacy, !current.hasAny(of: .legacy), current.hasAny(of: .normal) {
            parts = .normal
        }

        let isArtSmooth = current.manifest.smooth == true
        let isSmooth = isSmooth || isArtSmooth
        let key = PipeKey(parts: parts, isSmooth: isSmooth)

        if let texture = current.pipeTextures[key] {
            return texture
        }

        guard let head = current.picture(parts.head),
              let body = current.picture(parts.body),
              let image = PipeArt.draw(head: head, body: body, isSmooth: isArtSmooth) else {
            return SKTexture()
        }

        let texture = makeTexture(
            isSmooth && !isArtSmooth ? enlarged(image, size: PipeArt.size) : image,
            size: PipeArt.size
        )
        texture.filteringMode = isSmooth ? .linear : .nearest
        current.pipeTextures[key] = texture
        return texture
    }

    /// From the classic theme if this one doesn't have it.
    func picture(_ name: String) -> CGImage? {
        ownPicture(name) ?? Self.classic.ownPicture(name)
    }

    /// Nil if the theme leaves it to the classic one.
    func ownPicture(_ name: String) -> CGImage? { try? image(name) }

    private func hasAny(of parts: PipeParts) -> Bool {
        [parts.head, parts.body].contains { manifest.sprites?[$0] != nil }
    }

    /// Nil if the theme leaves it to the classic one.
    private func ownTexture(_ name: String, isSmooth: Bool) -> SKTexture? {
        let isArtSmooth = manifest.smooth == true
        let isSmooth = isSmooth || isArtSmooth
        let key = TextureKey(name: name, isSmooth: isSmooth)

        if let texture = textures[key] {
            return texture
        }

        guard let image = try? image(name) else {
            return nil
        }

        let size = Self.size(of: name) ?? .zero
        let texture = Self.makeTexture(
            isSmooth && !isArtSmooth ? Self.enlarged(image, size: size) : image,
            size: size
        )
        texture.filteringMode = isSmooth ? .linear : .nearest
        textures[key] = texture
        return texture
    }

    #if os(watchOS)
    private static let sharpDetail: CGFloat = 2
    #else
    private static let sharpDetail: CGFloat = 4
    #endif

    /// Pixel art with larger pixels. Smoothing blends neighboring pixels, so this
    /// way it only reaches their edges, and the rest stays sharp.
    private static func enlarged(_ image: CGImage, size: CGSize) -> CGImage {
        let detail = (size.width * sharpDetail / CGFloat(image.width)).rounded(.down)

        guard detail > 1 else {
            return image
        }

        let width = image.width * Int(detail)
        let height = image.height * Int(detail)
        let colors = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colors,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// A texture as large as the classic one, however many pixels it has. Much of
    /// the game goes by the sizes of the sprites, and so do its scores.
    private static func makeTexture(_ image: CGImage, size: CGSize) -> SKTexture {
        guard CGFloat(image.width) != size.width, size.width > 0 else {
            return SKTexture(cgImage: image)
        }

        #if os(macOS)
        return SKTexture(image: NSImage(cgImage: image, size: size))
        #else
        return SKTexture(
            image: UIImage(
                cgImage: image,
                scale: CGFloat(image.width) / size.width,
                orientation: .up
            )
        )
        #endif
    }

    /// Nil if the manifest doesn't have it.
    private func image(_ name: String) throws -> CGImage? {
        guard let path = manifest.sprites?[name], let url = file(path, "sprite-" + name) else {
            return nil
        }

        let (source, size) = try Self.openImage(url, path: path)

        if !isClassic {
            try Self.checkSize(size, of: name, path: path)
        }

        guard let image = CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        ) else {
            throw ThemeProblem.broken("\(path) can't be read.")
        }

        return image
    }

    /// Reads the size without unpacking the picture, in case it's huge.
    private static func openImage(_ url: URL, path: String) throws -> (CGImageSource, CGSize) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) as String?,
              ["public.png", "public.jpeg"].contains(type),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw ThemeProblem.broken("\(path) isn't a PNG or JPEG picture.")
        }

        return (source, CGSize(width: width, height: height))
    }

    private static let birdNames = BirdChoice.names + ["kup", "super"]
    private static let birdSize = CGSize(width: 34, height: 24)
    private static let appIconName = "app-icon"
    private static let largestSide: CGFloat = 4096

    private static let sizes: [String: CGSize] = {
        var sizes = [String: CGSize]()

        for (name, path) in classic.manifest.sprites ?? [:] {
            sizes[name] = classic.file(path, name).flatMap { try? openImage($0, path: path).1 }
        }

        birdNames.flatMap(birdPictureKeys).forEach { sizes[$0] = birdSize }
        return sizes
    }()

    /// In units of the scene. Nil for names that the game doesn't know.
    private static func size(of name: String) -> CGSize? { sizes[name] }

    private static func checkSize(_ size: CGSize, of name: String, path: String) throws {
        if name == appIconName {
            guard size.width == size.height, size.width <= 1024 else {
                throw ThemeProblem.broken("\(path) has to be square, and at most 1024 pixels wide.")
            }
            return
        }

        if PipeParts.names.contains(name) {
            return try checkPipePart(size, path: path)
        }

        guard let wanted = self.size(of: name) else {
            return
        }

        guard size.width * wanted.height == size.height * wanted.width,
              size.width >= wanted.width,
              max(size.width, size.height) <= largestSide else {
            throw ThemeProblem.broken(
                "\(path) has \(Int(size.width)) x \(Int(size.height)) pixels. It needs " +
                    "\(Int(wanted.width)) x \(Int(wanted.height)), or a multiple of that."
            )
        }
    }

    /// Heads and bodies can have any height, as long as they fit on a pipe.
    private static func checkPipePart(_ size: CGSize, path: String) throws {
        let pipe = PipeArt.size
        let detail = size.width / pipe.width

        guard detail >= 1, detail == detail.rounded(),
              pipe.height * detail <= largestSide,
              size.height <= pipe.height * detail else {
            throw ThemeProblem.broken(
                "\(path) has \(Int(size.width)) x \(Int(size.height)) pixels. It needs to be " +
                    "\(Int(pipe.width)) wide and up to \(Int(pipe.height)) high, or up to " +
                    "\(Int(largestSide / pipe.height)) times that."
            )
        }
    }

    #if os(macOS)
    private var appIcon: NSImage? {
        (try? image(Self.appIconName)).map { NSImage(cgImage: $0, size: .zero) }
    }
    #endif

    // MARK: Sounds

    /// Nil if the theme leaves it to the classic one.
    static func soundFile(_ sound: ThemeSound) -> URL? {
        current.isClassic ? nil : current.soundFile(sound)
    }

    private func soundFile(_ sound: ThemeSound) -> URL? {
        manifest.sounds?[sound.rawValue].flatMap { file($0, "sound-" + sound.rawValue) }
    }

    /// For `SKAction`, which only plays files in the app.
    static func classicSoundName(_ sound: ThemeSound) -> String {
        "theme/" + (classic.manifest.sounds?[sound.rawValue] ?? "")
    }

    // MARK: Checking

    /// The files it has: what each is for, and its path. Leaves out what the game
    /// doesn't know, which may be for a newer version.
    static func files(of manifest: ThemeManifest) -> [String: String] {
        var files = [String: String]()

        for (name, path) in manifest.sprites ?? [:] where size(of: name) != nil || name == appIconName {
            files["sprite-" + name] = path
        }

        for sound in ThemeSound.allCases {
            files["sound-" + sound.rawValue] = manifest.sounds?[sound.rawValue]
        }

        files["font"] = manifest.font
        return files
    }

    /// Before it's used for the first time, so that whoever makes a theme gets to
    /// know what is wrong, and nothing goes missing in the game.
    func check() throws {
        try Self.check(manifest)

        for name in manifest.sprites.map({ Array($0.keys) }) ?? []
        where Self.size(of: name) != nil || name == Self.appIconName {
            _ = try image(name)
        }

        for sound in ThemeSound.allCases {
            if let url = soundFile(sound), !SoundPlayer.canPlay(url) {
                throw ThemeProblem.broken(
                    "\(manifest.sounds?[sound.rawValue] ?? "") isn't a sound of up to 10 seconds."
                )
            }
        }

        if let fontFile, Self.fontName(of: fontFile) == nil {
            throw ThemeProblem.broken("\(manifest.font ?? "") isn't a font.")
        }
    }

    /// Everything except for the files.
    static func check(_ manifest: ThemeManifest) throws {
        guard manifest.format ?? 1 <= ThemeManifest.newestFormat else {
            throw ThemeProblem.tooNew
        }

        let colors = (manifest.colors ?? [:]).map { ($0, $1) } +
            (manifest.birds ?? [:]).flatMap { bird in bird.value.map { ("\(bird.key) \($0)", $1) } }

        for (name, text) in colors where PixelColor(hex: text) == nil {
            throw ThemeProblem.broken("The color \(name) has to look like #FFCC00.")
        }

        let problem = manifest.birdShape.flatMap(problem(withShape:)) ??
            (manifest.letters ?? [:]).lazy.compactMap { problem(withLetter: $0, $1) }.first

        if let problem {
            throw ThemeProblem.broken(problem)
        }
    }

    private static func problem(withShape shape: [[String]]) -> String? {
        let width = shape.first?.first?.count ?? 0
        let isFine = shape.count == BirdArt.frameCount &&
            [17, 34].contains(width) &&
            shape.allSatisfy { $0.count * 17 == width * 12 && $0.allSatisfy { $0.count == width } }

        return isFine ? nil : "birdShape needs 3 pictures of 12 rows with 17 letters, or of 24 rows with 34."
    }

    private static func problem(withLetter text: String, _ rows: [String]) -> String? {
        let width = rows.first?.count ?? 0
        let isFine = text.count == 1 && rows.count == 5 && (1...8).contains(width) &&
            rows.allSatisfy { $0.count == width && $0.allSatisfy { "#.".contains($0) } }

        return isFine ? nil : "The letter \(text) needs 5 rows of the same length, with up to 8 of # and . in each."
    }
}

// MARK: - Colors

extension PixelColor {
    /// From `#RRGGBB`.
    init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"),
              hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else {
            return nil
        }

        self.init(integerLiteral: value)
    }

    var color: SKColor {
        SKColor(
            red: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: 1
        )
    }
}

extension SKColor {
    static func theme(_ name: ThemeColor) -> SKColor { Theme.color(name).color }
}

extension BirdColors {
    /// - Parameters:
    ///   - parts: Colors by the names of the properties. With a body, the shading
    ///     that isn't there is worked out from it.
    ///   - base: Has the parts that aren't there.
    init(_ parts: [String: PixelColor], basedOn base: BirdColors?) {
        let base = base ?? BirdColors(body: 0xF8B733, beak: 0xFC3800)

        if let body = parts["body"] {
            self.init(body: body, beak: parts["beak"] ?? base.beak, wing: parts["wing"] ?? base.wing)
            (outline, eye, eyeShade, pupil) = (base.outline, base.eye, base.eyeShade, base.pupil)
        } else {
            self = base
        }

        let properties: [String: WritableKeyPath<BirdColors, PixelColor>] = [
            "outline": \.outline, "highlight": \.highlight, "body": \.body, "face": \.face,
            "belly": \.belly, "throat": \.throat, "wing": \.wing, "wingShade": \.wingShade,
            "eye": \.eye, "eyeShade": \.eyeShade, "pupil": \.pupil, "beak": \.beak
        ]

        for (name, color) in parts {
            properties[name].map { self[keyPath: $0] = color }
        }
    }
}
