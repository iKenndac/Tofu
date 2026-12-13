import XCTest
@testable import Tofu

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

    func testExportRoundTrip() throws {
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
        let encryptedAccounts = try interop.encryptedData(for: sourceAccounts, with: "12345678")
        let decryptedAccounts = try interop.decryptAccounts(from: encryptedAccounts, with: "12345678")
        XCTAssertEqual(sourceAccounts, decryptedAccounts)
        XCTAssertThrowsError(try interop.decryptAccounts(from: encryptedAccounts, with: "87654321"))
    }
}

/// Regression tests for opening a migration archive that isn't in our own sandbox, i.e. the
/// "save to Files, then tap the file" migration route reported in issue #154.
final class MigrationArchiveFileAccessTests: XCTestCase {

    /// Builds a valid Tofu 1-style archive in a temporary directory, which stands in for a file
    /// handed to us by the Files app (outside our sandbox, so security-scoped).
    private func makeArchive() throws -> URL {
        let interop = ExternalDataInterop()
        let account = Account()
        account.name = "Test"
        account.issuer = "Xcode"
        account.password.secret = Data(base32Encoded: "JBSWY3DPEHPK3PXP")!
        account.password.timeBased = true

        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "Tofu Account Migration Data.tofumigration", directoryHint: .notDirectory)
        try interop.encryptedData(for: [account], with: "123456").write(to: url)
        return url
    }

    /// The archive a user saved to Files must be recognised, so the passcode UI appears.
    func testArchiveOutsideSandboxIsRecognised() throws {
        let url = try makeArchive()
        XCTAssertTrue(ExternalDataInterop.appearsToBeValidMigrationDocument(at: url),
                      "A valid migration archive opened from Files must not be reported as invalid.")
    }

    /// Reading via the security-scoped helper must produce the same bytes as a plain read.
    func testSecurityScopedReadReturnsArchiveContents() throws {
        let url = try makeArchive()
        let direct = try Data(contentsOf: url)
        let scoped = url.withSecurityScopedAccess { url -> Data? in try? Data(contentsOf: url) }
        XCTAssertEqual(scoped, direct)
    }

    /// A non-migration file must still be rejected, so the Inbox route can't misfire.
    func testNonArchiveIsRejected() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).tofumigration")
        try Data("not an archive".utf8).write(to: url)
        XCTAssertFalse(ExternalDataInterop.appearsToBeValidMigrationDocument(at: url))
    }
}
