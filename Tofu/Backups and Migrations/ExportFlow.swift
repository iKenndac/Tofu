import Foundation
import SwiftUI
import Combine

extension ExportFlowStep {

    /// The intro screen, explaining what happened and the need to download the new app.
    static func intro(with accounts: [Account]) -> ExportFlowStep {
        return ExportFlowStep(id: .intro) {
            ExportIntroView(context: .init(accounts: accounts, passcodeDigitCount: 6, passcode: nil), completionHandler: $0)
        }
    }

    /// The screen to collect the passcode.
    static func collectPasscode(context: ExportFlowStep.Context) -> ExportFlowStep {
        return ExportFlowStep(id: .collectPasscode, view: {
            ExportPasscodeCollectionView(context: context, completionHandler: $0)
        })
    }

    /// The screen to confirm the passcode.
    static func confirmPasscode(context: ExportFlowStep.Context) -> ExportFlowStep {
        return ExportFlowStep(id: .confirmPasscode, view: {
            ExportPasscodeConfirmationView(context: context, completionHandler: $0)
        })
    }

    /// The screen to export the encrypted data.
    static func export(context: ExportFlowStep.Context) -> ExportFlowStep {
        return ExportFlowStep(id: .export, view: {
            ExportSaveFileView(context: context, completionHandler: $0)
        })
    }

    /// Signal for dismissing the flow.
    static var dismiss: ExportFlowStep {
        return ExportFlowStep(id: .dismiss, representsDismissal: true, view: { _ in EmptyView() })
    }
}


@available(iOS 16.0, *)
struct ExportFlowStep: FlowCoordinatorStep {

    static func == (lhs: ExportFlowStep, rhs: ExportFlowStep) -> Bool {
        return lhs.representsDismissal == rhs.representsDismissal && lhs.id == rhs.id
    }

    static func nextStep(from stepId: Id, performing action: Action, with context: Context) -> ExportFlowStep {
        switch (stepId, action) {
        case (.intro, .confirm): return .collectPasscode(context: context)
        case (.collectPasscode, .confirm): return .confirmPasscode(context: context)
        case (.confirmPasscode, .confirm): return .export(context: context)
        case (.export, _): return .dismiss
        case (.dismiss, _): return .dismiss
        case (_, .cancel): return .dismiss
        }
    }

    struct Context: Equatable, Hashable {
        let accounts: [Account]
        let passcodeDigitCount: Int
        let passcode: String?

        func withPasscode(_ passcode: String) -> Self {
            return Self(accounts: accounts, passcodeDigitCount: passcodeDigitCount, passcode: passcode)
        }
    }

    enum Id: String {
        case intro
        case collectPasscode
        case confirmPasscode
        case export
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
