import CoreLocation
import SwiftUI

/// The location detail screen, stateless: the worksite, where the user is relative to it, how
/// tracking is running, the map (Always access only), and the last clock events.
struct LocationDetailContentView: View {
    let uiState: LocationUiState
    let onManageWorksites: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.medium) {
                if let worksite = uiState.activeWorkLocation {
                    details(for: worksite)
                } else {
                    noWorksite
                }
            }
            .padding(Theme.Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Palette.background)
    }

    private var noWorksite: some View {
        VStack(spacing: Theme.Spacing.medium) {
            Text(LocalizedStringResource("location.detail.noLocation"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.secondaryText)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(AccessibilityID.Location.detailEmpty)
            manageButton
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func details(for worksite: WorkLocation) -> some View {
        Text(worksite.name)
            .font(Theme.Typography.screenTitle)
            .foregroundStyle(Theme.Palette.primaryText)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(AccessibilityID.Location.detailName)
        if let address = worksite.address {
            Text(address)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.secondaryText)
        }

        ProximityStatusRow(proximity: uiState.proximity)
        if let distance = uiState.distanceMeters {
            Text(LocalizedStringResource("location.detail.distance \(DistanceFormatter.format(meters: distance))"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityIdentifier(AccessibilityID.Location.detailDistance)
        }
        Text(trackingText)
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.primaryText)
            .accessibilityIdentifier(AccessibilityID.Location.detailTracking)

        if uiState.canShowMap {
            WorkLocationMapView(
                name: worksite.name,
                coordinate: CLLocationCoordinate2D(latitude: worksite.latitude, longitude: worksite.longitude),
                radiusMeters: worksite.radiusMeters
            )
        } else {
            MapLockedNoticeView()
        }

        clockRows

        if uiState.isApproximateOnly { LocationNoticeView(kind: .approximate) }
        if uiState.isDegraded { LocationNoticeView(kind: .degraded) }

        manageButton
    }

    @ViewBuilder
    private var clockRows: some View {
        if let clockIn = uiState.record.lastClockIn {
            Text(LocalizedStringResource("location.detail.lastClockIn \(clockIn.formatted(date: .abbreviated, time: .shortened))"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityIdentifier(AccessibilityID.Location.detailLastClockIn)
        } else {
            Text(LocalizedStringResource("location.detail.noClockIn"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityIdentifier(AccessibilityID.Location.detailLastClockIn)
        }
        if let clockOut = uiState.detailClockOut {
            Text(LocalizedStringResource("location.detail.lastClockOut \(clockOut.formatted(date: .abbreviated, time: .shortened))"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityIdentifier(AccessibilityID.Location.detailLastClockOut)
        }
    }

    private var manageButton: some View {
        Button(action: onManageWorksites) {
            Text(LocalizedStringResource("location.detail.manageWorksites"))
                .font(Theme.Typography.body)
                .frame(minHeight: Theme.Size.minTapTarget)
        }
        .buttonStyle(.bordered)
        .tint(Theme.Palette.accentText)
        .accessibilityIdentifier(AccessibilityID.Location.detailManageWorksites)
    }

    private var trackingText: LocalizedStringResource {
        switch uiState.trackingDisplay {
        case .off: LocalizedStringResource("location.tracking.off")
        case .whileAppOpen: LocalizedStringResource("location.tracking.whileAppOpen")
        case .on: LocalizedStringResource("location.tracking.on")
        }
    }
}

#if DEBUG
#Preview("Light") {
    NavigationStack { LocationDetailContentView(uiState: .previewAlways, onManageWorksites: {}) }
}

#Preview("Dark") {
    NavigationStack { LocationDetailContentView(uiState: .previewAlways, onManageWorksites: {}) }
        .preferredColorScheme(.dark)
}

#Preview("Light, While Using") {
    NavigationStack { LocationDetailContentView(uiState: .previewWhenInUse, onManageWorksites: {}) }
}

#Preview("Dark, no worksite") {
    NavigationStack { LocationDetailContentView(uiState: .previewNoWorksite, onManageWorksites: {}) }
        .preferredColorScheme(.dark)
}

#Preview("Large text") {
    NavigationStack { LocationDetailContentView(uiState: .previewWhenInUse, onManageWorksites: {}) }
        .dynamicTypeSize(.accessibility3)
}
#endif
