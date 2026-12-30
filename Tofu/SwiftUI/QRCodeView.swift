import CoreImage
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

struct QRCodeView: View {
    let account: Account

    @State private var state = QRCodeState.concealed

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    QRCodeContentView(state: state, name: account.name, issuer: account.issuer) {
                        generateCode()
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
                        Button(action: { dismiss() }, label: {
                            Label(.doneButtonTitle, systemImage: "checkmark")
                        })
                    }
                }
            }
        }
        .task { generateCode() }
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

    @MainActor private func generateCode() {
        guard let qrCode = QRCode(account: account) else {
            state = .failed
            return
        }
        state = .revealed(qrCode)
    }
}

private enum QRCodeState {
    case revealed(QRCode)
    case concealed
    case failed
}

private struct QRCode {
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
                if let issuer {
                    Text(issuer)
                        .font(.headline)
                }

                if let name {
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
                    guard case .concealed = state, !redactionReasons.contains(.privacy) else { return }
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

                        Label(.copiedEventTitle, systemImage: "checkmark")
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

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: Localizable.copiedEventTitle)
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
