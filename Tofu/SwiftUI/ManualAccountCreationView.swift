import Foundation
import SwiftUI

struct ManualAccountCreationView: View {

    private let newAccountHandler: @MainActor (Account) -> Void

    init(newAccountHandler: @escaping @MainActor (Account) -> Void) {
        self.newAccountHandler = newAccountHandler
    }

    @State private var name: String = ""
    @State private var issuer: String = ""
    @State private var secret: String = ""

    @State private var algorithm: Algorithm = .sha1
    @State private var isEightDigits: Bool = false
    @State private var isTimeBased: Bool = true
    @State private var timePeriod: Int? = nil
    @State private var nonTimePeriodCounter: Int? = nil

    @State private var formIsValid: Bool = false

    private let defaultPeriod: Int = 30
    private let defaultCounter: Int = 0

    @FocusState private var accountNameIsFocused
    @Environment(\.dismiss) private var dismissAction

    private func dismiss() {
        dismissAction()
    }

    private func confirm() {
        guard calculateFormIsValid() else { return }
        guard let secretData = Data(base32Encoded: sanitiseSecret(secret)) else { return }

        let password = Password()
        password.timeBased = isTimeBased
        password.algorithm = algorithm
        password.digits = isEightDigits ? 8 : 6
        password.secret = secretData

        if isTimeBased {
            password.period = (timePeriod ?? defaultPeriod)
        } else {
            password.counter = (nonTimePeriodCounter ?? defaultCounter)
        }

        let account = Account()
        account.issuer = issuer.isEmpty ? nil : issuer
        account.name = name.isEmpty ? nil : name
        account.password = password

        newAccountHandler(account)
        dismiss()
    }

    private func validateForm() {
        formIsValid = calculateFormIsValid()
    }

    private func sanitiseSecret(_ secret: String) -> String {
        return secret
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    private func calculateFormIsValid() -> Bool {
        // Can't have an invalid secret, but do allow whitespace in the field (that we strip out).
        let sanitisedSecret = sanitiseSecret(secret)

        if sanitisedSecret.isEmpty || Data(base32Encoded: sanitisedSecret) == nil {
            return false
        }

        // Can't have a zero time period.
        if isTimeBased, let timePeriod, timePeriod <= 0 {
            return false
        }

        // Can't have a negative counter.
        if !isTimeBased, let nonTimePeriodCounter, nonTimePeriodCounter < 0 {
            return false
        }

        return true
    }

    var body: some View {
        NavigationStack {
            List {
                Section(.displaySectionTitle) {
                    TextField(.accountNameFieldPrompt, text: $name, prompt: Text(.accountNameFieldPrompt))
                        .focused($accountNameIsFocused)
                    TextField(.issuerFieldPrompt, text: $issuer, prompt: Text(.issuerFieldPrompt))
                }
                Section(.detailsSectionTitle) {
                    TextField(.secretFieldPrompt, text: $secret, prompt: Text(.secretFieldPrompt))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Picker(.algorithmPickerPrompt, selection: $algorithm, content: {
                        ForEach(Algorithm.allCases) { algo in
                            Text(verbatim: algo.name)
                                .tag(algo)
                        }
                    })
                    Toggle(isOn: $isEightDigits) {
                        Text(.isEightDigitsSwitchLabel)
                    }
                    Toggle(isOn: $isTimeBased, label: {
                        Text(.isTimeBasedSwitchLabel)
                    })
                    if isTimeBased {
                        HStack {
                            Text(.timePeriodFieldPrompt)
                            TextField(.timePeriodFieldPrompt, value: $timePeriod, formatter: NumberFormatter(),
                                      prompt: Text("\(defaultPeriod)"))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numberPad)
                        }
                    } else {
                        HStack {
                            Text(.counterFieldPrompt)
                            TextField(.counterFieldPrompt, value: $nonTimePeriodCounter, formatter: NumberFormatter(),
                                      prompt: Text("\(defaultCounter)"))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numberPad)
                        }
                    }
                }
            }
            .navigationTitle(.manualAccountCreationTitle)
            .onChange(of: secret, perform: { _ in validateForm() })
            .onChange(of: timePeriod, perform: { _ in validateForm() })
            .onChange(of: nonTimePeriodCounter, perform: { _ in validateForm() })
            .onAppear(perform: { accountNameIsFocused = true })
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
                    .disabled(!formIsValid)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

#Preview {
    ManualAccountCreationView { account in
        print("Got account: \(account)")
    }
}
