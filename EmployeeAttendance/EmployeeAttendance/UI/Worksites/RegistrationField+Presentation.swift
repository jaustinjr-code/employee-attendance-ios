import Foundation

extension RegistrationField {
    /// The message shown (and announced) when this field has an error.
    var message: LocalizedStringResource {
        switch self {
        case .name: LocalizedStringResource("worksites.error.nameRequired")
        case .address: LocalizedStringResource("worksites.error.addressRequired")
        case .location: LocalizedStringResource("worksites.error.locationRequired")
        }
    }
}
