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

        guard let qrCode = QRCode(account: account)
        else {
            state = .failed
            return
        }
        state = .revealed(qrCode)
    }
}

private enum QRCodeState {
    case authenticating
    case revealed(QRCode)
    case failed
    case dismissed
}

private struct QRCode {
    let image: CGImage
    let url: URL
    let name: String?
    let issuer: String?

    init?(account: Account) {
        guard let url = account.otpAuthURL,
              let image = QRCodeGenerator.image(for: url),
              let cgImage = CIContext().createCGImage(image, from: image.extent)
        else {
            return nil
        }

        self.image = cgImage
        self.url = url
        self.name = account.name
        self.issuer = account.issuer
    }
}

private struct QRCodeContentView: View {
    let state: QRCodeState

    @State private var copyID: UUID?

    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        Group {
            switch state {
            case .authenticating:
                ProgressView()

            case .revealed(let qrCode):
                VStack(spacing: 24) {
                    VStack {
                        if let issuer = qrCode.issuer {
                            Text(issuer)
                                .font(.headline)
                        }

                        if let name = qrCode.name {
                            Text(name)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .privacySensitive()

                    Group {
                        if redactionReasons.contains(.privacy) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    Image(systemName: "qrcode")
                                        .font(.system(size: 64))
                                        .foregroundStyle(.gray.opacity(0.3))
                                        .unredacted()
                                }
                        } else {
                            Image(decorative: qrCode.image, scale: 1)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .privacySensitive()
                        }
                    }
                    .padding(32)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: 360)

                    Button {
                        copyURI(qrCode.url)
                    } label: {
                        ZStack {
                            Label(.copyOTPURIButtonTitle, systemImage: "doc.on.doc")
                                .opacity(copyID == nil ? 1 : 0)
                                .accessibilityHidden(copyID != nil)

                            Label(.copiedButtonTitle, systemImage: "checkmark")
                                .opacity(copyID == nil ? 0 : 1)
                                .accessibilityHidden(copyID == nil)
                        }
                        .animation(.easeInOut(duration: 0.2), value: copyID)
                    }
                    .disabled(redactionReasons.contains(.privacy))
                    .buttonStyle(.borderless)
                    .task(id: copyID) {
                        guard copyID != nil else {
                            return
                        }

                        do {
                            try await Task.sleep(for: .seconds(1.5))
                            copyID = nil
                        } catch {
                            return
                        }
                    }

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

        copyID = UUID()

        UINotificationFeedbackGenerator()
            .notificationOccurred(.success)

        UIAccessibility.post(notification: .announcement, argument: String(localized: "CopiedButtonTitle"))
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

    QRCodeContentView(state: .revealed(QRCode(account: account)!))
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Redacted") {
    let account = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    QRCodeContentView(state: .revealed(QRCode(account: account)!))
        .redacted(reason: .privacy)
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
}
