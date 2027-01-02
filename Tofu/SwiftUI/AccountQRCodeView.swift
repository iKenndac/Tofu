import CoreImage
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

struct AccountQRCodeView: View {
    let account: Account

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.redactionReasons) private var redactionReasons
    @State private var showURICopiedOverlay: Bool = false
    @State private var dismissDidCopyOverlayTask: Task<Void, Never>? = nil
    @State private var state: QRCodeState

    init(account: Account) {
        self.account = account
        _state = .init(initialValue: .concealed)
    }

    init(account: Account, state: QRCodeState) {
        self.account = account
        _state = .init(initialValue: state)
    }

    @MainActor private func generateCode() {
        guard let qrCode = QRCode(account: account) else {
            state = .failed
            return
        }
        state = .revealed(qrCode)
    }

    private func copyURI(_ url: URL) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: url.absoluteString]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(60)
            ]
        )

        withAnimation(.snappy(duration: 0.2, extraBounce: 0.5)) { showURICopiedOverlay = true }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: Localizable.copiedEventTitle)

        dismissDidCopyOverlayTask?.cancel()
        dismissDidCopyOverlayTask = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            withAnimation { showURICopiedOverlay = false }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .center, spacing: 12.0) {
                        qrCodeFrame
                            .frame(maxWidth: 280.0)
                            .onTapGesture { generateCode() }

                        VStack(alignment: .center, spacing: 2.0) {
                            if let issuer = account.issuer, !issuer.isEmpty {
                                Text(issuer)
                                    .bold()
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                            }

                            if let name = account.name, !name.isEmpty {
                                Text(name)
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24.0)
                    .padding(.top, 24.0)
                    .padding(.bottom, 12.0)
                }

                Section(content: {
                    if case .revealed(let qrCode) = state {
                        Button(action: { copyURI(qrCode.url) } , label: {
                            Label(.copyOTPURIButtonTitle, systemImage: "doc.on.doc")
                        })
                        .disabled(redactionReasons.contains(.privacy))
                    } else {
                        Button(action: { generateCode() }) {
                            if case .failed = state {
                                Label(.tryAgainButtonTitle, systemImage: "arrow.clockwise")
                            } else {
                                Label(.showQRCodeButtonTitle, systemImage: "lock.open")
                            }
                        }
                    }
                }, footer: {
                    Text(.qRCodeWarningMessage)
                })
            }
            .navigationTitle(.qRCodeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: { dismiss() }, label: {
                        Label(.doneButtonTitle, systemImage: "checkmark")
                    })
                }
            }
            .overlay(alignment: .bottom) {
                if showURICopiedOverlay {
                    Text(.copiedEventTitle)
                        .padding(.horizontal, 20.0)
                        .padding(.vertical, 10.0)
                        .inClosure {
                            if #available(anyAppleOS 26.0, *) {
                                $0.glassEffect(.regular)
                            } else {
                                $0.background {
                                    RoundedRectangle(cornerRadius: 200.0, style: .continuous)
                                        .fill(.background)
                                }
                            }
                        }
                        .transition(.asymmetric(insertion: .push(from: .bottom), removal: .push(from: .top)))
                }
            }
        }
        .task { generateCode() }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active: break
            case .background: state = .concealed
            case .inactive:
                if case .revealed = state {
                    state = .concealed
                }
            @unknown default: state = .concealed
            }
        }
    }

    @ViewBuilder
    private var qrCodeFrame: some View {
        switch state {
        case .revealed(let qrCode) where !redactionReasons.contains(.privacy):
            Image(decorative: qrCode.image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .privacySensitive()

        case .failed:
            ZStack {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)

                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .accessibilityHidden(true)

                    Text(.showQRCodeFailedMessage)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .environment(\.colorScheme, .light)
            }

        case .concealed, .revealed:
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    Image(systemName: "qrcode")
                        .font(.system(size: 64))
                        .foregroundStyle(.gray.opacity(0.3))
                        .unredacted()
                }
                .accessibilityHidden(true)
        }
    }
}

enum QRCodeState {
    case revealed(QRCode)
    case concealed
    case failed
}

struct QRCode {
    let image: CGImage
    let url: URL

    init?(account: Account) {
        guard let url = account.otpAuthURL,
              let image = QRCodeScanning.qrCodeImage(for: url),
              let cgImage = CIContext().createCGImage(image, from: image.extent)
        else {
            return nil
        }

        self.image = cgImage
        self.url = url
    }
}

#Preview("Failed") {
    AccountQRCodeView(
        account: Account(name: "alice@example.com", issuer: "Example"),
        state: .failed
    )
    .frame(maxHeight: .infinity)
}

#Preview("Revealed") {
    let account = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    AccountQRCodeView(
        account: account,
        state: .revealed(QRCode(account: account)!)
    )
    .frame(maxHeight: .infinity)
}
