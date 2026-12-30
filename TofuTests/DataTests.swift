import XCTest
import CryptoKit
@testable import Tofu

extension XCTestCase {
    func url(for fileName: String, extension fileExtension: String) throws -> URL {
        guard let url = Bundle(for: type(of: self)).url(forResource: fileName, withExtension: fileExtension) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return url
    }

    func data(for fileName: String, extension fileExtension: String) throws -> Data {
        return try Data(contentsOf: try url(for: fileName, extension: fileExtension))
    }
}

class DataTests: XCTestCase {
    func testInitBase32Encoded() {
        let examples: [(encoded: String, decoded: String)] = [
            ("", ""),
            ("MY======", "f"),
            ("MZXQ====", "fo"),
            ("MZXW6===", "foo"),
            ("MZXW6YQ=", "foob"),
            ("MZXW6YTB", "fooba"),
            ("MZXW6YTBOI======", "foobar"),
            ("MY", "f"),
            ("MZXQ", "fo"),
            ("MZXW6", "foo"),
            ("MZXW6YQ", "foob"),
            ("MZXW6YTB", "fooba"),
            ("MZXW6YTBOI", "foobar"),
            ("mzxw6ytboi", "foobar"),
        ]
        
        for example in examples {
            let actual = Data(base32Encoded: example.encoded)
            let expected = example.decoded.data(using: .ascii)

            XCTAssertEqual(actual, expected)
        }
        
        XCTAssertNil(Data(base32Encoded: "1")) // Invalid character
        XCTAssertNil(Data(base32Encoded: "A")) // Invalid length
        XCTAssertNil(Data(base32Encoded: "AAA"))
        XCTAssertNil(Data(base32Encoded: "AAAAAA"))
        XCTAssertNil(Data(base32Encoded: "MY==")) // Invalid padding
        XCTAssertNil(Data(base32Encoded: "MY====="))
        XCTAssertNil(Data(base32Encoded: "MZXW6Y==="))
    }

    func testMigrationRoundTrip() throws {
        let interop = ExternalDataInterop()

        let account1 = Account()
        account1.name = "Test"
        account1.issuer = "Xcode"
        account1.password.algorithm = .sha1
        account1.password.secret = Data(base32Encoded: "aaaaaaa")!
        account1.password.timeBased = true
        account1.password.period = 30
        account1.password.digits = 6

        let account2 = Account()
        account2.name = "Test 2"
        account2.issuer = "Xcode"
        account2.password.algorithm = .sha1
        account2.password.secret = Data(base32Encoded: "bbbbbbb")!
        account2.password.timeBased = true
        account2.password.period = 30
        account2.password.digits = 6

        XCTAssertNotEqual(account1, account2)

        let sourceAccounts: [Account] = [account1, account2]
        let encryptedAccounts = try interop.encryptedMigrationData(for: sourceAccounts, with: "12345678")
        let decryptedAccounts = try interop.decryptAccounts(fromMigrationData: encryptedAccounts, with: "12345678")
        XCTAssertEqual(sourceAccounts, decryptedAccounts)
        XCTAssertThrowsError(try interop.decryptAccounts(fromMigrationData: encryptedAccounts, with: "87654321"))
    }

    func testMigrationImport() throws {
        let url = try url(for: "Tofu 1.12 Account Migration Data", extension: "tofumigration")
        let data = try data(for: "Tofu 1.12 Account Migration Data", extension: "tofumigration")
        XCTAssert(ExternalDataInterop.appearsToBeValidMigrationDocument(at: url))

        let interop = ExternalDataInterop()
        XCTAssertThrowsError(try interop.decryptAccounts(fromMigrationData: data, with: "123456"), "", {
            guard let error = try? XCTUnwrap($0 as? CryptoKitError) else { XCTFail("Wrong error type"); return }
            XCTAssert(error == .authenticationFailure)
        })

        let accounts = try interop.decryptAccounts(fromMigrationData: data, with: "123123")
        XCTAssert(accounts.count == 6)

        XCTAssertEqual(accounts.compactMap({ $0.issuer }), [
            "Amazon", "Cloudflare", "Fastmail", "GitHub", "Google", "Twitch"
        ])

        XCTAssertEqual(accounts.compactMap({ $0.name }), [
            "jeff@amazon.com", "matthew@cloudflare.com", "bron@fastmail.com", "jay@github.com", "sundar@gmail.com", "dan@twitch.tv"
        ])

        XCTAssertEqual(accounts.map({ $0.password.secret }), [
            Data(base32Encoded: "aa"), Data(base32Encoded: "cc"), Data(base32Encoded: "ff"), Data(base32Encoded: "gg"),
            Data(base32Encoded: "gg"), Data(base32Encoded: "tt")
        ])

        XCTAssertEqual(Set(accounts.map({ $0.password.timeBased })), Set([true]))
        XCTAssertEqual(Set(accounts.map({ $0.password.period })), Set([30]))
        XCTAssertEqual(Set(accounts.map({ $0.password.algorithm })), Set([.sha1]))
    }

    func testBackupRoundTrip() throws {
        let interop = ExternalDataInterop()

        let account1 = Account()
        account1.name = "Test"
        account1.issuer = "Xcode"
        account1.password.algorithm = .sha1
        account1.password.secret = Data(base32Encoded: "aaaaaaa")!
        account1.password.timeBased = true
        account1.password.period = 30
        account1.password.digits = 6

        let account2 = Account()
        account2.name = "Test 2"
        account2.issuer = "Xcode"
        account2.password.algorithm = .sha1
        account2.password.secret = Data(base32Encoded: "bbbbbbb")!
        account2.password.timeBased = true
        account2.password.period = 30
        account2.password.digits = 6

        XCTAssertNotEqual(account1, account2)

        let sourceAccounts: [Account] = [account1, account2]
        let encryptedAccounts = try interop.encryptedBackupData(for: sourceAccounts, with: "12345678")
        let decryptedAccounts = try interop.decryptAccounts(fromBackupData: encryptedAccounts, with: "12345678")
        XCTAssertEqual(sourceAccounts, decryptedAccounts)
        XCTAssertThrowsError(try interop.decryptAccounts(fromBackupData: encryptedAccounts, with: "87654321"))
    }

    func testBackupImport() throws {
        let url = try url(for: "Tofu 2.1 Backup", extension: "tofubackup")
        let data = try data(for: "Tofu 2.1 Backup", extension: "tofubackup")
        XCTAssert(ExternalDataInterop.appearsToBeValidBackupDocument(at: url))

        let interop = ExternalDataInterop()
        XCTAssertThrowsError(try interop.decryptAccounts(fromBackupData: data, with: "123456"), "", {
            guard let error = try? XCTUnwrap($0 as? ExternalDataInteropError) else { XCTFail("Wrong error type"); return }
            XCTAssert(error == .encryptionFailed)
        })

        let accounts = try interop.decryptAccounts(fromBackupData: data, with: "123123")
        XCTAssert(accounts.count == 6)

        XCTAssertEqual(accounts.compactMap({ $0.issuer }), [
            "Amazon", "Cloudflare", "Fastmail", "GitHub", "Google", "Twitch"
        ])

        XCTAssertEqual(accounts.compactMap({ $0.name }), [
            "jeff@amazon.com", "matthew@cloudflare.com", "bron@fastmail.com", "jay@github.com", "sundar@gmail.com", "dan@twitch.tv"
        ])

        XCTAssertEqual(accounts.map({ $0.password.secret }), [
            Data(base32Encoded: "aa"), Data(base32Encoded: "cc"), Data(base32Encoded: "ff"), Data(base32Encoded: "gg"),
            Data(base32Encoded: "gg"), Data(base32Encoded: "tt")
        ])

        XCTAssertEqual(Set(accounts.map({ $0.password.timeBased })), Set([true]))
        XCTAssertEqual(Set(accounts.map({ $0.password.period })), Set([30]))
        XCTAssertEqual(Set(accounts.map({ $0.password.algorithm })), Set([.sha1]))
    }

    func testBase32EncodedString() {
        let examples: [(decoded: String, encoded: String)] = [
            ("", ""),
            ("f", "MY"),
            ("fo", "MZXQ"),
            ("foo", "MZXW6"),
            ("foob", "MZXW6YQ"),
            ("fooba", "MZXW6YTB"),
            ("foobar", "MZXW6YTBOI"),
        ]

        for example in examples {
            let data = Data(example.decoded.utf8)
            XCTAssertEqual(data.base32EncodedString(), example.encoded)
        }
    }
}
