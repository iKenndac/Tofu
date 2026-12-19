import Foundation

protocol AccountIdentifiable {
    var accountId: String { get }
}

class KeychainInterface {

    enum KeychainError: Error {
        // Attempted read for an item that does not exist.
        case itemNotFound

        // Attempted save to override an existing item.
        // Use update instead of save to update existing items
        case duplicateItem

        // A read of an item in any format other than Data
        case invalidItemFormat

        // Any operation result status than errSecSuccess
        case unexpectedStatus(OSStatus)
    }

    /// Test if the Keychain is available (i.e., we're not being launched before first unlock).
    static func checkKeychainAvailable(for service: String, group: String) -> Bool {
        let testValue = Data(UUID().uuidString.utf8)
        let testAccount: String = "testValue"
        do {
            try createOrUpdatePassword(testValue, for: testAccount, in: service, group: group)
            let readValue = try fetchPassword(for: testAccount, in: service, group: group)
            try deletePassword(for: testAccount, in: service, group: group)
            return (readValue == testValue)
        } catch {
            NSLog("WARNING: Got error testing if the Keychain is available.")
            return false
        }
    }

    /// Create a new password entry in the Keychain.
    ///
    /// - Parameters:
    ///   - password: The password to save.
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if the item already exists (even with a different password) or another error occurs.
    static func createPassword(_ password: Data, for account: String, in service: String, group: String?) throws(KeychainError) {

        var query: [String: AnyObject] = [
            // kSecAttrService,  kSecAttrAccount, and kSecClass
            // uniquely identify the item to save in Keychain
            kSecAttrService as String: service as AnyObject,
            kSecAttrAccount as String: account as AnyObject,
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
            kSecAttrSynchronizable as String: kCFBooleanFalse,

            // kSecValueData is the item value to save
            kSecValueData as String: password as AnyObject
        ]

        if let group { query[kSecAttrAccessGroup as String] = group as AnyObject }

        // SecItemAdd attempts to add the item identified by
        // the query to keychain
        let status = SecItemAdd(query as CFDictionary, nil)

        // errSecDuplicateItem is a special case where the
        // item identified by the query already exists. Throw
        // duplicateItem so the client can determine whether
        // or not to handle this as an error
        if status == errSecDuplicateItem { throw KeychainError.duplicateItem }

        // Any status other than errSecSuccess indicates the
        // save operation failed.
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    /// Create a new password entry in the Keychain.
    ///
    /// - Parameters:
    ///   - password: The password object to save.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if the item already exists (even with a different password) or another error occurs.
    static func createPassword<T: NSSecureCoding & AccountIdentifiable>(_ password: T, in service: String, group: String?) throws(KeychainError) {
        let passwordData: Data
        do { passwordData = try NSKeyedArchiver.archivedData(withRootObject: password, requiringSecureCoding: true) }
        catch { throw .invalidItemFormat }
        try createPassword(passwordData, for: password.accountId, in: service, group: group)
    }

    /// Update a password entry in the Keychain.
    ///
    /// - Parameters:
    ///   - password: The password to save.
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if the item doesn't exist or another error occurs.
    static func updatePassword(_ password: Data, for account: String, in service: String, group: String?) throws(KeychainError) {
        var query: [String: AnyObject] = [
            // kSecAttrService,  kSecAttrAccount, and kSecClass
            // uniquely identify the item to update in Keychain
            kSecAttrService as String: service as AnyObject,
            kSecAttrAccount as String: account as AnyObject,
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
            kSecAttrSynchronizable as String: kCFBooleanFalse
        ]

        if let group { query[kSecAttrAccessGroup as String] = group as AnyObject }

        // attributes is passed to SecItemUpdate with
        // kSecValueData as the updated item value
        let attributes: [String: AnyObject] = [kSecValueData as String: password as AnyObject]

        // SecItemUpdate attempts to update the item identified
        // by query, overriding the previous value
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)

        // errSecItemNotFound is a special status indicating the
        // item to update does not exist. Throw itemNotFound so
        // the client can determine whether or not to handle
        // this as an error
        guard status != errSecItemNotFound else { throw KeychainError.itemNotFound }

        // Any status other than errSecSuccess indicates the
        // update operation failed.
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    /// Update a password entry in the Keychain.
    ///
    /// - Parameters:
    ///   - password: The password object to save.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if the item doesn't exist or another error occurs.
    static func updatePassword<T: NSSecureCoding & AccountIdentifiable>(_ password: T, in service: String, group: String?) throws(KeychainError) {
        let passwordData: Data
        do { passwordData = try NSKeyedArchiver.archivedData(withRootObject: password, requiringSecureCoding: true) }
        catch { throw .invalidItemFormat }
        try updatePassword(passwordData, for: password.accountId, in: service, group: group)
    }

    /// Create or update a password entry in the Keychain for the given account/service acombination.
    ///
    /// - Parameters:
    ///   - password: The password to save.
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if an error occurs.
    static func createOrUpdatePassword(_ password: Data, for account: String, in service: String, group: String?) throws(KeychainError) {
        do {
            try createPassword(password, for: account, in: service, group: group)
        } catch {
            if case .duplicateItem = error {
                try updatePassword(password, for: account, in: service, group: group)
            } else {
                throw error
            }
        }
    }

    /// Create or update a password entry in the Keychain for the given account/service acombination.
    ///
    /// - Parameters:
    ///   - password: The password object to save.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group to store the value in, or `nil` for the default.
    ///
    /// - Throws: Throws a `KeychainError` if an error occurs.
    static func createOrUpdatePassword<T: NSSecureCoding & AccountIdentifiable>(_ password: T, in service: String, group: String?) throws(KeychainError) {
        let passwordData: Data
        do { passwordData = try NSKeyedArchiver.archivedData(withRootObject: password, requiringSecureCoding: true) }
        catch { throw .invalidItemFormat }
        try createOrUpdatePassword(passwordData, for: password.accountId, in: service, group: group)
    }

    /// Fetch a password entry in the Keychain.
    ///
    /// - Parameters:
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The group in which to search for the entry.
    ///
    /// - Returns: Returns the password data if found, otherwise `nil`.
    /// - Throws: Throws a `KeychainError` if an error occurs.
    static func fetchPassword(for account: String, in service: String, group: String?) throws(KeychainError) -> Data? {
        var query: [String: AnyObject] = [
            // kSecAttrService,  kSecAttrAccount, and kSecClass
            // uniquely identify the item to read in Keychain
            kSecAttrService as String: service as AnyObject,
            kSecAttrAccount as String: account as AnyObject,
            kSecClass as String: kSecClassGenericPassword,

            // kSecMatchLimitOne indicates keychain should read
            // only the most recent item matching this query
            kSecMatchLimit as String: kSecMatchLimitOne,

            // kSecReturnData is set to kCFBooleanTrue in order
            // to retrieve the data for the item
            kSecReturnData as String: kCFBooleanTrue
        ]

        if let group { query[kSecAttrAccessGroup as String] = group as AnyObject }

        // SecItemCopyMatching will attempt to copy the item
        // identified by query to the reference itemCopy
        var itemCopy: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &itemCopy)

        // errSecItemNotFound is a special status indicating the
        // read item does not exist. Throw itemNotFound so the
        // client can determine whether or not to handle
        // this case
        guard status != errSecItemNotFound else { return nil }

        // Any status other than errSecSuccess indicates the
        // read operation failed.
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }

        // This implementation of KeychainInterface requires all
        // items to be saved and read as Data. Otherwise,
        // invalidItemFormat is thrown
        guard let password = itemCopy as? Data else { throw KeychainError.invalidItemFormat }
        return password
    }

    /// Fetch a password entry of a given codable type in the Keychain.
    ///
    /// - Parameters:
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The group in which to search for the entry.
    ///
    /// - Returns: Returns the password object if found, otherwise `nil`.
    /// - Throws: Throws a `KeychainError` if an error occurs.
    static func fetchPassword<T: NSObject & NSSecureCoding>(for account: String, in service: String, group: String?) throws(KeychainError) -> T? {
        guard let data = try fetchPassword(for: account, in: service, group: group) else { return nil }
        do {
            let value = try NSKeyedUnarchiver.unarchivedObject(ofClass: T.self, from: data)
            guard let value else { throw KeychainError.invalidItemFormat }
            return value
        } catch {
            throw .invalidItemFormat
        }
    }

    /// Fetch all accessible usernames with the given service.
    ///
    /// - Parameters:
    ///   - service: The service to match entry services against.
    ///   - group: The group in which to search for the entry.
    ///
    /// - Returns: Returns an array of all matching entries.
    /// - Throws: Throws a `KeychainError` if an error occurs.
    static func entriesWithService(_ service: String, group: String? = nil) throws(KeychainError) -> [String] {
        var query: [String: AnyObject] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service as AnyObject,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: kCFBooleanTrue
        ]

        if let group { query[kSecAttrAccessGroup as String] = group as AnyObject }

        // SecItemCopyMatching will attempt to copy the item
        // identified by query to the reference itemCopy
        var itemCopy: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &itemCopy)

        // errSecItemNotFound is a special status indicating the
        // read item does not exist. Throw itemNotFound so the
        // client can determine whether or not to handle
        // this case
        guard status != errSecItemNotFound else { return [] }

        // Any status other than errSecSuccess indicates the
        // read operation failed.
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let results = itemCopy as? [[String : Any]] else { throw KeychainError.invalidItemFormat }

        return results.compactMap({ result in
            guard let account = result[kSecAttrAccount as String] as? String else { return nil }
            return account
        })
    }

    /// Delete a password entry from the Keychain.
    ///
    /// - Parameters:
    ///   - account: The account the password is for.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group from which to remove the entry.
    ///
    /// - Throws: Throws a `KeychainError` if the item doesn't exist or another error occurs.
    static func deletePassword(for account: String, in service: String, group: String?) throws(KeychainError) {
        var query: [String: AnyObject] = [
            // kSecAttrService,  kSecAttrAccount, and kSecClass
            // uniquely identify the item to delete in Keychain
            kSecAttrService as String: service as AnyObject,
            kSecAttrAccount as String: account as AnyObject,
            kSecClass as String: kSecClassGenericPassword
        ]

        if let group { query[kSecAttrAccessGroup as String] = group as AnyObject }

        // SecItemDelete attempts to perform a delete operation
        // for the item identified by query. The status indicates
        // if the operation succeeded or failed.
        let status = SecItemDelete(query as CFDictionary)

        // Any status other than errSecSuccess indicates the
        // delete operation failed.
        guard status != errSecItemNotFound else { throw KeychainError.itemNotFound }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    /// Delete a password entry from the Keychain.
    ///
    /// - Parameters:
    ///   - password: The password object to remove.
    ///   - service: The service for which the username/password pair is for (reverse DNS works fine).
    ///   - group: The Keychain group from which to remove the entry.
    ///
    /// - Throws: Throws a `KeychainError` if the item doesn't exist or another error occurs.
    static func deletePassword<T: NSSecureCoding & AccountIdentifiable>(_ password: T, in service: String, group: String?) throws(KeychainError) {
        try deletePassword(for: password.accountId, in: service, group: group)
    }
}
