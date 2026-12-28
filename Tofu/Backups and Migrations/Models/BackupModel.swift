import Foundation
import CryptoKit
import CommonCrypto

struct TofuBackup: Codable {

    enum BackupVersion: Int, Codable {
        case v1 = 1
    }

    enum Encryption: Int, Codable {
        // AES-GCM with a 256-bit encryption key derived with PBKDF2 with the SHA256 pseudo-random algorithm.
        case aesGCMWithSalted256BitSHAPBKDF2DerivedKey = 0
    }

    let version: BackupVersion
    let encryption: Encryption

    let rounds: Int
    let salt: Data
    let payload: Data

    /// Initialise a container with the given unencrypted data. The data will be encrypted with the given algorithm
    /// using sensible defaults for it. If a salt is needed, it'll be randomly generated.
    init(encrypting unEncryptedData: Data, password: String) throws(ExternalDataInteropError) {
        self.version = .v1
        self.encryption = .aesGCMWithSalted256BitSHAPBKDF2DerivedKey

        // 600k figure from https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html#pbkdf2
        self.rounds = 600_000

        let (u1,u2,u3,u4,u5,u6,u7,u8,u9,u10,u11,u12,u13,u14,u15,u16) = UUID().uuid
        let uuidArray = [u1,u2,u3,u4,u5,u6,u7,u8,u9,u10,u11,u12,u13,u14,u15,u16]
        self.salt = Data(uuidArray)

        do {
            let key = try Self.encryptionKey(from: password, salt: salt, rounds: rounds)
            guard let payload = try AES.GCM.seal(unEncryptedData, using: key).combined else {
                throw ExternalDataInteropError.encryptionFailed
            }
            self.payload = payload
        } catch {
            throw .encryptionFailed
        }
    }

    func decryptedPayload(with password: String) throws(ExternalDataInteropError) -> Data {
        do {
            let key = try Self.encryptionKey(from: password, salt: salt, rounds: rounds)
            let sealedBox = try AES.GCM.SealedBox(combined: payload)
            return try AES.GCM.open(sealedBox, using: key)
        } catch {
            throw .encryptionFailed
        }
    }

    /// Generate an encryption/decryption key for the given passcode.
    private static func encryptionKey(from passcode: String, salt: Data, rounds: Int) throws(ExternalDataInteropError) -> SymmetricKey {
        guard !passcode.isEmpty else { throw .invalidPasscode }
        return SymmetricKey(data: try derivedPBKDF2Key(from: passcode, salt: salt, keySize: .bits256, rounds: rounds))
    }

    /// Generate a PBKDF2 derived key from the given password, salt, and rounds.
    private static func derivedPBKDF2Key(from password: String, salt saltData: Data, keySize: SymmetricKeySize, rounds: Int) throws(ExternalDataInteropError) -> Data {

        // To perform PBKDF2 key derivation, we need to use CommonCrypto, which isn't very Swift-y.
        let passwordData = Data(password.utf8)
        let saltLength = saltData.count

        let derivedKeyByteLength = keySize.bitCount / 8
        var derivedKeyData = Data(repeating: 0, count: derivedKeyByteLength)

        let derivationStatus: Int32 = derivedKeyData.withUnsafeMutableBytes { derivedKeyBytes in
            saltData.withUnsafeBytes { saltBytes in
                let keyBuffer: UnsafeMutablePointer<UInt8> = derivedKeyBytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
                let saltBuffer: UnsafePointer<UInt8> = saltBytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
                return CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, passwordData.count, saltBuffer, saltLength,
                                            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds),
                                            keyBuffer, derivedKeyByteLength)
            }
        }

        guard derivationStatus == kCCSuccess else { throw .encryptionFailed }
        return derivedKeyData
    }
}

enum OTPType: Equatable, Codable {
    case timeBased(period: Int)
    case hmac(counter: Int)
}

struct BackedUpAccount: Equatable, Codable {

    init(from account: Account) {
        let type: OTPType = {
            switch account.password.timeBased {
            case true: return .timeBased(period: account.password.period)
            case false: return .hmac(counter: account.password.counter)
            }
        }()

        self.algorithm = account.password.algorithm
        self.digits = account.password.digits
        self.secret = account.password.secret
        self.type = type
        self.name = account.name
        self.issuer = account.issuer
        self.id = account.uniqueId
    }

    var account: Account {
        get throws(ExternalDataInteropError) {
            let account = Account(uuid: id)
            account.name = name
            account.issuer = issuer

            guard (6...9).contains(digits) else { throw .invalidData }
            account.password.digits = digits
            account.password.algorithm = algorithm
            account.password.secret = secret

            switch type {
            case .timeBased(let period):
                guard period > 0 else { throw .invalidData }
                account.password.timeBased = true
                account.password.period = period
                account.password.counter = 0
            case .hmac(let counter):
                guard counter >= 0 else { throw .invalidData }
                account.password.timeBased = false
                account.password.counter = counter
                account.password.period = 0
            }

            return account
        }
    }

    let algorithm: Algorithm
    let digits: Int
    let secret: Data
    let type: OTPType

    let name: String?
    let issuer: String?
    let id: UUID
}
