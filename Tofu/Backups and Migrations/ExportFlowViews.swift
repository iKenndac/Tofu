import Foundation
import SwiftUI

// MARK: - First Screen: Intro

struct ExportIntroView: View {

    init(context: ExportFlowStep.Context, completionHandler: @escaping (ExportFlowStep.Action, ExportFlowStep.Context) -> Void) {
        self.context = context
        self.completionHandler = completionHandler
    }

    let context: ExportFlowStep.Context
    let completionHandler: (ExportFlowStep.Action, ExportFlowStep.Context) -> Void

    private func cancelExport() {
        completionHandler(.cancel, context)
    }

    private func startExport() {
        completionHandler(.confirm, context)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .center) {
                VStack(alignment: .center, spacing: 20.0) {
                    Text(.exportIntroTitle)
                            .font(.system(size: 38.0, weight: .bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.5)

                    Text(.exportIntroBody)
                        .font(.system(size: 15.0))
                        .multilineTextAlignment(.center)

                    if context.accounts.isEmpty {
                        Text(.exportIntroNoAccountsBody)
                            .font(.system(size: 15.0))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20.0)
                .padding(.top, 60.0)
                .padding(.bottom, 20.0)
                .frame(maxWidth: 450.0)
            }
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            BottomSafeAreaButtons(primaryButton: Button(action: startExport, label: {
                Text(.exportIntroContinueButtonTitle)
            }).disabled(context.accounts.isEmpty), secondaryButtons: [Button(action: cancelExport, label: {
                Text(.cancelButtonTitle)
            })])
        }
        .background(Color.systemBackground)
    }
}

// MARK: - Second Screen: Collecting Encryption Passcode

struct ExportPasscodeCollectionView: View {

    let context: ExportFlowStep.Context
    let completionHandler: (ExportFlowStep.Action, ExportFlowStep.Context) -> Void

    @State private var passcode: String = ""
    @State private var hasShownInsecurePasscodeWarning: Bool = false
    @State private var isShowingInsecurePasscodeWarning: Bool = false
    @State private var failedAttempts: Int = 0

    private struct Shake: GeometryEffect {
        var amount: CGFloat = 10.0
        var shakesPerUnit: CGFloat = 3.0
        var animatableData: Int

        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX:
                amount * sin(CGFloat(animatableData) * .pi * shakesPerUnit),
                y: 0))
        }
    }

    private func commitPasscode(_ passcode: String) {
        guard passcode.count == context.passcodeDigitCount else { return }

        let uniqueDigits = Set(passcode)
        if !hasShownInsecurePasscodeWarning && (uniqueDigits.count < 2 || passcode == "123456") {
            hasShownInsecurePasscodeWarning = true
            isShowingInsecurePasscodeWarning = true
            let impactHeavy = UIImpactFeedbackGenerator(style: .heavy)
            impactHeavy.impactOccurred()
            withAnimation(.default) { failedAttempts += 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: { self.passcode = "" })
            return
        }

        completionHandler(.confirm, context.withPasscode(passcode))
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .center) {
                VStack(alignment: .center, spacing: 20.0) {
                    Text(.exportEnterPasscodeTitle)
                            .font(.system(size: 38.0, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)

                    Text(.exportEnterPasscodeBody)
                        .font(.system(size: 15.0))
                        .multilineTextAlignment(.center)

                    PasscodeView(digitCount: context.passcodeDigitCount, passcode: $passcode)
                        .modifier(Shake(animatableData: failedAttempts))
                }
                .padding(.horizontal, 20.0)
                .padding(.top, 60.0)
                .padding(.bottom, 20.0)
                .frame(maxWidth: 450.0)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color.systemBackground)
        .onChange(of: passcode) { commitPasscode($0) }
        .onDisappear { passcode = "" }
        .alert(.exportInsecurePasscodeWarningTitle, isPresented: $isShowingInsecurePasscodeWarning, actions: {
            Button(role: .cancel, action: {}, label: { Text(.oKButtonTitle) })
        }, message: { Text(.exportInsecurePasscodeWarningBody) })
    }
}

// MARK: - Third Screen: Confirming Encryption Passcode

struct ExportPasscodeConfirmationView: View {

    let context: ExportFlowStep.Context
    let completionHandler: (ExportFlowStep.Action, ExportFlowStep.Context) -> Void

    @State private var passcode: String = ""
    @State private var failedAttempts: Int = 0

    private struct Shake: GeometryEffect {
        var amount: CGFloat = 10.0
        var shakesPerUnit: CGFloat = 3.0
        var animatableData: Int

        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX:
                amount * sin(CGFloat(animatableData) * .pi * shakesPerUnit),
                y: 0))
        }
    }

    private func commitPasscode(_ passcode: String) {
        guard passcode.count == context.passcodeDigitCount else { return }
        guard passcode == context.passcode else {
            let impactHeavy = UIImpactFeedbackGenerator(style: .heavy)
            impactHeavy.impactOccurred()
            withAnimation(.default) { failedAttempts += 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: { self.passcode = "" })
            return
        }

        completionHandler(.confirm, context)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .center) {
                VStack(alignment: .center, spacing: 20.0) {
                    Text(.exportConfirmPasscodeTitle)
                            .font(.system(size: 38.0, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)

                    Text(.exportEnterPasscodeBody)
                        .font(.system(size: 15.0))
                        .multilineTextAlignment(.center)

                    PasscodeView(digitCount: context.passcodeDigitCount, passcode: $passcode)
                        .modifier(Shake(animatableData: failedAttempts))

                    if failedAttempts > 0 {
                        Text(.exportPasscodesDifferentBody)
                            .font(.system(size: 15.0))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20.0)
                .padding(.top, 60.0)
                .padding(.bottom, 20.0)
                .frame(maxWidth: 450.0)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color.systemBackground)
        .onChange(of: passcode) { commitPasscode($0) }
        .onDisappear { passcode = "" }
    }
}

// MARK: - Fourth Screen: Exporting

struct ExportSaveFileView: View {

    let context: ExportFlowStep.Context
    let completionHandler: (ExportFlowStep.Action, ExportFlowStep.Context) -> Void

    @State private var didEncounterEncryptionFailure: Bool = false
    @State private var exportData: Data? = nil
    @State private var exportingDocumentUrl: URL? = nil
    @State private var didEncounterExportFailure: Bool = false

    private func completeExport() {
        completionHandler(.confirm, context)
    }

    private func cancelExport() {
        completionHandler(.cancel, context)
    }

    private func exportDocument() {
        guard let exportData else { return }
        do {
            let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH-mm"

            let formattedNow = formatter.string(from: .now)

            let fileName = Localizable.backupFileNameWithDateStamp(formatValue: formattedNow)
            let fileUrl = parent.appending(path: "\(fileName).tofubackup", directoryHint: .notDirectory)
            try exportData.write(to: fileUrl)
            exportingDocumentUrl = fileUrl
        } catch {
            didEncounterExportFailure = true
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .center) {
                VStack(alignment: .center, spacing: 20.0) {
                    Text(.exportReadyToSaveTitle)
                        .font(.system(size: 38.0, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)

                    Text(.exportReadyToSaveBody(pluralizationCount: context.accounts.count,
                                                formatValue: "\(context.accounts.count)"))
                        .font(.system(size: 15.0))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20.0)
                .padding(.top, 60.0)
                .padding(.bottom, 20.0)
                .frame(maxWidth: 450.0)
            }
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            BottomSafeAreaButtons(primaryButton: {
                Button(action: exportDocument, label: {
                    Text(.saveBackupButtonTitle(imageValue: Image(systemName: "arrow.up.doc"))) })
                .disabled(exportData == nil)
                .background(content: {
                    // This is an anchor for the UIKit-world UIDocumentInteractionController.
                    OpenDocumentController(presentationUrl: $exportingDocumentUrl, completionHandler: completeExport)
                })
            }(), secondaryButtons: [Button(action: cancelExport, label: {
                Text(.cancelButtonTitle)
            })])
        }
        .background(Color.systemBackground)
        .navigationBarBackButtonHidden()
        .alert(.exportEncryptionFailedTitle, isPresented: $didEncounterEncryptionFailure, actions: {
            Button(role: .cancel, action: {}, label: { Text(.oKButtonTitle) })
        }, message: { Text(.exportEncryptionFailedMessage) })
        .alert(.exportDocumentHandlingFailedTitle, isPresented: $didEncounterExportFailure, actions: {
            Button(role: .cancel, action: {}, label: { Text(.oKButtonTitle) })
        }, message: { Text(.exportDocumentHandlingFailedMessage) })
        .task {
            let accounts = context.accounts
            guard let passcode = context.passcode else {
                didEncounterEncryptionFailure = true
                return
            }
            DispatchQueue.main.async {
                let encrypter = ExternalDataInterop()
                do {
                    let encryptedAccounts = try encrypter.encryptedBackupData(for: accounts, with: passcode)
                    DispatchQueue.main.async { self.exportData = encryptedAccounts }
                } catch {
                    DispatchQueue.main.async { self.didEncounterEncryptionFailure = true }
                }
            }
        }
    }
}
