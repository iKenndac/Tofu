import Foundation
import SwiftUI
import Combine

extension ImportFlowStep {

    /// The UI to collect the passcode for the encrypted data.
    static func collectPasscode(for archiveData: Data, of type: DataImportContext.DataType, existingAccounts: [Account]) -> ImportFlowStep {
        return ImportFlowStep(id: .collectPasscode) {
            ImportPasscodeEnteringView(context: .init(existingAccounts: existingAccounts, encryptedDataType: type,
                                                      encryptedImportAccounts: archiveData),
                                       completionHandler: $0)
        }
    }

    /// The UI to confirm what'll be imported.
    static func confirmImport(context: Context) -> ImportFlowStep {
        return ImportFlowStep(id: .confirmImport) {
            ImportConfirmationView(context: context, completionHandler: $0)
        }
    }

    /// Signal for dismissing the flow.
    static var dismiss: ImportFlowStep {
        return ImportFlowStep(id: .dismiss, representsDismissal: true, view: { _ in EmptyView() })
    }
}

struct ImportFlowStep: FlowCoordinatorStep {

    static func == (lhs: ImportFlowStep, rhs: ImportFlowStep) -> Bool {
        return lhs.representsDismissal == rhs.representsDismissal && lhs.id == rhs.id
    }

    static func nextStep(from stepId: Id, performing action: Action, with context: Context) -> ImportFlowStep {
        switch (stepId, action) {
        case (.collectPasscode, .confirm): return .confirmImport(context: context)
        case (.confirmImport, .confirm): return .dismiss
        case (.dismiss, _): return .dismiss
        case (_, .cancel): return .dismiss
        }
    }

    struct Context: Equatable, Hashable {
        init(existingAccounts: [Account], encryptedDataType: DataImportContext.DataType, encryptedImportAccounts: Data,
             decryptedImportAccounts: [Account]? = nil, accountsToImport: [Account]? = nil) {
            self.existingAccounts = existingAccounts
            self.encryptedDataType = encryptedDataType
            self.encryptedImportAccounts = encryptedImportAccounts
            self.decryptedImportAccounts = decryptedImportAccounts ?? []
            self.accountsToImport = accountsToImport ?? []
        }
        
        let existingAccounts: [Account]
        let passcodeDigitCount: Int = 6
        let encryptedDataType: DataImportContext.DataType
        let encryptedImportAccounts: Data
        let decryptedImportAccounts: [Account]
        let accountsToImport: [Account]

        func withDecryptedAccounts(_ accounts: [Account]) -> Self {
            return Self(existingAccounts: existingAccounts, encryptedDataType: encryptedDataType,
                        encryptedImportAccounts: encryptedImportAccounts, decryptedImportAccounts: accounts)
        }

        func withAccountsToImport(_ accounts: [Account]) -> Self {
            return Self(existingAccounts: existingAccounts, encryptedDataType: encryptedDataType,
                        encryptedImportAccounts: encryptedImportAccounts, decryptedImportAccounts: decryptedImportAccounts,
                        accountsToImport: accounts)
        }
    }

    enum Id: String {
        case collectPasscode
        case confirmImport
        case dismiss
    }

    enum Action {
        case cancel
        case confirm
    }

    init(id: Id, representsDismissal: Bool = false, view: @escaping (@escaping (Action, Context) -> Void) -> some View)  {
        self.id = id
        self.view = { AnyView(view($0)) }
        self.representsDismissal = representsDismissal
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(representsDismissal)
    }

    let id: Id
    let representsDismissal: Bool
    @ViewBuilder let view: (@escaping (Action, Context) -> Void) -> AnyView
}
