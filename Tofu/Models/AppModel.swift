import Foundation
import Combine

struct UserDefaultsKey {
    static let manualSortOrder: String = "ManualSortOrder"
    static let legacySortOrder: String = "persistentRefs"
}

enum ModelError: Error {
    case keychainWriteFailure
}

extension Account: AccountIdentifiable {
    var accountId: String { return uniqueId.uuidString }
}

fileprivate let tofuServiceName: String = "org.danielkennett.twofu"
fileprivate let tofuKeychainGroupName: String = "Z3SAA98JEE.org.danielkennett.twofu.keychain-group"

@MainActor class AppModel: ObservableObject {

    static let shared = AppModel()

    private init() {
        // If the keychain isn't available (i.e., we're launched before first unlock), we can't be useful. Quit.
        guard KeychainInterface.checkKeychainAvailable(for: tofuServiceName, group: tofuKeychainGroupName) else { abort() }

        // "Modern" account storage is in a shared keychain group by account ID, which lets us access them from
        // extensions etc, which can be used to build autofill features, widgets, etc. "Legacy" storage (Tofu <= 2.0.x)
        // is be persistent ref in a non-shared location. We need to, transparently to the user, move accounts
        // from legacy storage into modern storage, taking sort order with it.

        let legacyKeychain = LegacyKeychain()
        var legacyAccounts: [Data: Account] = legacyKeychain.readLegacyAccounts()
        if !legacyAccounts.isEmpty {
            // If we have the legacy storage format and sorting order, we need to migrate that over to the new one.
            let legacySortOrder: [Data] = (UserDefaults.standard.array(forKey: UserDefaultsKey.legacySortOrder) as? [Data] ?? [])
            let sortedLegacyAccounts: [(account: Account, legacyRef: Data)] = legacySortOrder.compactMap({ ref in
                guard let matchingAccount = legacyAccounts[ref] else { return nil }
                legacyAccounts.removeValue(forKey: ref)
                return (matchingAccount, ref)
            }) + legacyAccounts.map({ ($0.value, $0.key) })

            // We need to add these legacy accounts to the new Keychain, then remove them from legacy storage.
            for legacyAccount in sortedLegacyAccounts {
                do throws(KeychainInterface.KeychainError) {
                    try KeychainInterface.createPassword(legacyAccount.account, in: tofuServiceName, group: tofuKeychainGroupName)
                    if !legacyKeychain.deleteAccount(withPersistentRef: legacyAccount.legacyRef) {
                        throw .unexpectedStatus(-1)
                    }
                } catch {
                    // Since we delete last, the entry will still be present in legacy storage and migration will
                    // be attempted again next time.
                    NSLog("WARNING: Error when migrating account: \(error)")
                }
            }

            // If we still have the legacy order hanging about, delete it then put the order into modern storage.
            UserDefaults.standard.removeObject(forKey: UserDefaultsKey.legacySortOrder)

            let legacyOrder: [String] = sortedLegacyAccounts.map({ $0.account.uniqueId.uuidString })
            var manualOrder: [String] = ((UserDefaults.standard.value(forKey: UserDefaultsKey.manualSortOrder) as? [String]) ?? [])
            manualOrder.append(contentsOf: legacyOrder)
            UserDefaults.standard.set(manualOrder, forKey: UserDefaultsKey.manualSortOrder)
            NSLog("\(sortedLegacyAccounts.count) accounts migrated to modern storage from legacy storage.")
        } else {
            NSLog("No accounts in legacy storage. No migration required.")
        }

        // We're done moving items from legacy storage, if there was anything there. We can now load from modern storage.

        do {
            let accountIds = try KeychainInterface.entriesWithService(tofuServiceName, group: tofuKeychainGroupName)
            let loadedAccounts: [Account] = accountIds.compactMap({
                // This is an optional try to guard against other things being in the keychain. We've done enough
                // keychain work at this point to be reasonably sure we can access it without trouble.
                return try? KeychainInterface.fetchPassword(for: $0, in: tofuServiceName, group: tofuKeychainGroupName)
            })

            NSLog("Loaded \(loadedAccounts.count) accounts from \(accountIds.count) entries.")

            // Now, load the list of sorted UUIDs and apply it to our accounts.
            var loadedAccountsByUUID: [UUID: Account] = loadedAccounts.reduce(into: [:], { $0[$1.uniqueId] = $1 })
            let sortedUUIDs: [UUID] = ((UserDefaults.standard.value(forKey: UserDefaultsKey.manualSortOrder) as? [String]) ?? [])
                .compactMap({ UUID(uuidString: $0) })

            let sortedAccounts = sortedUUIDs.compactMap({ uuid in
                guard let matchingAccount = loadedAccountsByUUID[uuid] else { return nil }
                loadedAccountsByUUID.removeValue(forKey: uuid)
                return matchingAccount
            }) + loadedAccountsByUUID.values

            accounts = sortedAccounts
            persistManualSortOrder(of: sortedAccounts)

        } catch {
            NSLog("Got error \(error) when loading accounts from keychain.")
            accounts = []
        }
    }

    // MARK: Properties

    @Published private(set) var accounts: [Account]

    func insertNewAccounts(_ newAccounts: [Account]) throws(ModelError) {
        var insertedAccounts: [Account] = []
        var didEncounterError: Bool = false

        for account in newAccounts {
            do {
                try KeychainInterface.createPassword(account, in: tofuServiceName, group: tofuKeychainGroupName)
                insertedAccounts.append(account)
            } catch {
                didEncounterError = true
                break
            }
        }

        insertedAccounts.forEach({ $0.noteWasPersisted() })
        accounts.append(contentsOf: insertedAccounts)
        persistManualSortOrder(of: accounts)
        if didEncounterError { throw .keychainWriteFailure }
    }

    func insertNewAccount(_ account: Account) throws(ModelError) {
        do { try KeychainInterface.createPassword(account, in: tofuServiceName, group: tofuKeychainGroupName) }
        catch { throw .keychainWriteFailure }
        account.noteWasPersisted()
        accounts.append(account)
        persistManualSortOrder(of: accounts)
    }

    func persistUpdatedAccount(_ account: Account) throws(ModelError) {
        do { try KeychainInterface.updatePassword(account, in: tofuServiceName, group: tofuKeychainGroupName) }
        catch { throw .keychainWriteFailure }
        account.noteWasPersisted()
        persistManualSortOrder(of: accounts)
        AccountCellUpdateSignal.shared.sendManualSignal()
        // TODO: ^ This is pretty awkward - we should update `Account` to be Observable etc.
    }

    // MARK: - Deletion

    func deleteAccount(_ account: Account) throws(ModelError) {
        guard let accountIndex = accounts.firstIndex(of: account) else { throw .keychainWriteFailure }
        do { try KeychainInterface.deletePassword(account, in: tofuServiceName, group: tofuKeychainGroupName) }
        catch { throw .keychainWriteFailure }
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
