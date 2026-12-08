import Foundation

/// The worksite list: every registered worksite, which one is active, and a switch awaiting the
/// user's confirmation (W1, W2).
struct WorksitesUiState: Equatable {
    var worksites: [WorkLocation] = []
    var activeId: String?
    /// Whether the active worksite is currently clocked in. Gates the switch confirmation (W2).
    var activeClockedIn = false
    /// A switch the user asked for while clocked in, waiting on their answer.
    var pendingSwitch: PendingSwitch?
    /// A removal the user asked for, waiting on their answer (WCAG 3.3.4: confirm before deleting).
    var pendingRemoval: PendingRemoval?

    var activeWorksite: WorkLocation? { worksites.first { $0.id == activeId } }

    struct PendingRemoval: Equatable {
        let id: String
        let name: String
    }

    /// A request to make `targetId` active that clocks the user out of `currentName` first.
    struct PendingSwitch: Equatable {
        let targetId: String
        let currentName: String
        let targetName: String
    }
}
