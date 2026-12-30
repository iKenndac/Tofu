import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRCodeGenerator {
    static func image(for url: URL) -> CIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"

        return filter.outputImage?.transformed(
            by: CGAffineTransform(scaleX: 10, y: 10)
        )
    }
}
