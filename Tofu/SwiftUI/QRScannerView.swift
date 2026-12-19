import Foundation
import SwiftUI

struct QRScannerView: View {

    @State private var hasEncounteredCameraError: Bool = false
    @Environment(\.dismiss) private var dismissAction

    private let accountScannedHandler: (Account) -> Void

    init(accountScannedHandler: @escaping (Account) -> Void) {
        self.accountScannedHandler = accountScannedHandler
    }

    private func dismiss() {
        dismissAction()
    }

    private func handleQRResult(_ result: Result<Account, QRScanningViewController.CameraFailureReason>) {
        switch result {
        case .success(let account):
            accountScannedHandler(account)
            dismiss()
        case .failure:
            hasEncounteredCameraError = true
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .center, spacing: 0.0) {
                    VStack(alignment: .center, spacing: 20.0) {
                        QRScanningView(operationCompleteHandler: handleQRResult)
                            .background(.quaternary.opacity(0.2))
                            .clipShape(.rect(cornerRadius: 20.0, style: .continuous))
                            .aspectRatio(1.0, contentMode: .fill)
                            .frame(width: 300.0, height: 300.0)
                            .overlay(content: { RoundedRectangle(cornerRadius: 20.0)
                                .stroke(.quaternary, lineWidth: 0.5) })
                            .onCondition(hasEncounteredCameraError) {
                                $0.overlay(alignment: .center) {
                                    Text(.qRScanCameraFailedMessage)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                        .padding(20.0)
                                }
                            }
                            .padding(.top, 20.0)

                        Text(.qRScanMessage)
                            .multilineTextAlignment(.center)

                        Spacer(minLength: 0.0)
                    }
                    .frame(width: 300.0)
                    .padding(.horizontal, 20.0)
                }
                .frame(maxWidth: .infinity) // This is so the scroll bars are at the edge in landscape.
            }
            .navigationTitle(.qRScanTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: dismiss, label: {
                        Label(.cancelButtonTitle, systemImage: "xmark")
                    })
                }
            }
        }
    }
}
