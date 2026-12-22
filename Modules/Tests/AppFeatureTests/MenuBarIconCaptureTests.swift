import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

struct MenuBarIconCaptureTests {
    private let bar = CGRect(x: -1920, y: 180, width: 1920, height: 30)
    private let icon = CGRect(x: -120, y: 182, width: 28, height: 26)

    @Test func sharedCaptureUsesOnlyTheVerifiedIntersection() {
        let group = icon.insetBy(dx: 1, dy: 0)
        let crop = MenuBarIconCapture.crop(icon: icon, group: group, bar: bar)
        #expect(crop == CGRect(x: 1801, y: 2, width: 26, height: 26))
    }

    @Test func refusesStaleOrUnboundedSharedCrops() {
        for invalid in [bar, CGRect.zero, icon.offsetBy(dx: 25, dy: 0), icon.offsetBy(dx: 0, dy: -10)] {
            #expect(MenuBarIconCapture.crop(icon: icon, group: invalid, bar: bar) == nil)
        }
        #expect(MenuBarIconCapture.crop(icon: bar, group: bar, bar: bar) == nil)
        #expect(MenuBarIconCapture.crop(icon: icon, group: icon, bar: bar.offsetBy(dx: 2000, dy: 0)) == nil)
    }

    @Test func independentWindowRequiresExactOwnerLayerAndGeometry() {
        typealias Source = MenuBarIconCapture.Source
        let valid = Source(id: 1, pid: 7, layer: 25, frame: icon)
        let moved = Source(id: 1, pid: 7, layer: 25, frame: icon.offsetBy(dx: -10000, dy: 0))
        let others = [
            Source(id: 2, pid: 7, layer: 25, frame: icon),
            Source(id: 1, pid: 8, layer: 25, frame: icon),
            Source(id: 1, pid: 7, layer: 24, frame: icon),
            Source(id: 1, pid: 7, layer: 25, frame: bar)
        ]
        #expect(Source.independent([valid], pid: 7, icon: icon, bound: nil) == valid)
        #expect(Source.independent([valid, others[0]], pid: 7, icon: icon, bound: nil) == nil)
        #expect(Source.independent([moved], pid: 7, icon: icon, bound: nil) == nil)
        #expect(Source.independent([moved], pid: 7, icon: icon, bound: 1) == moved)
        for other in others {
            #expect(Source.independent([other], pid: 7, icon: icon, bound: 1) == nil)
        }
    }

    @Test func rejectsUniformOrTransparentImages() throws {
        let context = try #require(CGContext(
            data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let blank = try #require(context.makeImage())
        #expect(!MenuBarIconCapture.hasDetail(blank))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        let solid = try #require(context.makeImage())
        #expect(!MenuBarIconCapture.hasDetail(solid))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 5, y: 5, width: 14, height: 14))
        let icon = try #require(context.makeImage())
        #expect(MenuBarIconCapture.hasDetail(icon))
    }

    @Test func distinguishesSmallColoredBadgeFromGrayscaleAndTransparency() throws {
        let context = try #require(CGContext(
            data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let transparent = try #require(context.makeImage())
        #expect(!MenuBarIconCapture.hasColor(transparent))

        context.setFillColor(gray: 0.3, alpha: 1)
        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
        context.setFillColor(gray: 0.9, alpha: 1)
        context.fillEllipse(in: CGRect(x: 6, y: 6, width: 12, height: 12))
        let grayscale = try #require(context.makeImage())
        #expect(!MenuBarIconCapture.hasColor(grayscale))

        context.setFillColor(red: 1, green: 0.1, blue: 0.2, alpha: 1)
        context.fillEllipse(in: CGRect(x: 16, y: 16, width: 6, height: 6))
        let colored = try #require(context.makeImage())
        #expect(MenuBarIconCapture.hasColor(colored))
    }

    @Test func badgeOnNeutralGlyphIsNotMostlyColored() throws {
        let context = try transparentContext()
        #expect(!MenuBarIconCapture.isMostlyColored(try #require(context.makeImage())))
        context.setFillColor(gray: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
        context.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 15, y: 15, width: 8, height: 8))
        let badged = try #require(context.makeImage())
        #expect(MenuBarIconCapture.hasColor(badged))
        #expect(!MenuBarIconCapture.isMostlyColored(badged))

        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
        #expect(MenuBarIconCapture.isMostlyColored(try #require(context.makeImage())))
    }

    @Test func badgeOutweighingThinOutlineIsNotMostlyColored() throws {
        let context = try transparentContext()
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: CGRect(x: 2, y: 2, width: 18, height: 18))
        context.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 12, y: 12, width: 11, height: 11))
        #expect(!MenuBarIconCapture.isMostlyColored(try #require(context.makeImage())))
    }

    @Test func detectsCapturedMenuBarBackground() throws {
        let context = try transparentContext()
        context.setFillColor(gray: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 4, y: 4, width: 16, height: 16))
        #expect(!MenuBarIconCapture.hasBackground(try #require(context.makeImage())))
        context.setFillColor(red: 0.13, green: 0.44, blue: 0.67, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        context.setFillColor(gray: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 4, y: 4, width: 16, height: 16))
        #expect(MenuBarIconCapture.hasBackground(try #require(context.makeImage())))
    }

    private func transparentContext() throws -> CGContext {
        try #require(CGContext(
            data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    @Test func emptyRequestsAreNoOps() async {
        let client = MenuBarIconCapture()
        let snapshots = await client.snapshot([])
        let refreshed = await client.refresh([])
        #expect(snapshots.isEmpty)
        #expect(refreshed.isEmpty)
        await client.reset()
    }
}
