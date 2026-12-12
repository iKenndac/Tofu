import UIKit
import AVFoundation
import SwiftUI

struct QRScanningView: UIViewControllerRepresentable {

    let operationCompleteHandler: (Result<Account, QRScanningViewController.CameraFailureReason>) -> Void

    func makeUIViewController(context: UIViewControllerRepresentableContext<QRScanningView>) -> UIViewController {
        let controller = QRScanningViewController()
        controller.adjustZoomForTinyCodes = false // These will be on computer screens.
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: UIViewControllerRepresentableContext<QRScanningView>) {
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator(owner: self)
    }

    // This acts as delegate to the QRScanningViewController.
    final class Coordinator: NSObject, QRScanningDelegate {

        let owner: QRScanningView

        init(owner: QRScanningView) {
            self.owner = owner
        }

        func qrScanning(_ scanning: QRScanningViewController, didFindAccount account: Account, fromRawString qrString: String) {
            owner.operationCompleteHandler(.success(account))
            scanning.stopScanning()
        }

        func qrScanning(_ scanning: QRScanningViewController, didFailWithError error: QRScanningViewController.CameraFailureReason) {
            owner.operationCompleteHandler(.failure(error))
            scanning.stopScanning()
        }
    }
}

protocol QRScanningDelegate: AnyObject {
    func qrScanning(_ scanning: QRScanningViewController, didFindAccount account: Account, fromRawString qrString: String)
    func qrScanning(_ scanning: QRScanningViewController, didFailWithError error: QRScanningViewController.CameraFailureReason)
}

class QRScanningViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {

    private var captureSession = AVCaptureSession()
    private var videoPreviewLayer: AVCaptureVideoPreviewLayer?

    weak var delegate: QRScanningDelegate?

    private let supportedCodeTypes: [AVMetadataObject.ObjectType] = [.upce, .code39, .code39Mod43, .code93, .code128,
                                                                     .ean8, .ean13, .aztec, .pdf417, .itf14, .dataMatrix, .interleaved2of5, .qr]

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        videoPreviewLayer?.frame = view.layer.bounds
        updateVideoPreviewOrientation()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        updateVideoPreviewOrientation()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        view.backgroundColor = .clear
        if !isScanning {
            startScanning()
        }
    }

    private func updateVideoPreviewOrientation() {
        guard let connection = videoPreviewLayer?.connection, connection.isVideoOrientationSupported else { return }
        switch (UIDevice.current.orientation) {
        case .portrait: connection.videoOrientation = .portrait
        case .landscapeRight: connection.videoOrientation = .landscapeLeft
        case .landscapeLeft: connection.videoOrientation = .landscapeRight
        case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
        default: connection.videoOrientation = .portrait
        }
    }

    // MARK: - Public API

    enum CameraFailureReason: Error {
        case noDevicesFound
        case failedToStartDevice
    }

    private(set) var failureReason: CameraFailureReason? {
        didSet {
            if let failureReason {
                delegate?.qrScanning(self, didFailWithError: failureReason)
            }
        }
    }

    /// If set to `true` (the default), the camera will be zoomed in to help the user scan small codes.
    var adjustZoomForTinyCodes: Bool = true

    func startScanning() {
        view.clipsToBounds = true

        guard captureSession.inputs.isEmpty else {
            let session = captureSession
            DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
            return
        }

        // Get the back-facing camera for capturing videos
        let deviceDiscoverySession = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .back)

        guard let captureDevice = deviceDiscoverySession.devices.first else {
            failureReason = .noDevicesFound
            return
        }

        do {
            try captureDevice.lockForConfiguration()

            if captureDevice.isFocusPointOfInterestSupported {
                captureDevice.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
            }

            if captureDevice.isAutoFocusRangeRestrictionSupported {
                captureDevice.autoFocusRangeRestriction = .near
            }

            captureDevice.unlockForConfiguration()
        } catch let e {
            // Being unable to capture the device for config isn't a failable problem - some devices don't have AF etc.
            NSLog("Exception thrown when trying to configure iOS camera: \(e)")
        }

        do {
            // Get an instance of the AVCaptureDeviceInput class using the previous device object.
            let input = try AVCaptureDeviceInput(device: captureDevice)

            // Set the input device on the capture session.
            captureSession.addInput(input)

            // Initialize a AVCaptureMetadataOutput object and set it as the output device to the capture session.
            let captureMetadataOutput = AVCaptureMetadataOutput()
            captureSession.addOutput(captureMetadataOutput)

            // Set delegate and use the default dispatch queue to execute the call back
            captureMetadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            captureMetadataOutput.metadataObjectTypes = supportedCodeTypes

            if adjustZoomForTinyCodes {
                do {
                    // Newer iPhones have a longer minimum focus distance than older ones, so we need to zoom
                    // in a bit in order to make the QR code large enough in the frame when it's in focus.
                    let zoomFactor = try zoomFactorForQRCodeOfSize(minimumCodeSize: 25.0, in: captureDevice)
                    try captureDevice.lockForConfiguration()
                    captureDevice.videoZoomFactor = CGFloat(zoomFactor)
                    captureDevice.unlockForConfiguration()
                } catch {
                    NSLog("Setting the zoom factor got error: \(error)")
                }
            }

        } catch {
            failureReason = .failedToStartDevice
        }

        // Initialize the video preview layer and add it as a sublayer to the viewPreview view's layer.
        let videoLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        videoLayer.videoGravity = AVLayerVideoGravity.resizeAspectFill
        videoLayer.frame = view.layer.bounds
        view.layer.addSublayer(videoLayer)
        videoPreviewLayer = videoLayer

        // Start video capture.
        let session = captureSession
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func stopScanning() {
        captureSession.stopRunning()
    }

    var isScanning: Bool {
        return captureSession.isRunning
    }

    // MARK: - QR Output Delegate

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {

        guard presentedViewController == nil, // Not presenting an error alert
              metadataObjects.count > 0,
              let metadataObject = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              metadataObject.type == .qr,
              let urlString = metadataObject.stringValue else { return }

        playBeep()

        guard let url = URL(string: urlString), let account = Account(url: url) else {
            let alert = UIAlertController(title: Localizable.qRScanFailedTitle,
                                          message: Localizable.qRScanFailedMessage,
                                          preferredStyle: .alert)
            alert.addAction(.init(title: Localizable.oKButtonTitle, style: .default))
            present(alert, animated: true)
            return
        }

        output.setMetadataObjectsDelegate(nil, queue: nil)
        delegate?.qrScanning(self, didFindAccount: account, fromRawString: urlString)
    }

    private var player: AVAudioPlayer?
    private var haptic: UIImpactFeedbackGenerator?

    private func playBeep() {
        do {
            if let beepUrl = Bundle.main.url(forResource: "beep", withExtension: "mp3") {
                player = try AVAudioPlayer(contentsOf: beepUrl)
                player?.volume = 1.0
                player?.play()
            }
        } catch _ {}

        haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic?.prepare()
        haptic?.impactOccurred()
    }

    // MARK: - Zoom Level Calculations

    private enum ZoomFactorError : Error {
        case minimumFocusDistanceUnknown
        case noAdjustmentRequired
    }

      /// Calculate a suggested zoom factor for scanning QR codes using the given capture device.
      ///
      /// - Parameters:
      ///   - minimumCodeSize: The smallest QR code size we're likely to encounter, in mm.
      ///   - device: The capture device for which to calculate the zoom factor.
      ///
      /// - Returns: Returns the suggested zoom factor.
      /// - Throws: Throws a `ZoomFactorError` if the calculation can't be performed.
    private func zoomFactorForQRCodeOfSize(minimumCodeSize: Float, in device: AVCaptureDevice) throws -> Float {
        // This code is based on this Stack Overflow answer: https://stackoverflow.com/a/74888702

        let deviceMinimumFocusDistance = Float(device.minimumFocusDistance)
        guard deviceMinimumFocusDistance != -1 else {
            throw ZoomFactorError.minimumFocusDistanceUnknown
        }

        // Set an inital square rect of interest that is 100% of the view's shortest side. This means that the region
        // of interest will appear in the same spot regardless of whether the app starts in portrait or landscape.
        let formatDimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let rectOfInterestWidth = Double(formatDimensions.height) / Double(formatDimensions.width)

        let deviceFieldOfView = device.activeFormat.videoFieldOfView
        let minimumSubjectDistanceForCode = self.minimumSubjectDistanceForCode(fieldOfView: deviceFieldOfView,
                                                                               minimumCodeSize: minimumCodeSize,
                                                                               previewFillPercentage: Float(rectOfInterestWidth))

        guard minimumSubjectDistanceForCode < deviceMinimumFocusDistance else {
            throw ZoomFactorError.noAdjustmentRequired
        }

        return deviceMinimumFocusDistance / minimumSubjectDistanceForCode
    }

    private func minimumSubjectDistanceForCode(fieldOfView: Float, minimumCodeSize: Float, previewFillPercentage: Float) -> Float {
        // Given the camera horizontal field of view, we can compute the distance (mm) to make a QR code of
        // minimumCodeSize (mm) fill the previewFillPercentage.
        let radians = (fieldOfView / 2.0) * .pi / 180.0
        let filledCodeSize = minimumCodeSize / previewFillPercentage
        return filledCodeSize / tan(radians)
    }
}
