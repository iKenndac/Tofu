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
    @State private var showCodeCopiedOverlay: Bool = false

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

    @State var dismissDidCopyOverlayTask: Task<Void, Never>? = nil

    private func copyCodeFromMenu(_ items: Set<Account>, playHaptic: Bool) {
        guard let account = items.first else { return }
        UIPasteboard.general.string = account.password.valueForDate(.now)

        if playHaptic {
            withAnimation(.snappy(duration: 0.2, extraBounce: 0.5)) { showCodeCopiedOverlay = true }
            let haptic = UIImpactFeedbackGenerator(style: .medium)
            haptic.prepare()
            haptic.impactOccurred()
            dismissDidCopyOverlayTask?.cancel()
            dismissDidCopyOverlayTask = Task {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                withAnimation { showCodeCopiedOverlay = false }
            }
        }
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
        let sourceAccounts = isSearching ? filteredAccounts : model.accounts
        List(selection: $selectedAccount) {
            ForEach(sourceAccounts, content: { account in
                AccountCell(account: account, commitAccountChange: handleAccountChanged)
                    .id(account.uniqueId)
                    .swipeActions {
                        // Setting a role of .destructive makes the row disappear as soon as it's swiped on,
                        // which causes a glitchy presentation under the confirmation dialog. Instead, we don't
                        // set a role and just tint the button red.
                        Button(.deleteButtonTitle, systemImage: "trash") {
                            pendingAccountForDeletion = account
                        }
                        .tint(.red)
                    }
            })
            .onCondition(!isSearching) {
                $0.onMove { sourceIndexes, destinationIndex in
                    model.handleManualSortOrderMove(fromOffsets: sourceIndexes, toOffset: destinationIndex)
                }
            }
        }
        .onCondition(isSearching && sourceAccounts.isEmpty) {
            $0.overlay(alignment: .center) {
                ZStack {
                    // When empty, the list goes completely white, which isn't very nice.
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                    Text(.noSearchResultsMessage)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40.0)
                }
            }
        }
        .onCondition(!isSearching && sourceAccounts.isEmpty) {
            $0.overlay(alignment: .center) {
                WelcomeView()
            }
        }
        .contextMenu(forSelectionType: Account.ID.self, menu: { items in
            let accounts = Set(model.accounts.filter({ items.contains($0.uniqueId) }))
            Button(.copyCodeMenuTitle, systemImage: "arrow.up.doc.on.clipboard", action: { copyCodeFromMenu(accounts, playHaptic: false) })
            if accounts.contains(where: { !$0.password.timeBased }) {
                Button(.nextHOTPMenuTitle, systemImage: "forward.end.circle", action: { incrementHOTPFromMenu(accounts) })
            }
            Divider()
            Button(.moreInfoMenuTitle, systemImage: "info.circle", action: { displayAccountInfoFromMenu(accounts) })

        }, primaryAction: { items in
            let accounts = Set(model.accounts.filter({ items.contains($0.uniqueId) }))
            copyCodeFromMenu(accounts, playHaptic: true)
            selectedAccount = nil
        })
        .inClosure { view in
            if #available(iOS 17.0, *), !model.accounts.isEmpty {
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
            if isSearching && newAccounts.isEmpty {
                // This can happen if the user deletes the last entry while searching.
                isSearching = false
                searchText = ""
            }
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
            if !model.accounts.isEmpty && !isSearching {
                EditButton()
            }
        }
        .overlay(alignment: .bottom) {
            if showCodeCopiedOverlay {
                Text(.didRecentlyCopyTitle)
                    .padding(.horizontal, 20.0)
                    .padding(.vertical, 10.0)
                    .inClosure {
                        if #available(anyAppleOS 26.0, *) {
                            $0.glassEffect(.regular)
                        } else {
                            $0.background {
                                RoundedRectangle(cornerRadius: 200.0, style: .continuous)
                                    .fill(.background)
                            }
                        }
                    }
                    .transition(.asymmetric(insertion: .push(from: .bottom), removal: .push(from: .top)))
            }
        }
    }
}

#Preview {
    AccountList(displayAccountEditor: { _ in })
        .environmentObject(AppModel.shared)
}

struct WelcomeView: View {

    var body: some View {
        ZStack {
            // When empty, the list goes completely white, which isn't very nice.
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0.0) {
                    VStack(alignment: .center, spacing: 16.0) {
                        Image(.appIconPreview)
                            .resizable()
                            .aspectRatio(1.0, contentMode: .fit)
                            .frame(width: 80.0)
                            .clipShape(.rect(cornerRadius: 80.0 / 4.5, style: .continuous))
                            .overlay(content: { RoundedRectangle(cornerRadius: 80.0 / 4.5)
                                .stroke(.quaternary, lineWidth: 0.5) })

                        Text(.welcomeToTofuTitle)
                            .font(.title.bold())
                        Text(.welcomeToTofuMessage(imageValue: Image(systemName: "plus")))
                            .multilineTextAlignment(.center)
                    }
                    .padding(30.0)
                    .background {
                        RoundedRectangle(cornerRadius: 20.0, style: .continuous)
                            .fill(.background)
                    }

                    // Being technically centred makes the box look *far* too low, so shove it up a bit.
                    Spacer(minLength: 100.0)
                        .frame(height: 100.0)
                }

                VStack(spacing: 0.0) {
                    VStack(alignment: .center, spacing: 16.0) {
                        Text(.welcomeToTofuTitle)
                            .font(.title.bold())
                        Text(.welcomeToTofuMessage(imageValue: Image(systemName: "plus")))
                            .multilineTextAlignment(.center)
                    }
                    .padding(30.0)
                    .background {
                        RoundedRectangle(cornerRadius: 20.0, style: .continuous)
                            .fill(.background)
                    }

                    // Being technically centred makes the box look *far* too low, so shove it up a bit.
                    Spacer(minLength: 40.0)
                        .frame(height: 40.0)
                }
            }
            .padding(.horizontal, 20.0)
        }
    }
}
