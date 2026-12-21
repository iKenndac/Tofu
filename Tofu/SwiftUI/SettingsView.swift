import Foundation
import SwiftUI
import LocalAuthentication

enum SettingsTriggeredAction {
    case importBackup
    case createBackup
}

struct SettingsView: View {

    init(triggerAction: @escaping (SettingsTriggeredAction) -> Void) {
        self.triggerAction = triggerAction

        let info: [String: Any] = Bundle.main.infoDictionary ?? [:]
        marketingVersion = (info["CFBundleShortVersionString"] as? String ?? "?")
        buildNumber = (info["CFBundleVersion"] as? String ?? "?")
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var showingRequiresAuthDialog: Bool = false
    private let triggerAction: (SettingsTriggeredAction) -> Void
    private let marketingVersion: String
    private let buildNumber: String

    private func importBackup() {
        triggerAction(.importBackup)
    }

    private func createBackup() {
        let context = LAContext()
        var error: NSError? = nil

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            showingRequiresAuthDialog = true
            return
        }

        let reason = Localizable.createBackupAuthenticationReason
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason, reply: { success, _ in
            DispatchQueue.main.async {
                switch success {
                case true: triggerAction(.createBackup)
                case false: showingRequiresAuthDialog = true
                }
            }
        })
    }

    private func openGitHub() {
        openURL(URL(string: "https://github.com/iKenndac/Tofu")!)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .center, spacing: 10.0) {
                        Image(.appIconPreview)
                            .resizable()
                            .aspectRatio(1.0, contentMode: .fit)
                            .frame(width: 80.0)
                            .clipShape(.rect(cornerRadius: 80.0 / 4.5, style: .continuous))
                            .overlay(content: { RoundedRectangle(cornerRadius: 80.0 / 4.5)
                                .stroke(.quaternary, lineWidth: 0.5) })
                        VStack(spacing: 0.0) {
                            Text(.appName)
                                .font(.largeTitle.bold())
                            Text(.appVersionFormatter(formatValue: marketingVersion, formatValue: buildNumber))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6.0)
                }

                Section(content: {
                    Button(.createBackupButtonTitle, systemImage: "arrow.up.doc", action: createBackup)
                    Button(.importBackupButtonTitle, systemImage: "arrow.down.doc", action: importBackup)
                }, footer: {
                    Text(.backupSectionFooter)
                })

                Section(content: {
                    Button(.visitGitHubButtonTitle, systemImage: "safari", action: openGitHub)
                }, footer: {
                    Text(.visitGitHubFooter)
                })
            }
            .navigationTitle(.settingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .alert(.authenticationFailedAlertTitle, isPresented: $showingRequiresAuthDialog, actions: {
                Button(role: .cancel, action: {}, label: { Text(.oKButtonTitle) })
            }, message: { Text(.authenticationFailedAlertMessage) })
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .cancel, action: { dismiss() }, label: {
                        Label(.doneButtonTitle, systemImage: "checkmark")
                    })
                }
            }
        }
    }
}

#Preview {
    SettingsView(triggerAction: {
        print($0)
    })
}

