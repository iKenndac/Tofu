import Foundation
import SwiftUI
import PhotosUI

@main
struct SUIApp: App {
    var body: some Scene {
        WindowGroup {
            MainScene()
        }
    }
}

// This is the base of the Tofu window. It's the truth of various pieces of data.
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

extension Account: Identifiable {
    var id: UUID { return uniqueId }
}

struct AccountList: View {

    @EnvironmentObject private var model: AppModel

    private let displayAccountEditor: (Account) -> Void

    @State private var isSearching: Bool = false
    @State private var searchText: String = ""
    @State private var filteredAccounts: [Account] = []
    @State private var selectedAccount: Account.ID? = nil

    init(displayAccountEditor: @escaping (Account) -> Void) {
        self.displayAccountEditor = displayAccountEditor
    }

    private func handleAccountChanged(_ account: Account) {
        // TODO: This is also in the root view. Should it be passed around?
        do { try model.persistUpdatedAccount(account) }
        catch { /* TODO: Display error */ }
    }

    private func updateFilteredResults(searching accounts: [Account], for searchTerm: String) {
        if searchTerm.isEmpty {
            filteredAccounts = accounts
        } else {
            filteredAccounts = accounts.filter({
                return $0.description.range(of: searchTerm, options: .caseInsensitive, range: nil,
                                            locale: nil) != nil
            })
        }
    }

    private func displayAccountInfoFromMenu(_ items: Set<Account>) {
        guard let account = items.first else { return }
        displayAccountEditor(account)
    }

    private func copyCodeFromMenu(_ items: Set<Account>) {
        guard let account = items.first else { return }
        UIPasteboard.general.string = account.password.valueForDate(.now)
    }

    private func incrementHOTPFromMenu(_ items: Set<Account>) {
        guard let account = items.first(where: { !$0.password.timeBased }) else { return }
        account.password.counter += 1
        handleAccountChanged(account)
    }

    var body: some View {
        List(selection: $selectedAccount) {
            ForEach(isSearching ? filteredAccounts : model.accounts, content: { account in
                SUIAccountCell(account: account, commitAccountChange: handleAccountChanged)
                    .id(account.uniqueId)
            })
            .onCondition(!isSearching) {
                $0.onMove { sourceIndexes, destinationIndex in
                    model.handleManualSortOrderMove(fromOffsets: sourceIndexes, toOffset: destinationIndex)
                }
            }
        }
        .contextMenu(forSelectionType: Account.ID.self, menu: { items in
            let accounts = Set(model.accounts.filter({ items.contains($0.uniqueId) }))
            Button(.copyCodeMenuTitle, systemImage: "arrow.up.doc.on.clipboard", action: { copyCodeFromMenu(accounts) })
            if accounts.contains(where: { !$0.password.timeBased }) {
                Button(.nextHOTPMenuTitle, systemImage: "forward.end.circle", action: { incrementHOTPFromMenu(accounts) })
            }
            Divider()
            Button(.moreInfoMenuTitle, systemImage: "info.circle", action: { displayAccountInfoFromMenu(accounts) })

        }, primaryAction: { items in
            // TODO: We want some visual indication that this happened.
            let accounts = Set(model.accounts.filter({ items.contains($0.uniqueId) }))
            copyCodeFromMenu(accounts)
            selectedAccount = nil
        })
        .inClosure { view in
            if #available(iOS 17.0, *) {
                view.searchable(text: $searchText, isPresented: $isSearching, placement: .toolbar,
                                prompt: Text(.searchFieldPlaceholder))
            } else {
                view
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(.accountsViewTitle)
        .onChange(of: searchText) { newValue in
            updateFilteredResults(searching: model.accounts, for: newValue)
        }
        .onChange(of: model.accounts) { newAccounts in
            updateFilteredResults(searching: newAccounts, for: searchText)
        }
        .onChange(of: selectedAccount) { newValue in
            // The editMode environment value doesn't work here, but this only fires when in edit mode anyway.
            if let newValue {
                let accounts = Set(model.accounts.filter({ $0.uniqueId == newValue }))
                displayAccountInfoFromMenu(accounts)
                selectedAccount = nil
            }
        }
        .onAppear {
            updateFilteredResults(searching: model.accounts, for: searchText)
        }
        .toolbar {
            EditButton()
        }
    }
}
