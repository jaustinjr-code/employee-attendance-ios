import CoreLocation
import MapKit
import Testing
@testable import EmployeeAttendance

@MainActor
struct AddressLookupTests {
    // MARK: Formatting and error mapping

    @Test func aLineJoinsTheNonBlankPartsAndDropsTheRest() {
        #expect(AddressLookupFormatting.line(["1 Main St", nil, "  ", "Springfield", "IL"]) == "1 Main St, Springfield, IL")
        #expect(AddressLookupFormatting.line([nil, ""]) == nil)
        #expect(AddressLookupFormatting.line([]) == nil)
    }

    @Test func aStreetLineNeedsEitherPart() {
        #expect(AddressLookupFormatting.streetLine(subThoroughfare: "1", thoroughfare: "Main St") == "1 Main St")
        #expect(AddressLookupFormatting.streetLine(subThoroughfare: nil, thoroughfare: "Main St") == "Main St")
        #expect(AddressLookupFormatting.streetLine(subThoroughfare: nil, thoroughfare: nil) == nil)
    }

    @Test func errorsMapOntoTheLookupErrors() {
        #expect(AddressLookupFormatting.map(CancellationError()) == .cancelled)
        #expect(AddressLookupFormatting.map(URLError(.cancelled)) == .cancelled)
        #expect(AddressLookupFormatting.map(CLError(.geocodeCanceled)) == .cancelled)
        #expect(AddressLookupFormatting.map(CLError(.geocodeFoundNoResult)) == .noResult)
        #expect(AddressLookupFormatting.map(CLError(.network)) == .network)
        #expect(AddressLookupFormatting.map(MKError(.placemarkNotFound)) == .noResult)
        #expect(AddressLookupFormatting.map(MKError(.loadingThrottled)) == .network)
        #expect(AddressLookupFormatting.map(URLError(.notConnectedToInternet)) == .network)
        #expect(AddressLookupFormatting.map(AddressLookupError.noResult) == .noResult)
    }

    // MARK: PlatformAddressGeocoder, without the network

    @Test func aBlankQueryThrowsNoResultWithoutALookup() async {
        let geocoder = PlatformAddressGeocoder()
        for query in ["", "   ", "\n"] {
            do {
                _ = try await geocoder.geocode(query)
                Issue.record("expected noResult for \(query.debugDescription)")
            } catch {
                #expect(error == .noResult)
            }
        }
    }

    // MARK: Autocomplete, without the network

    @Test func aBiasBuildsARegionCenteredOnTheCoordinate() {
        let region = AddressSearchBias(latitude: 37, longitude: -122, radiusMeters: 1_000).region
        #expect(region.center.latitude == 37)
        #expect(region.center.longitude == -122)
        #expect(region.span.latitudeDelta > 0)
    }

    @Test func aShortQueryNeverSearchesAndLeavesNoSuggestions() {
        let autocomplete = MapKitAddressAutocomplete(clock: ContinuousClock(), debounce: .seconds(3_600))
        autocomplete.updateQuery("ab", near: nil)
        autocomplete.updateQuery("  a  ", near: AddressSearchBias(latitude: 1, longitude: 2))
        #expect(autocomplete.currentSuggestions.isEmpty)
        #expect(autocomplete.isEnabled)
    }

    @Test func clearPublishesAnEmptyListAndCancelsThePendingSearch() {
        // The hour-long debounce means the search can never start during the test.
        let autocomplete = MapKitAddressAutocomplete(clock: ContinuousClock(), debounce: .seconds(3_600))
        autocomplete.updateQuery("1 infinite loop", near: nil)
        autocomplete.clear()
        #expect(autocomplete.currentSuggestions.isEmpty)
    }

    @Test func anUnknownSuggestionResolvesToNoResult() async {
        let autocomplete = MapKitAddressAutocomplete()
        do {
            _ = try await autocomplete.resolve(AddressSuggestion(id: "0-0", title: "x", subtitle: ""))
            Issue.record("expected noResult")
        } catch {
            #expect(error == .noResult)
        }
    }

    @Test func autocompleteDoesNotLeakWithAPendingSearch() async {
        weak var weakAutocomplete: MapKitAddressAutocomplete?
        do {
            let autocomplete = MapKitAddressAutocomplete(clock: ContinuousClock(), debounce: .seconds(3_600))
            autocomplete.updateQuery("1 infinite loop", near: nil)
            weakAutocomplete = autocomplete
        }
        await quiesce()
        #expect(weakAutocomplete == nil)
    }

    // MARK: Fakes follow the contract

    @Test func theGeocoderFakeThrowsNoResultForBlankAndUnknownQueries() async throws {
        let fake = FakeAddressGeocoder()
        fake.points["1 Main St"] = GeocodedPoint(latitude: 1, longitude: 2, formattedAddress: nil)
        #expect(try await fake.geocode(" 1 Main St ").latitude == 1)
        await #expect(throws: AddressLookupError.noResult) { try await fake.geocode("  ") }
        await #expect(throws: AddressLookupError.noResult) { try await fake.geocode("nowhere") }
    }
}
