import CoreImage.CIFilterBuiltins
import Extensions
import RemoteCore
import SwiftUI

struct RemotePairingQRCode: View {
    let invitation: RemotePairingInvitation
    @State private var image: CGImage?

    private var encoded: String? { try? invitation.encoded() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image {
                Image(image, scale: 1, label: Text("Pairing QR Code".localized()))
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 192, height: 192)
                    .padding(8)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
                Text(invitation.tailscale == nil ? "Local network only".localized() : "Local network + Tailscale".localized())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: encoded) {
            image = encoded.flatMap(Self.render)
        }
    }

    static func render(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // Four modules of white quiet zone remain white in both system appearances.
        let extent = output.extent.insetBy(dx: -4, dy: -4)
        let background = CIImage(color: CIColor.white).cropped(to: extent)
        let padded = output.composited(over: background).cropped(to: extent)
            .transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        return CIContext().createCGImage(padded, from: padded.extent)
    }
}
