import SwiftUI

struct QRCodeView: View {
    let image: CGImage
    let name: String?
    let issuer: String?

    @Environment(\.dismiss) private var dismiss

    @Environment(\.scenePhase) private var scenePhase
    @State private var isRevealed = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack {
                        if let issuer {
                            Text(issuer)
                                .font(.headline)
                        }

                        if let name {
                            Text(name)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if scenePhase == .active && isRevealed {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(32)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                            .frame(maxWidth: 360)
                            .privacySensitive()
                    }

                    Text(.qRCodeWarningMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(.qRCodeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.doneButtonTitle) {
                        dismiss()
                    }
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            guard phase != .active else {
                return
            }

            isRevealed = false
            dismiss()
        }
    }
}

#Preview {
    let account = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    let image = QRCodeGenerator.image(for: account.otpAuthURL!)!
    let cgImage = CIContext().createCGImage(image, from: image.extent)!

    QRCodeView(image: cgImage, name: account.name, issuer: account.issuer)
}
