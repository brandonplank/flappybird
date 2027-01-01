//
//  ThemePreview.swift
//  Flappy Bird
//
//  A small picture of the game in any theme, for the list of themes.
//

import CoreGraphics
import Foundation

enum ThemePreview {

    /// In units of the scene.
    static let size = CGSize(width: 51, height: 34)

    /// The sprites in it. Nothing else is needed from a theme that isn't on the device.
    static let spriteNames: Set<String> = ["day-sky", "land", "pipe-head", "pipe-body", birdName]

    private static let bird = "yellow"
    private static let birdName = "bird-\(bird)-2"

    // In pixels of the classic sprites.
    private static let width = 120
    private static let height = 80
    private static let landHeight = 12
    private static let skyScale: CGFloat = 0.6
    /// Where the land starts, from the top of the sky.
    private static let horizon: CGFloat = 388

    private static let detail = 2

    static func draw(_ theme: Theme) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: width * detail,
            height: height * detail,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.scaleBy(x: CGFloat(detail), y: CGFloat(detail))

        /// From the top left. Images are drawn upright, or upside down.
        func draw(_ image: CGImage?, x: CGFloat, y: CGFloat, size: CGSize, isFlipped: Bool = false) {
            guard let image else {
                return
            }

            let isLarge = CGFloat(image.width) > size.width * CGFloat(detail)
            context.interpolationQuality = isLarge ? .high : .none
            context.saveGState()
            context.translateBy(x: x, y: CGFloat(height) - y - (isFlipped ? 0 : size.height))
            context.scaleBy(x: 1, y: isFlipped ? -1 : 1)
            context.draw(image, in: CGRect(origin: .zero, size: size))
            context.restoreGState()
        }

        let ground = CGFloat(height - landHeight)
        let sky = CGSize(width: 288 * skyScale, height: 512 * skyScale)
        draw(theme.picture("day-sky"), x: 0, y: ground - horizon * skyScale, size: sky)

        if let head = theme.picture("pipe-head"), let body = theme.picture("pipe-body"),
           let pipe = PipeArt.draw(head: head, body: body, isSmooth: false) {
            draw(pipe, x: 76, y: 42, size: PipeArt.size)
            // Its opening is at the bottom, so it starts far above the picture.
            draw(pipe, x: 76, y: 16 - PipeArt.size.height, size: PipeArt.size, isFlipped: true)
        }

        draw(theme.picture("land"), x: 0, y: ground, size: CGSize(width: 336, height: 112))
        draw(
            theme.ownPicture(birdName) ?? BirdArt.image(theme.colors(ofBird: bird), shape: theme.birdShape),
            x: 20,
            y: 20,
            size: CGSize(width: 34, height: 24)
        )

        return context.makeImage()
    }
}

extension BirdArt {
    /// With the wing in the middle.
    fileprivate static func image(_ colors: BirdColors, shape: [[[Character]]]) -> CGImage? {
        let (rgba, width, height) = pixels(frame: 1, colors: colors, shape: shape)
        let rowSize = width * 4
        // Textures start with the bottom row, and images with the top one.
        let rows = stride(from: rgba.count - rowSize, through: 0, by: -rowSize)
            .flatMap { rgba[$0..<$0 + rowSize] }

        return CGDataProvider(data: Data(rows) as CFData).flatMap {
            CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: rowSize,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: $0,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }
    }
}
