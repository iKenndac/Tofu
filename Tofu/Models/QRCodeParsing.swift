import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import PhotosUI

struct QRCodeScanning {

    enum Success: Hashable, Identifiable {
        case success
        case successWithIssuer(String)

        var id: Self { return self }

        var alertMessage: LocalizedStringKey {
            switch self {
            case .success: return .qRImportSuccessMessage
            case .successWithIssuer(let issuer): return .qRImportSuccessWithIssuerMessage(formatValue: issuer)
            }
        }
    }

    enum Failure: Error, Hashable, Identifiable {
        case imageLoadFailed
        case noQRInImage
        case invalidQRInImage

        var id: Self { return self }

        var alertMessage: LocalizedStringKey {
            switch self {
            case .imageLoadFailed: return .qRImportFailedNotAnImageMessage
            case .noQRInImage: return .qRImportFailedNoQRInImageMessage
            case .invalidQRInImage: return .qRImportFailedInvalidQRInImageMessage
            }
        }
    }

    @concurrent static func parseQRImage(_ image: PhotosPickerItem) async throws(Failure) -> Account {

        guard let data = try? await image.loadTransferable(type: Data.self) else {
            throw .imageLoadFailed
        }

        guard let ciImage = CIImage(data: data) else { throw .imageLoadFailed }
        return try parseQRImage(ciImage)
    }

    static func parseQRImage(_ ciImage: CIImage) throws(Failure) -> Account {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])

        guard let feature = detector?.features(in: ciImage).compactMap({ $0 as? CIQRCodeFeature}).first,
              let message = feature.messageString else {
            throw .noQRInImage
        }

        guard let qrCodeURL = URL(string: message), let account = Account(url: qrCodeURL) else {
            throw .invalidQRInImage
        }

        return account
    }

    static func qrCodeImage(for url: URL) -> CIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        return filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    }
}
