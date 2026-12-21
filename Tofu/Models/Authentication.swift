import Foundation
import LocalAuthentication

enum Authentication {
    static func authenticate() async throws -> Bool {
        let context = LAContext()

        return try await context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: String(localized: "QRCodeAuthenticationReason")
        )
    }
}
