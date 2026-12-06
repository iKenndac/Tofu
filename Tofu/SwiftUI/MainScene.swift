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

    @State private var showingQRImportSheet: Bool = false
    @State private var importedQRImage: PhotosPickerItem? = nil
    @State private var showingManualAccountAddSheet: Bool = false
    @State private var displayedQRImportError: QRCodeScanning.Failure? = nil
    @State private var displayedQRImportSuccess: QRCodeScanning.Success? = nil

    private func displayQRScanner() {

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
        do {
            try model.insertNewAccount(account)
        } catch {
            // TODO: Show error
            print("Error!")
        }
    }

    var body: some View {
        NavigationStack {
            AccountList()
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
        .sheet(isPresented: $showingManualAccountAddSheet) {
            ManualAccountCreationView(newAccountHandler: { account in
                ingestCreatedAccount(account)
            })
        }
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

    @State private var isSearching: Bool = false
    @State private var searchText: String = ""
    @State private var filteredAccounts: [Account] = [] // TODO: Update this on init? Put filtering in the model?

    private func handleAccountChanged(_ account: Account) {
        do {
            try model.persistUpdatedAccount(account)
        } catch {
            // TODO: Display error.
            print("Failed!")
        }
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

    private func handleRequestForAccountInfoDisplay(_ account: Account) {
        // TODO: Implement this
    }

    var body: some View {
        List {
            if !isSearching {
                ForEach(model.accounts, content: { account in
                    SUIAccountCell(account: account, commitAccountChange: handleAccountChanged,
                                   displayAccountInfo: handleRequestForAccountInfoDisplay)
                        .id(account.uniqueId)
                })
                .onMove { sourceIndexes, destinationIndex in
                    model.handleManualSortOrderMove(fromOffsets: sourceIndexes, toOffset: destinationIndex)
                }
            } else {
                ForEach(filteredAccounts, content: { account in
                    SUIAccountCell(account: account, commitAccountChange: handleAccountChanged,
                                   displayAccountInfo: handleRequestForAccountInfoDisplay)
                        .id(account.uniqueId)
                })
            }
        }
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
        .toolbar {
            EditButton()
        }
    }
}
