import Foundation
import Testing
@testable import InventoryWatch

private final class NearbyDistanceStubProtocol: URLProtocol {
    static var payload: String = NearbyDistanceStubProtocol.coordinatePayload

    static let coordinatePayload = """
    {"body":{"stores":[
      {"storeName":"Apple Near","storeNumber":"R001","city":"Albuquerque","state":"NM","storelatitude":35.0,"storelongitude":-106.0,"partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}},
      {"storeName":"Apple Far","storeNumber":"R002","city":"El Paso","state":"TX","storelatitude":31.0,"storelongitude":-106.0,"partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}}
    ]}}
    """

    /// No coordinates for the preferred store, only Apple's per-store reported distances.
    static let reportedDistancePayload = """
    {"body":{"stores":[
      {"storeName":"Apple Near","storeNumber":"R002","city":"El Paso","state":"TX","storedistance":5.0,"storeDistanceWithUnit":"5.0 km","partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}},
      {"storeName":"Apple Far","storeNumber":"R003","city":"Sydney","state":"NSW","storedistance":500.0,"storeDistanceWithUnit":"500.0 km","partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}}
    ]}}
    """

    /// Neither coordinates nor reported distances are available.
    static let noDistancePayload = """
    {"body":{"stores":[
      {"storeName":"Apple Near","storeNumber":"R002","city":"El Paso","state":"TX","partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}},
      {"storeName":"Apple Far","storeNumber":"R003","city":"Sydney","state":"NSW","partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}}
    ]}}
    """

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct NearbyDistanceTests {
    private func makeModel(payload: String) -> FulfillmentModel {
        NearbyDistanceStubProtocol.payload = payload
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NearbyDistanceStubProtocol.self]
        return FulfillmentModel(session: URLSession(configuration: configuration))
    }

    private func search(storeNumber: String = "R001", maxDistanceKm: Double) -> SearchConfiguration {
        SearchConfiguration(
            family: .other,
            token: "",
            countryCode: "US",
            storeNumber: storeNumber,
            customSku: "MQD83LL/A",
            customSkuNickname: "Apple TV 4K",
            maxNearbyDistanceKm: maxDistanceKm
        )
    }

    @Test func distanceLimitFiltersOutFarStores() async throws {
        let model = makeModel(payload: NearbyDistanceStubProtocol.coordinatePayload)
        let result = try await model.fetchInventory(searches: [search(maxDistanceKm: 100)])

        let storeNumbers = try #require(result.searchResults.first).availableParts.map { $0.0.storeNumber }
        #expect(storeNumbers == ["R001"], "stores beyond the max distance should be dropped")
    }

    @Test func noDistanceLimitKeepsAllStores() async throws {
        let model = makeModel(payload: NearbyDistanceStubProtocol.coordinatePayload)
        let result = try await model.fetchInventory(searches: [search(maxDistanceKm: 0)])

        let storeNumbers = Set(try #require(result.searchResults.first).availableParts.map { $0.0.storeNumber })
        #expect(storeNumbers == ["R001", "R002"])
    }

    @Test func reportedDistanceFiltersWhenPreferredStoreIsAbsent() async throws {
        let model = makeModel(payload: NearbyDistanceStubProtocol.reportedDistancePayload)
        let result = try await model.fetchInventory(searches: [search(storeNumber: "R001", maxDistanceKm: 100)])

        let storeNumbers = try #require(result.searchResults.first).availableParts.map { $0.0.storeNumber }
        #expect(storeNumbers == ["R002"], "Apple's reported distance should still filter when the selected store is absent")
    }

    @Test func keepsStoresWhenNoDistanceDataIsAvailable() async throws {
        let model = makeModel(payload: NearbyDistanceStubProtocol.noDistancePayload)
        let result = try await model.fetchInventory(searches: [search(storeNumber: "R001", maxDistanceKm: 100)])

        let storeNumbers = Set(try #require(result.searchResults.first).availableParts.map { $0.0.storeNumber })
        #expect(storeNumbers == ["R002", "R003"], "with no distance data at all, nothing should be dropped")
    }

    @Test func haversineDistanceMatchesKnownGreatCircle() {
        let distance = FulfillmentModel.distanceInKm(
            latitude1: 35.0, longitude1: -106.0,
            latitude2: 31.0, longitude2: -106.0
        )
        #expect(abs(distance - 444.8) < 2.0, "expected ~444.8 km, got \(distance)")
    }

    @Test func reportedDistanceConvertsMilesToKilometers() {
        let miles = FulfillmentModel.reportedDistanceInKm(value: 100, unit: "100 mi")
        let km = FulfillmentModel.reportedDistanceInKm(value: 100, unit: "100 km")
        #expect(miles != nil && abs(miles! - 160.9344) < 0.001)
        #expect(km == 100)
        #expect(FulfillmentModel.reportedDistanceInKm(value: 100, unit: nil) == nil)
    }
}
