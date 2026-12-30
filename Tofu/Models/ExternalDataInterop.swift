import Foundation
import CryptoKit
import CommonCrypto
import UniformTypeIdentifiers

enum ExternalDataInteropError: Error {
    case invalidPasscode
    case invalidData
    case encryptionFailed
}

class ExternalDataInterop {

    // MARK: - Tofu 1.x Migration

    /// The UTType of the Tofu 1.x migration file. We don't create this file, only read it.
    static var migrationDocumentType: UTType {
        return UTType(exportedAs: "org.danielkennett.twofu.migration", conformingTo: .data)
    }

    /// Check if the given file appears to be a valid Tofu 1.x migration document.
    static func appearsToBeValidMigrationDocument(at url: URL) -> Bool {
        // We can't tell *that* much without the encryption key, but we can give it a good guess.
        guard let data = try? Data(contentsOf: url) else { return false }
        let decodedContainer = try? NSKeyedUnarchiver.unarchivedObject(ofClass: TofuMigrationEncryptedAccountContainer.self, from: data)
        return (decodedContainer != nil)
    }

    /// Encrypt the given accounts with the given passcode. A random salt will be generated.
    func encryptedMigrationData(for accounts: [Account], with passcode: String) throws -> Data {
        let encodedAccounts = try NSKeyedArchiver.archivedData(withRootObject: accounts, requiringSecureCoding: true)
        let container = try TofuMigrationEncryptedAccountContainer(encrypting: encodedAccounts,
                                                                   with: .aesGCMWithSalted256BitSHAPBKDF2DerivedKey,
                                                                   password: passcode)
        return try NSKeyedArchiver.archivedData(withRootObject: container, requiringSecureCoding: true)
    }

    /// Attempt to decrypt the given accounts with using the given passcode.
    func decryptAccounts(fromMigrationData encryptedAccountData: Data, with passcode: String) throws -> [Account] {

        guard let decodedContainer = try NSKeyedUnarchiver.unarchivedObject(ofClass: TofuMigrationEncryptedAccountContainer.self,
                                                                            from: encryptedAccountData) else {
            throw ExternalDataInteropError.invalidData
        }

        let decryptedData = try decodedContainer.decryptedData(with: passcode)

        guard let accounts: [Account] = try {
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: decryptedData)
            unarchiver.requiresSecureCoding = true
            return unarchiver.decodeObject(of: [NSArray.self, Account.self], forKey: NSKeyedArchiveRootObjectKey) as? [Account]
        }() else {
            throw ExternalDataInteropError.invalidData
        }
        return accounts
    }

    // MARK: - Backup Files

    /// The UTType of the Tofu 2.x backup file.
    static var backupDocumentType: UTType {
        return UTType(exportedAs: "org.danielkennett.twofu.backup", conformingTo: .data)
    }

    /// Check if the given file appears to be a valid Tofu 1.x migration document.
    static func appearsToBeValidBackupDocument(at url: URL) -> Bool {
        // We can't tell *that* much without the encryption key, but we can give it a good guess.
        guard let data = try? Data(contentsOf: url) else { return false }
        let decodedContainer = try? JSONDecoder().decode(TofuBackup.self, from: data)
        return (decodedContainer != nil)
    }

    // Encrypt the given accounts with the given passcode in the 2.x JSON backup format.
    func encryptedBackupData(for accounts: [Account], with passcode: String) throws(ExternalDataInteropError) -> Data {
        do {
            let data = try JSONEncoder().encode(accounts.map({ BackedUpAccount(from: $0) }))
            let backup = try TofuBackup(encrypting: data, password: passcode)
            return try JSONEncoder().encode(backup)
        } catch {
            throw .encryptionFailed
        }
    }

    /// Attempt to decrypt the given accounts with using the given passcode.
    func decryptAccounts(fromBackupData encryptedAccountData: Data, with passcode: String) throws(ExternalDataInteropError) -> [Account] {
        guard let decodedContainer = try? JSONDecoder().decode(TofuBackup.self, from: encryptedAccountData) else {
            throw .invalidData
        }

        let decryptedPayload = try decodedContainer.decryptedPayload(with: passcode)
        guard let decodedAccounts: [BackedUpAccount] = try? JSONDecoder().decode([BackedUpAccount].self, from: decryptedPayload) else {
            throw .invalidData
        }

        var accounts: [Account] = []
        for decodedAccount in decodedAccounts {
            accounts.append(try decodedAccount.account)
        }

        return accounts
    }
}
