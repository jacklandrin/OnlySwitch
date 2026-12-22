import CoreGraphics

/// Splits a capture so white or black lines can follow the panel's appearance
/// while badges keep their own colors.
struct MenuBarIconLayers {
    /// Neutral pixels, drawn as a template.
    let outline: CGImage
    /// Colored pixels and whatever they enclose, such as the number in a badge.
    let accents: CGImage

    /// Nil when the image already reads by its own colors.
    init?(_ image: CGImage) {
        guard !MenuBarIconCapture.isMostlyColored(image),
              let source = Self.context(width: image.width, height: image.height),
              let outline = Self.context(width: image.width, height: image.height) else { return nil }
        let width = image.width
        let height = image.height
        source.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        outline.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let sourceData = source.data, let outlineData = outline.data else { return nil }
        let accentPixels = sourceData.assumingMemoryBound(to: UInt8.self)
        let outlinePixels = outlineData.assumingMemoryBound(to: UInt8.self)

        guard !Self.hasContrast(accentPixels, count: height * source.bytesPerRow / 4) else { return nil }

        let enclosed = Self.enclosed(accentPixels, width: width, height: height, stride: source.bytesPerRow)
        for y in 0..<height {
            for x in 0..<width {
                let cleared = enclosed[y * width + x]
                    ? outlinePixels + y * outline.bytesPerRow + x * 4
                    : accentPixels + y * source.bytesPerRow + x * 4
                cleared.update(repeating: 0, count: 4)
            }
        }
        guard let outlineImage = outline.makeImage(), let accentImage = source.makeImage() else { return nil }
        self.outline = outlineImage
        accents = accentImage
    }

    /// Pixels that reach color in all four directions without crossing a transparent gap,
    /// so a glyph inside a colored ring still counts as an outline.
    private static func enclosed(
        _ pixels: UnsafeMutablePointer<UInt8>, width: Int, height: Int, stride: Int
    ) -> [Bool] {
        var sides = [Int](repeating: 0, count: width * height)
        func sweep(_ indices: some Sequence<(x: Int, y: Int)>) {
            var reached = false
            for (x, y) in indices {
                let pixel = pixels + y * stride + x * 4
                reached = isColored(pixel) || (reached && pixel[3] >= 32)
                if reached { sides[y * width + x] += 1 }
            }
        }
        for y in 0..<height {
            sweep((0..<width).lazy.map { (x: $0, y: y) })
            sweep((0..<width).reversed().lazy.map { (x: $0, y: y) })
        }
        for x in 0..<width {
            sweep((0..<height).lazy.map { (x: x, y: $0) })
            sweep((0..<height).reversed().lazy.map { (x: x, y: $0) })
        }
        return sides.map { $0 == 4 }
    }

    /// Both light and dark neutral areas, such as black digits on a white pill, would merge into
    /// one shape as a template.
    private static func hasContrast(_ pixels: UnsafeMutablePointer<UInt8>, count: Int) -> Bool {
        var neutral = 0
        var light = 0
        var dark = 0
        for index in 0..<count {
            let pixel = pixels + index * 4
            guard pixel[3] >= 128, !isColored(pixel) else { continue }
            neutral += 1
            let brightness = Int(pixel[1]) * 255 / Int(pixel[3])
            if brightness > 166 { light += 1 } else if brightness < 89 { dark += 1 }
        }
        return light * 10 >= neutral && dark * 10 >= neutral && neutral > 0
    }

    private static func isColored(_ pixel: UnsafeMutablePointer<UInt8>) -> Bool {
        let alpha = Int(pixel[3])
        // Fainter pixels are too quantized to tell their color.
        guard alpha >= 32 else { return false }
        let low = min(pixel[0], pixel[1], pixel[2])
        let high = max(pixel[0], pixel[1], pixel[2])
        return Int(high - low) * 255 >= 32 * alpha
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }
}
