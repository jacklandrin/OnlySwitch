import AppKit
import Testing
@testable import DesktopPet

@MainActor
struct DesktopPetPictureTests {
    @Test func theBuiltInPetIsDrawnOnWhite() throws {
        let image = try #require(DesktopPetController.builtInPicture())
        #expect(image.width == 360 && image.height == 390)
        let bitmap = NSBitmapImageRep(cgImage: image)
        let corner = try #require(bitmap.colorAt(x: 1, y: 1)?.usingColorSpace(.sRGB)), body = try #require(bitmap.colorAt(x: 180, y: 195)?.usingColorSpace(.sRGB))
        #expect(corner.redComponent > 0.95 && corner.blueComponent > 0.95)
        #expect(body.redComponent < 0.8)
    }

    @Test func aHiddenPetHasNoPicture() async {
        #expect(await DesktopPetController(onActivate: {}).picture() == nil)
    }
}
