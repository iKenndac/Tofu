import CoreImage
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

struct QRCodeView: View {
    let account: Account

    @State private var state = QRCodeState.authenticating

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    if scenePhase == .active {
                        QRCodeContentView(state: state)
                            .frame(minHeight: geometry.size.height)
                    }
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
        }
        .task {
            await authenticate()
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                break

            case .inactive:
                if case .revealed = state {
                    state = .dismissed
                    dismiss()
                }

            case .background:
                state = .dismissed
                dismiss()

            @unknown default:
                state = .dismissed
                dismiss()
            }
        }
    }

    @MainActor
    private func authenticate() async {
        do {
            guard try await Authentication.authenticate() else {
                dismiss()
                return
            }
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel, .appCancel:
                dismiss()

            case .authenticationFailed,
                 .userFallback,
                 .passcodeNotSet,
                 .touchIDNotAvailable,
                 .touchIDNotEnrolled,
                 .touchIDLockout,
                 .invalidContext,
                 .notInteractive,
                 .companionNotAvailable:
                fallthrough
            @unknown default:
                state = .failed
            }
            return
        } catch {
            state = .failed
            return
        }

        guard !Task.isCancelled, case .authenticating = state
        else {
            return
        }

        guard let url = account.otpAuthURL,
              let image = QRCodeGenerator.image(for: url),
              let cgImage = CIContext().createCGImage(image, from: image.extent)
        else {
            state = .failed
            return
        }

        state = .revealed(image: cgImage, url: url, name: account.name, issuer: account.issuer)
    }
}

private enum QRCodeState {
    case authenticating
    case revealed(image: CGImage, url: URL, name: String?, issuer: String?)
    case failed
    case dismissed
}

private struct QRCodeContentView: View {
    let state: QRCodeState

    var body: some View {
        Group {
            switch state {
            case .authenticating:
                ProgressView()

            case .revealed(let image, let url, let name, let issuer):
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

                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(32)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: 360)
                        .privacySensitive()

                    Button {
                        copyURI(url)
                    } label: {
                        Label(.copyOTPURIButtonTitle, systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)

                    Text(.qRCodeWarningMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()

            case .failed:
                Text(.showQRCodeFailedMessage)
                    .foregroundStyle(.secondary)

            case .dismissed:
                EmptyView()
            }
        }
    }

    private func copyURI(_ url: URL) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: url.absoluteString]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(60)
            ]
        )
    }
}

#Preview("Authenticating") {
    QRCodeContentView(state: .authenticating)
}

#Preview("Failed") {
    QRCodeContentView(state: .failed)
}

#Preview("Revealed") {
    let account = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    let image = QRCodeGenerator.image(for: account.otpAuthURL!)!
    let cgImage = CIContext().createCGImage(image, from: image.extent)!

    QRCodeContentView(
        state: .revealed(
            image: cgImage,
            url: account.otpAuthURL!,
            name: account.name,
            issuer: account.issuer
        )
    )
}
