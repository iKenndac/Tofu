import Foundation
import SwiftUI
import PhotosUI

// This is the base of the Tofu window. It's the truth of various pieces of UI state.
struct MainScene: View {

    @StateObject private var model: AppModel = .shared

    @State private var showingQRScanningSheet: Bool = false
    @State private var showingQRImportSheet: Bool = false
    @State private var importedQRImage: PhotosPickerItem? = nil
    @State private var showingManualAccountAddSheet: Bool = false
    @State private var showingAccountEditorSheet: Account? = nil
    @State private var displayedQRImportError: QRCodeScanning.Failure? = nil
    @State private var displayedQRImportSuccess: QRCodeScanning.Success? = nil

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
                    displayedQRImportSuccess = .successWithIssuer(issuer)
                } else {
                    displayedQRImportSuccess = .success
                }
            } catch {
                displayedQRImportError = error
            }
            importedQRImage = nil
        }
    }

    private func displayManualAddSheet() {
        showingManualAccountAddSheet = true
    }

    private func ingestCreatedAccount(_ account: Account) {
        do { try model.insertNewAccount(account) }
        catch { /* TODO: Show error */ }
    }

    private func handleAccountChanged(_ account: Account) {
        do { try model.persistUpdatedAccount(account) }
        catch { /* TODO: Display error */ }
    }

    var body: some View {
        NavigationStack {
            AccountList(displayAccountEditor: {
                showingAccountEditorSheet = $0
            })
            .environmentObject(model)
            .toolbar {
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
        .sheet(isPresented: $showingManualAccountAddSheet) {
            ManualAccountCreationView(newAccountHandler: { account in
                ingestCreatedAccount(account)
            })
        }
        .sheet(isPresented: $showingQRScanningSheet, content: {
            QRScannerView(accountScannedHandler: { ingestCreatedAccount($0) })
        })
        .photosPicker(isPresented: $showingQRImportSheet, selection: $importedQRImage,
                      matching: .any(of: [.images, .screenshots]))
        .alert(item: $displayedQRImportError) { error in
            Alert(title: Text(.qRImportFailedTitle),
                  message: Text(error.alertMessage),
                  dismissButton: .default(Text(.oKButtonTitle), action: { displayedQRImportError = nil }))
        }
        .alert(item: $displayedQRImportSuccess) { success in
            Alert(title: Text(.qRImportSuccessTitle),
                  message: Text(success.alertMessage),
                  dismissButton: .default(Text(.oKButtonTitle), action: { displayedQRImportSuccess = nil }))
        }
    }
}

#Preview {
    MainScene()
}
