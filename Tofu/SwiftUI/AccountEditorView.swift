import CoreImage
import Foundation
import LocalAuthentication
import SwiftUI

struct AccountEditorView: View {

    private let accountChangedHandler: @MainActor (Account) -> Void

    init(account: Account, changedHandler: @escaping @MainActor (Account) -> Void) {
        self.account = account
        self.accountChangedHandler = changedHandler
        _name = .init(initialValue: account.name ?? "")
        _issuer = .init(initialValue: account.issuer ?? "")
    }

    @State private var account: Account
    @State private var name: String
    @State private var issuer: String
    @State private var showingQRCode = false

    @Environment(\.dismiss) private var dismissAction

    private func dismiss() {
        dismissAction()
    }

    private func confirm() {
        account.issuer = issuer.isEmpty ? nil : issuer
        account.name = name.isEmpty ? nil : name
        accountChangedHandler(account)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            List {
                Section(.displaySectionTitle) {
                    TextField(.accountNameFieldPrompt, text: $name, prompt: Text(.accountNameFieldPrompt))
                    TextField(.issuerFieldPrompt, text: $issuer, prompt: Text(.issuerFieldPrompt))
                }

                Section(.detailsSectionTitle) {
                    Text(.algorithmPickerPrompt)
                        .badge(account.password.algorithm.name)

                    Text(.accountTypeTitle)
                        .badge(account.password.timeBased ? .accountTypeTOTPLabel : .accountTypeHOTPLabel)

                    if account.password.timeBased {
                        Text(.timePeriodFieldPrompt)
                            .badge(account.password.period)
                    } else {
                        Text(.counterFieldPrompt)
                            .badge(account.password.counter)
                    }
                }

                Section {
                    Button {
                        showingQRCode = true
                    } label: {
                        Label(.showQRCodeButtonTitle, systemImage: "qrcode")
                    }
                }
            }
            .navigationTitle(.accountEditorTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: dismiss, label: {
                        Label(.cancelButtonTitle, systemImage: "xmark")
                    })
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: confirm, label: {
                        Label(.addButtonTitle, systemImage: "checkmark")
                    })
                }
            }
        }
        .interactiveDismissDisabled()
        .sheet(isPresented: $showingQRCode) {
            AuthenticatedQRCodeView(account: account)
        }
    }
}

#Preview {
    let totpAccount = Account(url: URL(
        string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!)!

    let commit: (Account) -> Void = {
        print("Committing account \($0.issuer ?? "?") with counter \($0.password.counter)")
    }

    AccountEditorView(account: totpAccount, changedHandler: commit)
}

private struct AuthenticatedQRCodeView: View {
    private enum QRCodeState {
        case authenticating
        case revealed(CGImage)
        case failed
    }

    let account: Account

    @State private var state = QRCodeState.authenticating

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch state {
            case .authenticating:
                ProgressView()

            case .revealed(let image):
                QRCodeView(image: image, name: account.name, issuer: account.issuer)

            case .failed:
                Text(.showQRCodeFailedMessage)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            await authenticate()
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

        guard !Task.isCancelled else {
            return
        }

        guard let url = account.otpAuthURL,
              let image = QRCodeGenerator.image(for: url),
              let cgImage = CIContext().createCGImage(image, from: image.extent)
        else {
            state = .failed
            return
        }

        state = .revealed(cgImage)
    }
}
