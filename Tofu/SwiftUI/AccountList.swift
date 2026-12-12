import Foundation
import SwiftUI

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
    @State private var pendingAccountForDeletion: Account? = nil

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

    private func commitPendingDeletion() {
        guard let account = pendingAccountForDeletion else { return }
        withAnimation {
            do { try model.deleteAccount(account) }
            catch { /* TODO: Display error */ }
            pendingAccountForDeletion = nil
        }
    }

    var body: some View {
        List(selection: $selectedAccount) {
            ForEach(isSearching ? filteredAccounts : model.accounts, content: { account in
                SUIAccountCell(account: account, commitAccountChange: handleAccountChanged)
                    .id(account.uniqueId)
                    .onCondition(!isSearching) {
                        $0.swipeActions {
                            // Setting a role of .destructive makes the row disappear as soon as it's swiped on,
                            // which causes a glitchy presentation under the confirmation dialog. Instead, we don't
                            // set a role and just tint the button red.
                            Button(.deleteButtonTitle, systemImage: "trash") {
                                pendingAccountForDeletion = account
                            }
                            .tint(.red)
                        }
                    }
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
            pendingAccountForDeletion = nil // If the accounts list change, abandon any deletion operations.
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
        .alert(.deleteAccountConfirmationTitle, item: $pendingAccountForDeletion, actions: { _ in
            Button(role: .destructive, action: { commitPendingDeletion() }, label: { Text(.deleteAccountConfirmationButtonTitle) })
            Button(role: .cancel, action: { pendingAccountForDeletion = nil }, label: { Text(.cancelButtonTitle) })
        }, message: { account in
            if account.name != nil || account.issuer != nil {
                Text(.deleteAccountConfirmationMessageWithInfo(formatValue: account.userFacingIssuerAndNameLabel))
            } else {
                Text(.deleteAccountConfirmationMessage)
            }
        })
        .onAppear {
            updateFilteredResults(searching: model.accounts, for: searchText)
        }
        .toolbar {
            EditButton()
        }
    }
}
