import Foundation
import Combine

struct UserDefaultsKey {
    static let manualSortOrder: String = "ManualSortOrder"
    static let legacySortOrder: String = "persistentRefs"
}

enum ModelError: Error {
    case keychainWriteFailure
}

@MainActor class AppModel: ObservableObject {

    static let shared = AppModel()

    private let keychain = Keychain()

    private init() {
        // TODO: Check the keychain is available and exit if not.
        let loadedAccounts = keychain.readAccounts()

        // We switched over to the new sorting persistence at the same time as adding UUIDs. If that's missing,
        // try to load the legacy sort order and move it over.
        let mayUseLegacySorting: Bool = loadedAccounts.contains(where: { !$0.uuidIsPeristed })
        let legacySortOrder: [Data]? = UserDefaults.standard.array(forKey: UserDefaultsKey.legacySortOrder) as? [Data]

        let sortedAccounts: [Account]
        if mayUseLegacySorting, let legacySortOrder {
            // If we still have the legacy order hanging about, read that then delete it.
            UserDefaults.standard.removeObject(forKey: UserDefaultsKey.legacySortOrder)
            sortedAccounts = loadedAccounts.sorted(by: { a, b in
                let aIndex = legacySortOrder.firstIndex(of: a.persistentRef! as Data) ?? 0
                let bIndex = legacySortOrder.firstIndex(of: b.persistentRef! as Data) ?? 0
                return aIndex < bIndex
            })

            // We also want to persist any entries that had a new UUID made.
            for dirtyAccount in loadedAccounts.filter({ !$0.uuidIsPeristed }) {
                _ = keychain.updateAccount(dirtyAccount)
                dirtyAccount.noteWasPersisted()
            }

        } else {
            // Otherwise, load the list of sorted UUIDs and apply it to our accounts.
            var loadedAccountsByUUID: [UUID: Account] = loadedAccounts.reduce(into: [:], { $0[$1.uniqueId] = $1 })
            let sortedUUIDs: [UUID] = ((UserDefaults.standard.value(forKey: UserDefaultsKey.manualSortOrder) as? [String]) ?? [])
                .compactMap({ UUID(uuidString: $0) })

            sortedAccounts = sortedUUIDs.compactMap({ uuid in
                guard let matchingAccount = loadedAccountsByUUID[uuid] else { return nil }
                loadedAccountsByUUID.removeValue(forKey: uuid)
                return matchingAccount
            }) + loadedAccountsByUUID.values
        }

        self.accounts = sortedAccounts
        persistManualSortOrder(of: sortedAccounts)
    }

    // MARK: Properties

    @Published private(set) var accounts: [Account]

    func insertNewAccounts(_ newAccounts: [Account]) throws(ModelError) {
        var insertedAccounts: [Account] = []
        var didEncounterError: Bool = false

        for account in newAccounts {
            if !keychain.insertAccount(account) {
                didEncounterError = true
                break
            } else {
                insertedAccounts.append(account)
            }
        }

        insertedAccounts.forEach({ $0.noteWasPersisted() })
        accounts.append(contentsOf: insertedAccounts)
        persistManualSortOrder(of: accounts)
        if didEncounterError { throw .keychainWriteFailure }
    }

    func insertNewAccount(_ account: Account) throws(ModelError) {
        if !keychain.insertAccount(account) { throw .keychainWriteFailure }
        account.noteWasPersisted()
        accounts.append(account)
        persistManualSortOrder(of: accounts)
    }

    func persistUpdatedAccount(_ account: Account) throws(ModelError) {
        if !keychain.updateAccount(account) { throw .keychainWriteFailure }
        account.noteWasPersisted()
        persistManualSortOrder(of: accounts)
        AccountCellUpdateSignal.shared.sendManualSignal()
        // TODO: ^ This is pretty awkward - we should update `Account` to be Observable etc.
    }

    // MARK: - Deletion

    func deleteAccount(_ account: Account) throws(ModelError) {
        guard let accountIndex = accounts.firstIndex(of: account) else { throw .keychainWriteFailure }
        if !keychain.deleteAccount(account) { throw .keychainWriteFailure }
        accounts.remove(at: accountIndex)
        persistManualSortOrder(of: accounts)
    }

    // MARK: - Sorting

    func handleManualSortOrderMove(fromOffsets source: IndexSet, toOffset destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
        persistManualSortOrder(of: accounts)
    }

    private func persistManualSortOrder(of accounts: [Account]) {
        let manualOrder: [String] = accounts.map({ $0.uniqueId.uuidString })
        UserDefaults.standard.set(manualOrder, forKey: UserDefaultsKey.manualSortOrder)
    }
}
