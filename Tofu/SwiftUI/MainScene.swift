import Foundation
import SwiftUI
import PhotosUI

struct MainSceneDialog: Equatable, Hashable, Identifiable {
    enum ID: Equatable, Hashable {
        case urlImportSuccess
        case urlImportFailed
        case qrImportSuccess
        case qrImportFailed
        case failedToReadMigrationDocument
        case failedToReadBackupDocument
        case failedToSaveToKeychain
    }

    let id: ID
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func qrImportSuccess(_ success: QRCodeScanning.Success) -> MainSceneDialog {
        return MainSceneDialog(id: .qrImportSuccess, title: .qRImportSuccessTitle, message: success.alertMessage)
    }

    static func qrImportFailed(_ error: QRCodeScanning.Failure) -> MainSceneDialog {
        return MainSceneDialog(id: .qrImportFailed, title: .qRImportFailedTitle, message: error.alertMessage)
    }

    static func urlImportSuccess(_ account: Account) -> MainSceneDialog {
        if account.name != nil || account.issuer != nil {
            return MainSceneDialog(id: .urlImportSuccess, title: .uRLImportedTitle,
                                   message: .uRLImportedMessageWithInfo(formatValue: account.userFacingIssuerAndNameLabel))
        } else {
            return MainSceneDialog(id: .urlImportSuccess, title: .uRLImportedTitle, message: .uRLImportedMessage)
        }
    }

    static let urlImportFailed = MainSceneDialog(id: .urlImportFailed, title: .uRLInvalidTitle, message: .uRLInvalidMessage)

    static let failedToReadMigrationDocument = MainSceneDialog(id: .failedToReadMigrationDocument,
                                                               title: .migrationDocumentReadingFailedTitle,
                                                               message: .migrationDocumentReadingFailedMessage)

    static let failedToReadBackupDocument = MainSceneDialog(id: .failedToReadBackupDocument,
                                                            title: .backupDocumentReadingFailedTitle,
                                                            message: .backupDocumentReadingFailedMessage)

    static let failedToSaveToKeychain = MainSceneDialog(id: .failedToSaveToKeychain,
                                                        title: .failedToSaveAccountTitle,
                                                        message: .failedToSaveAccountMessage)
}

// This is the base of the Tofu window. It's the truth of various pieces of UI state.
struct MainScene: View {

    @StateObject private var model: AppModel = .shared

    @State private var showingQRScanningSheet: Bool = false
    @State private var showingQRImportSheet: Bool = false
    @State private var importedQRImage: PhotosPickerItem? = nil
    @State private var showingManualAccountAddSheet: Bool = false
    @State private var showingAccountEditorSheet: Account? = nil
    @State private var displayedDialog: MainSceneDialog? = nil
    @State private var importingData: DataImportContext? = nil
    @State private var showingBackupExportSheet: Bool = false
    @State private var showingBackupFilePickerSheet: Bool = false
    @State private var showingSettings: Bool = false

    private func displayQRScanner() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                guard granted else { return }
                DispatchQueue.main.async { showingQRScanningSheet = true }
            }
        } else {
            // If the status is denied etc, we'll let the sheet explain that.
            showingQRScanningSheet = true
        }
    }

    private func displayQRImport() {
        showingQRImportSheet = true
    }

    private func handleImportedImage(_ image: PhotosPickerItem) {
        Task {
            do throws(QRCodeScanning.Failure) {
                let account = try await QRCodeScanning.parseQRImage(image)
                ingestCreatedAccount(account)

                if let issuer = account.issuer, !issuer.isEmpty {
                    displayedDialog = .qrImportSuccess(.successWithIssuer(issuer))
                } else {
                    displayedDialog = .qrImportSuccess(.success)
                }
            } catch {
                displayedDialog = .qrImportFailed(error)
            }
            importedQRImage = nil
        }
    }

    private func handleIncomingUrl(_ url: URL) {
        if url.isFileURL, url.pathExtension == "tofumigration" {
            guard let scopedUrl = try? SecurityScopedURL(accessingSystemProvidedURL: url),
                  ExternalDataInterop.appearsToBeValidMigrationDocument(at: scopedUrl.url),
                  let data = try? Data(contentsOf: scopedUrl.url) else {
                displayedDialog = .failedToReadMigrationDocument
                return
            }

            importingData = .init(scopedUrl: scopedUrl, data: data, type: .migration)
            return
        }

        if url.isFileURL, url.pathExtension == "tofubackup" {
            guard let scopedUrl = try? SecurityScopedURL(accessingSystemProvidedURL: url),
                  ExternalDataInterop.appearsToBeValidBackupDocument(at: scopedUrl.url),
                  let data = try? Data(contentsOf: scopedUrl.url) else {
                displayedDialog = .failedToReadBackupDocument
                return
            }

            importingData = .init(scopedUrl: scopedUrl, data: data, type: .backup)
            return
        }

        guard let account = Account(url: url) else {
            displayedDialog = .urlImportFailed
            return
        }

        do { try model.insertNewAccount(account) }
        catch {
            displayedDialog = .urlImportFailed
            return
        }

        displayedDialog = .urlImportSuccess(account)
    }

    private func displayManualAddSheet() {
        showingManualAccountAddSheet = true
    }

    private func ingestCreatedAccount(_ account: Account) {
        do { try model.insertNewAccount(account) }
        catch { displayedDialog = .failedToSaveToKeychain }
    }

    private func handleAccountChanged(_ account: Account) {
        do { try model.persistUpdatedAccount(account) }
        catch { displayedDialog = .failedToSaveToKeychain }
    }

    var body: some View {
        NavigationStack {
            AccountList(displayAccountEditor: {
                showingAccountEditorSheet = $0
            })
            .environmentObject(model)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(.settingsButtonTitle, systemImage: "gear", action: { showingSettings = true })
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu(.addAccountMenuTitle, systemImage: "plus") {
                        Button(action: displayQRScanner) {
                            Label(.scanQRCodeMenuTitle, systemImage: "qrcode.viewfinder")
                        }
                        Button(action: displayQRImport) {
                            Label(.importQRCodeMenuTitle, systemImage: "doc.viewfinder")
                        }
                        Divider()
                        Button(action: displayManualAddSheet) {
                            Label(.addAccountManuallyMenuTitle, systemImage: "rectangle.and.pencil.and.ellipsis")
                        }
                    }
                }
            }
        }
        .onChange(of: importedQRImage) { selectedImage in
            if let importedQRImage {
                handleImportedImage(importedQRImage)
            }
        }
        .sheet(item: $showingAccountEditorSheet, onDismiss: { showingAccountEditorSheet = nil }, content: {
            AccountEditorView(account: $0, changedHandler: {
                handleAccountChanged($0)
            })
        })
        .sheet(item: $importingData) { importContext in
            let startStep = ImportFlowStep.collectPasscode(for: importContext.data, of: importContext.type,
                                                           existingAccounts: model.accounts)
            let flowCoordinator = FlowCoordinator<ImportFlowStep>(initialStep: startStep) { id, action, context in
                // We can get URLs from the Inbox directory. Those should be deleted when we're done with them.
                if importContext.scopedUrl.url.isInAppInbox {
                    try? FileManager.default.removeItem(at: importContext.scopedUrl.url)
                }

                if action == .confirm && !context.accountsToImport.isEmpty {
                    do { try model.insertNewAccounts(context.accountsToImport) }
                    catch { displayedDialog = .failedToSaveToKeychain }
                    // ^ TODO: I think this'll fail since we're still displaying the sheet.
                }

                importingData = nil
            }

            flowCoordinator
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingBackupExportSheet) {
            let startStep = ExportFlowStep.intro(with: model.accounts)
            let flowCoordinator = FlowCoordinator<ExportFlowStep>(initialStep: startStep) { id, action, context in
                showingBackupExportSheet = false
            }

            flowCoordinator
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingManualAccountAddSheet) {
            ManualAccountCreationView(newAccountHandler: { account in
                ingestCreatedAccount(account)
            })
        }
        .sheet(isPresented: $showingQRScanningSheet, content: {
            QRScannerView(accountScannedHandler: { ingestCreatedAccount($0) })
        })
        .sheet(isPresented: $showingSettings, content: {
            SettingsView(triggerAction: { action in
                showingSettings = false
                switch action {
                case .createBackup: showingBackupExportSheet = true
                case .importBackup: showingBackupFilePickerSheet = true
                }
            })
        })
        .photosPicker(isPresented: $showingQRImportSheet, selection: $importedQRImage,
                      matching: .any(of: [.images, .screenshots]))
        .alert(item: $displayedDialog) { dialog in
            Alert(title: Text(dialog.title),
                  message: Text(dialog.message),
                  dismissButton: .default(Text(.oKButtonTitle), action: { displayedDialog = nil }))
        }
        .onOpenURL { url in
            handleIncomingUrl(url)
        }
        .fileImporter(isPresented: $showingBackupFilePickerSheet,
                      allowedContentTypes: [ExternalDataInterop.backupDocumentType, ExternalDataInterop.migrationDocumentType],
                      onCompletion: { result in
            switch result {
            case .success(let url):
                handleIncomingUrl(url)
            case .failure(let error):
                NSLog("\(error)")
            }
        })
    }
}

#Preview {
    MainScene()
}
