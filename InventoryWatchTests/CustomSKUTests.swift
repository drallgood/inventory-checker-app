import Foundation
import Testing
@testable import InventoryWatch

private final class CustomSKUStubProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedURL: URL?

    static var capturedURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return storedURL
    }

    static func reset() {
        lock.lock()
        storedURL = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.storedURL = request.url
        Self.lock.unlock()

        let json = """
        {"body":{"stores":[{"storeName":"Apple Test","storeNumber":"R001","city":"Testville","state":"CA","partsAvailability":{"p1":{"partNumber":"MQD83LL/A","pickupDisplay":"available","messageTypes":{"regular":{"storePickupQuote":"Today"}}}}}]}}
        """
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
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct CustomSKUTests {
    @Test func customSkuOnlySearchQueriesPartNumberWithoutCatalog() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CustomSKUStubProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        CustomSKUStubProtocol.reset()

        let model = FulfillmentModel(session: session)
        let search = SearchConfiguration(
            family: .other,
            token: "",
            countryCode: "US",
            storeNumber: "R001",
            customSku: "MQD83LL/A",
            customSkuNickname: "Apple TV 4K"
        )

        let result = try await model.fetchInventory(searches: [search])

        let url = try #require(CustomSKUStubProtocol.capturedURL)
        #expect(url.absoluteString.contains("parts.0=MQD83LL/A"), "query should include the custom part number")
        #expect(url.absoluteString.contains("parts.1=") == false, "no catalog SKUs should be queried")

        let searchResult = try #require(result.searchResults.first)
        let parts = searchResult.availableParts.flatMap { $0.1 }
        #expect(parts.contains { $0.partNumber == "MQD83LL/A" && $0.partName == "Apple TV 4K" })
    }

    @Test func customSkuAlongsideCatalogFamilyIsQueried() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CustomSKUStubProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        CustomSKUStubProtocol.reset()

        let model = FulfillmentModel(session: session)
        let search = SearchConfiguration(
            family: .watch,
            token: "apple-watch",
            countryCode: "US",
            storeNumber: "R001",
            customSku: "MQD83LL/A",
            customSkuNickname: "Apple TV 4K"
        )

        let result = try await model.fetchInventory(searches: [search])

        let url = try #require(CustomSKUStubProtocol.capturedURL)
        #expect(url.absoluteString.contains("=MQD83LL/A"), "custom part should be queried")
        let partCount = url.absoluteString.components(separatedBy: "parts.").count - 1
        #expect(partCount > 1, "catalog SKUs should be queried alongside the custom part")

        let searchResult = try #require(result.searchResults.first)
        let parts = searchResult.availableParts.flatMap { $0.1 }
        #expect(parts.contains { $0.partNumber == "MQD83LL/A" && $0.partName == "Apple TV 4K" })
    }
}
