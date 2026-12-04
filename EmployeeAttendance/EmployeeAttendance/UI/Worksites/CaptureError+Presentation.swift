import Foundation

extension CaptureError {
    var message: LocalizedStringResource {
        switch self {
        case .needsPermission: LocalizedStringResource("worksites.error.needsPermission")
        case .captureFailed: LocalizedStringResource("worksites.error.captureFailed")
        case .captureTimeout: LocalizedStringResource("worksites.error.captureTimeout")
        case .addressNotFound: LocalizedStringResource("worksites.error.addressNotFound")
        case .addressLookupFailed: LocalizedStringResource("worksites.error.addressLookupFailed")
        }
    }
}
