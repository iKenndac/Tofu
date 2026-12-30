import Foundation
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
    @State private var showingRequiresAuthDialog = false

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

    private func authenticateThenShowQRCode() {
        Task {
            do throws(DeviceAutheticationError) {
                try await DeviceAuthentication.authenticateOwner(with: Localizable.qRCodeAuthenticationReason)
                showingQRCode = true
            } catch {
                switch error {
                case .failed, .notAvailable: showingRequiresAuthDialog = true
                case .cancelled: break
                }
            }
        }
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
                    Button(action: authenticateThenShowQRCode, label: {
                        Label(.showQRCodeButtonTitle, systemImage: "qrcode")
                    })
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
        .alert(.authenticationFailedAlertTitle, isPresented: $showingRequiresAuthDialog, actions: {
            Button(role: .cancel, action: {}, label: { Text(.oKButtonTitle) })
        }, message: { Text(.authenticationFailedAlertMessageForQRCode) })
        .sheet(isPresented: $showingQRCode) {
            AccountQRCodeView(account: account)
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
