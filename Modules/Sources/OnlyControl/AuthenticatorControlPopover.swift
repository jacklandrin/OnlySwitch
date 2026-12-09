import Authenticator
import SwiftUI

public struct AuthenticatorControlPopover: View {
    let onCodeCopied: () -> Void

    public init(onCodeCopied: @escaping () -> Void) {
        self.onCodeCopied = onCodeCopied
    }

    public var body: some View {
        AuthenticatorPanelView(onCodeCopied: onCodeCopied)
        .frame(width: 360)
    }
}
