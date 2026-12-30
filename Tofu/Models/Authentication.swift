import Foundation
import LocalAuthentication

enum DeviceAutheticationError: Error {
    case notAvailable
    case failed
    case cancelled
}

struct DeviceAuthentication {

    static func authenticateOwner(with reason: String) async throws(DeviceAutheticationError) {
        let context = LAContext()
        var error: NSError? = nil

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw .notAvailable
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if !success { throw DeviceAutheticationError.failed }
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel, .appCancel: throw .cancelled
            default: throw .failed
            }
        } catch {
            throw .failed
        }
    }
}
