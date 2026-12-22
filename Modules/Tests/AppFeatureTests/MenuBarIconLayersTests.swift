import CoreGraphics
import Testing
@testable import AppFeature

struct MenuBarIconLayersTests {
    @Test("White lines go to the outline while the badge and its number keep their colors")
    func splitsBadgedGlyph() throws {
        let context = try makeContext()
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 2, y: 2, width: 20, height: 3))
        context.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 1)
        context.fill(CGRect(x: 12, y: 12, width: 9, height: 9))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 15, y: 15, width: 3, height: 3))
        let image = try #require(context.makeImage())
        let layers = try #require(MenuBarIconLayers(image))

        let outline = try Pixels(layers.outline)
        let accents = try Pixels(layers.accents)
        #expect(outline.at(5, 3) == [255, 255, 255, 255])
        #expect(accents.at(5, 3)[3] == 0)
        // Badge fill.
        #expect(outline.at(13, 13)[3] == 0)
        #expect(accents.at(13, 13)[2] == 255)
        // The white number inside the badge.
        #expect(outline.at(16, 16)[3] == 0)
        #expect(accents.at(16, 16) == [255, 255, 255, 255])
    }

    @Test("A neutral image is all outline")
    func neutralImage() throws {
        let context = try makeContext()
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 4, y: 4, width: 16, height: 16))
        let image = try #require(context.makeImage())
        let layers = try #require(MenuBarIconLayers(image))
        #expect(try Pixels(layers.outline).at(10, 10)[3] == 255)
        #expect(try Pixels(layers.accents).at(10, 10)[3] == 0)
    }

    @Test("Dark digits on a white pill are not flattened into a template")
    func contrastingNeutrals() throws {
        let context = try makeContext()
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 2, y: 4, width: 20, height: 16))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 8, y: 8, width: 8, height: 8))
        let image = try #require(context.makeImage())
        #expect(MenuBarIconLayers(image) == nil)
    }

    @Test("A white glyph inside a colored ring belongs to the outline")
    func glyphInsideRing() throws {
        let context = try makeContext()
        context.setStrokeColor(red: 0, green: 0.5, blue: 1, alpha: 1)
        context.stroke(CGRect(x: 1.5, y: 1.5, width: 21, height: 21), width: 1)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 6, y: 6, width: 12, height: 12))
        let image = try #require(context.makeImage())
        let layers = try #require(MenuBarIconLayers(image))
        #expect(try Pixels(layers.outline).at(12, 12)[3] == 255)
        #expect(try Pixels(layers.accents).at(12, 12)[3] == 0)
        #expect(try Pixels(layers.accents).at(1, 12)[3] == 255)
    }

    @Test("A colored icon is not split")
    func coloredImage() throws {
        let context = try makeContext()
        context.setFillColor(red: 0.1, green: 0.8, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 2, y: 2, width: 20, height: 20))
        let image = try #require(context.makeImage())
        #expect(MenuBarIconLayers(image) == nil)
    }
}

private func makeContext() throws -> CGContext {
    try #require(CGContext(
        data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
}

/// Pixels addressed from the bottom left, like the drawing commands above.
private struct Pixels {
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let context = try makeContext()
        context.draw(image, in: CGRect(x: 0, y: 0, width: 24, height: 24))
        let data = try #require(context.data)
        bytes = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 24 * 96))
    }

    func at(_ x: Int, _ y: Int) -> [UInt8] {
        let offset = (23 - y) * 96 + x * 4
        return Array(bytes[offset..<(offset + 4)])
    }
}
