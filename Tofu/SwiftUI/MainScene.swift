import Foundation
import SwiftUI
import PhotosUI

struct UserDefaultsKey {
    static let manualSortOrder: String = "ManualSortOrder"
}

// This is the base of the Tofu window. It's the truth of various pieces of data.
struct MainScene: View {

    @State private var accounts: [Account]
    private let keychain: Keychain = .init()

    init() {
        let totpAccount = Account(url: URL(
            string: "otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")!, uniqueIdOverride: UUID(uuidString: "C537A7A6-138A-490D-BA64-3E7BDA36064C")!)!

        let hotpAccount = Account(url: URL(
            string: "otpauth://hotp/Amazon:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Amazon&counter=1")!, uniqueIdOverride: UUID(uuidString: "DD5C90DD-227D-41B8-9EAD-9E56A03F84EB")!)!

        // TODO: Check if the old key is present, convert it, then serialise into the new value.
        // Note that if we *just* launched the new version, the UUIDs won't be persisted to the keychain yet.
        let sortedUUIDs: [UUID] = ((UserDefaults.standard.value(forKey: UserDefaultsKey.manualSortOrder) as? [String]) ?? [])
            .compactMap({ UUID(uuidString: $0) })
        let loadedAccounts = [totpAccount, hotpAccount]
        var loadedAccountsByUUID: [UUID: Account] = loadedAccounts.reduce(into: [:], { $0[$1.uniqueId] = $1 })
        var sortedAccounts: [Account] = []

        for uuid in sortedUUIDs {
            if let matchingAccount = loadedAccountsByUUID[uuid] {
                loadedAccountsByUUID.removeValue(forKey: uuid)
                sortedAccounts.append(matchingAccount)
            }
        }

        sortedAccounts.append(contentsOf: loadedAccountsByUUID.values)
        _accounts = .init(initialValue: sortedAccounts)
        persistManualSortOrder(of: sortedAccounts)
    }

    private func persistManualSortOrder(of accounts: [Account]) {
        let manualOrder: [String] = accounts.map({ $0.uniqueId.uuidString })
        UserDefaults.standard.set(manualOrder, forKey: UserDefaultsKey.manualSortOrder)
    }

    @State private var showingQRImportSheet: Bool = false
    @State private var importedQRImage: PhotosPickerItem? = nil
    @State private var showingManualAccountAddSheet: Bool = false
    @State private var displayedQRImportError: QRScanningError? = nil
    @State private var displayedQRImportSuccess: QRScanningSuccess? = nil

    private func displayQRScanner() {

    }

    private func displayQRImport() {
        showingQRImportSheet = true
    }

    enum QRScanningSuccess: Hashable, Identifiable {
        case success
        case successWithIssuer(String)

        var id: Self { return self }

        var alertMessage: LocalizedStringKey {
            switch self {
            case .success: return .qRImportSuccessMessage
            case .successWithIssuer(let issuer): return .qRImportSuccessWithIssuerMessage(formatValue: issuer)
            }
        }
    }

    enum QRScanningError: Error, Hashable, Identifiable {
        case imageLoadFailed
        case noQRInImage
        case invalidQRInImage

        var id: Self { return self }

        var alertMessage: LocalizedStringKey {
            switch self {
            case .imageLoadFailed: return .qRImportFailedNotAnImageMessage
            case .noQRInImage: return .qRImportFailedNoQRInImageMessage
            case .invalidQRInImage: return .qRImportFailedInvalidQRInImageMessage
            }
        }
    }

    private func handleImportedImage(_ image: PhotosPickerItem) {
        Task {
            do throws (QRScanningError) {
                let account = try await parseQRImage(image)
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

    @concurrent private func parseQRImage(_ image: PhotosPickerItem) async throws (QRScanningError) -> Account {

        guard let data = try? await image.loadTransferable(type: Data.self) else {
            throw .imageLoadFailed
        }

        guard let ciImage = CIImage(data: data) else { throw .imageLoadFailed }

        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])

        guard let feature = detector?.features(in: ciImage).compactMap({ $0 as? CIQRCodeFeature}).first,
              let message = feature.messageString else {
            throw .noQRInImage
        }

        guard let qrCodeURL = URL(string: message), let account = Account(url: qrCodeURL) else {
            throw .invalidQRInImage
        }

        return account
    }

    private func displayManualAddSheet() {
        showingManualAccountAddSheet = true
    }

    private func ingestCreatedAccount(_ account: Account) {
        // TODO: We need a proper model now.
        if !keychain.insertAccount(account) {
            // TODO: Show error
        }
    }

    var body: some View {
        NavigationStack {
            AccountList(accounts: $accounts)
                .environmentObject(keychain)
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
        .onChange(of: accounts) { newValue in
            // This fires when the array changes (i.e., is reordered), but not individual account objects
            // (i.e., it's not a nested observation).
            persistManualSortOrder(of: newValue)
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

    @Binding var accounts: [Account]
    @EnvironmentObject private var keychain: Keychain

    @State private var isSearching: Bool = false
    @State private var searchText: String = ""
    @State private var filteredAccounts: [Account]

    init(accounts: Binding<[Account]>) {
        _accounts = accounts
        _filteredAccounts = .init(initialValue: accounts.wrappedValue)
    }

    private func handleAccountChanged(_ account: Account) {
        if !keychain.updateAccount(account) {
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

    var body: some View {
        List {
            if !isSearching {
                ForEach(accounts, content: { account in
                    SUIAccountCell(account: account, commitAccountChange: handleAccountChanged)
                        .id(account.uniqueId)
                })
                .onMove { sourceIndexes, destinationIndex in
                    accounts.move(fromOffsets: sourceIndexes, toOffset: destinationIndex)
                }
            } else {
                ForEach(filteredAccounts, content: { account in
                    SUIAccountCell(account: account, commitAccountChange: handleAccountChanged)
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
            updateFilteredResults(searching: accounts, for: newValue)
        }
        .onChange(of: accounts) { newAccounts in
            updateFilteredResults(searching: newAccounts, for: searchText)
        }
        .toolbar {
            EditButton()
        }
    }
}
