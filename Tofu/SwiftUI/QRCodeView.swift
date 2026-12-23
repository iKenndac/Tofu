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
                    QRCodeContentView(state: state, name: account.name, issuer: account.issuer) {
                        state = .reauthenticating
                    }
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    .redacted(reason: scenePhase == .active ? [] : .privacy)
                    .disabled(scenePhase != .active)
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
        .task(id: state.requiresAuthentication) {
            guard state.requiresAuthentication else {
                return
            }
            await authenticate()
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                break

            case .inactive:
                if case .revealed = state {
                    state = .concealed
                }

            case .background:
                state = .concealed

            @unknown default:
                state = .concealed
            }
        }
    }

    @MainActor
    private func authenticate() async {
        do {
            let authenticated = try await Authentication.authenticate()

            guard !Task.isCancelled, state.requiresAuthentication else {
                return
            }

            guard authenticated else {
                cancelAuthentication()
                return
            }

        } catch let error as LAError {
            guard !Task.isCancelled, state.requiresAuthentication else {
                return
            }

            switch error.code {
            case .userCancel, .systemCancel, .appCancel:
                cancelAuthentication()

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
            guard !Task.isCancelled, state.requiresAuthentication else {
                return
            }

            state = .failed
            return
        }

        guard let qrCode = QRCode(account: account)
        else {
            state = .failed
            return
        }
        state = .revealed(qrCode)
    }

    private func cancelAuthentication() {
        if case .authenticating = state {
            dismiss()
        } else {
            state = .concealed
        }
    }
}

private enum QRCodeState {
    case authenticating
    case revealed(QRCode)
    case concealed
    case reauthenticating
    case failed

    var requiresAuthentication: Bool {
        switch self {
        case .authenticating, .reauthenticating: true
        case .revealed, .concealed, .failed: false
        }
    }
}

private struct QRCode {
    let image: CGImage
    let url: URL

    init?(account: Account) {
        guard let url = account.otpAuthURL,
              let image = QRCodeGenerator.image(for: url),
              let cgImage = CIContext().createCGImage(image, from: image.extent)
        else {
            return nil
        }

        self.image = cgImage
        self.url = url
    }
}

private struct QRCodeContentView: View {
    let state: QRCodeState
    let name: String?
    let issuer: String?
    let reveal: () -> Void

    @State private var copyID: UUID?

    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        VStack(spacing: 24) {
            VStack {
                if let issuer = issuer {
                    Text(issuer)
                        .font(.headline)
                }

                if let name = name {
                    Text(name)
                        .foregroundStyle(.secondary)
                }
            }

            qrCodeFrame
                .padding(32)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: 360)
                .contentShape(RoundedRectangle(cornerRadius: 16))
                .onTapGesture {
                    guard case .concealed = state,
                          !redactionReasons.contains(.privacy)
                    else {
                        return
                    }

                    reveal()
                }

            if case .revealed(let qrCode) = state {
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
                .onDisappear {
                    copyID = nil
                }
            } else {
                Button(action: reveal) {
                    if case .failed = state {
                        Label(.tryAgainButtonTitle, systemImage: "arrow.clockwise")
                    } else {
                        Label(.showQRCodeButtonTitle, systemImage: "lock.open")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(state.requiresAuthentication)
            }

            Text(.qRCodeWarningMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding()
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
                }
                .foregroundStyle(.secondary)
                .environment(\.colorScheme, .light)
            }

        case .authenticating, .reauthenticating, .concealed, .revealed:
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

#Preview("Authenticating") {
    QRCodeContentView(
        state: .authenticating,
        name: "alice@example.com",
        issuer: "Example",
        reveal: {}
    )
    .frame(maxHeight: .infinity)
    .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Failed") {
    QRCodeContentView(
        state: .failed,
        name: "alice@example.com",
        issuer: "Example",
        reveal: {}
    )
    .frame(maxHeight: .infinity)
    .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Revealed") {
    let account = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    QRCodeContentView(
        state: .revealed(QRCode(account: account)!),
        name: account.name,
        issuer: account.issuer,
        reveal: {}
    )
    .frame(maxHeight: .infinity)
    .background(Color(uiColor: .systemGroupedBackground))
}

#Preview("Concealed") {
    QRCodeContentView(
        state: .concealed,
        name: "alice@example.com",
        issuer: "Example",
        reveal: {}
    )
    .frame(maxHeight: .infinity)
    .background(Color(uiColor: .systemGroupedBackground))
}
