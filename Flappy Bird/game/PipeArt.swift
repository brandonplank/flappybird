import CoreGraphics

/// The sprites that a pipe is put together from. Any head goes with any body.
struct PipeParts: Hashable {
    var head: String
    var body: String

    static let normal = PipeParts(head: "pipe-head", body: "pipe-body")

    /// In the style of the original game.
    static let legacy = PipeParts(head: "legacy-pipe-head", body: "legacy-pipe-body")

    /// For the last pipe of the endgame.
    static let boss = PipeParts(head: "brown-pipe-head", body: "brown-pipe-body")

    static let all = [normal, legacy, boss]

    static let names = Set(all.flatMap { [$0.head, $0.body] })
}

enum PipeArt {

    /// Of a whole pipe, in units of the scene. The collisions go by it, so it's the
    /// same for all pipes.
    static let size = CGSize(width: 30, height: 512)

    /// The head on top, and the body repeated below it, down to the end.
    static func draw(head: CGImage, body: CGImage, isSmooth: Bool) -> CGImage? {
        // The parts can come from different themes, one with more detail.
        let width = max(head.width, body.width)
        let height = Int(size.height * CGFloat(width) / size.width)

        // Keeps the colors as they are, if possible.
        let colors = head.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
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
            return nil
        }

        context.interpolationQuality = isSmooth ? .high : .none

        func scaledHeight(_ image: CGImage) -> CGFloat {
            CGFloat(image.height) * CGFloat(width) / CGFloat(image.width)
        }

        /// Ends on whole pixels, so there are no seams.
        func draw(_ image: CGImage, from top: CGFloat, to bottom: CGFloat) {
            let top = top.rounded()
            let bottom = bottom.rounded()

            context.draw(
                image,
                in: CGRect(
                    x: 0,
                    y: CGFloat(height) - bottom,
                    width: CGFloat(width),
                    height: bottom - top
                )
            )
        }

        let start = scaledHeight(head)
        let step = scaledHeight(body)
        draw(head, from: 0, to: start)

        for top in stride(from: start, to: CGFloat(height), by: step) {
            draw(body, from: top, to: top + step)
        }

        return context.makeImage()
    }
}
