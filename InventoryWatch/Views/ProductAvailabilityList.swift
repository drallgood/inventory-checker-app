//
//  ProductAvailabilityList.swift
//  InventoryWatch
//

import SwiftUI

struct ProductAvailabilityList: View {
    let country: Country
    let token: String
    let emptyTokenMessage: String
    let skuData: SKUData?
    let availableSkus: Set<String>
    let pickupInfo: [String: (count: Int, quote: String?)]
    let preferredSKUs: Set<String>
    let customSku: String?
    let customSkuNickname: String?
    let productURL: (String) -> URL?
    let categoryURL: () -> URL?
    let showPDPPreview: Bool
    @AppStorage("useLargeText") private var useLargeText: Bool = false

    private var effectiveCustomSku: String? {
        guard let trimmed = customSku?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false else { return nil }
        return trimmed
    }

    private func displayName(for partNumber: String, in data: SKUData) -> String {
        if let name = data.productName(forSKU: partNumber) { return name }
        if partNumber == effectiveCustomSku, let nickname = customSkuNickname, nickname.isEmpty == false {
            return nickname
        }
        return partNumber
    }

    private func filteredSKUs(in data: SKUData) -> [String] {
        let effectivePreferred = preferredSKUs.intersection(data.orderedSKUs)
        var skus = data.orderedSKUs
        if let custom = effectiveCustomSku, skus.contains(custom) == false {
            skus.append(custom)
        }
        return skus.filter { sku in
            let isAvailable = availableSkus.contains(sku)
            if sku == effectiveCustomSku { return isAvailable }
            if effectivePreferred.isEmpty { return isAvailable }
            return isAvailable && effectivePreferred.contains(sku)
        }
    }

    var body: some View {
        let productFont = useLargeText ? Font.title.weight(.medium) : Font.body.weight(.medium)

        let data = skuData ?? effectiveCustomSku.map {
            SKUData(orderedSKUs: [$0], lookup: [customSkuNickname ?? $0: $0])
        }

        if token.isEmpty && effectiveCustomSku == nil {
            Text(emptyTokenMessage)
                .foregroundColor(.secondary)
        } else if let data {
            let filtered = filteredSKUs(in: data)
            if filtered.isEmpty {
                Text("No models available in-store.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(filtered, id: \.self) { partNumber in
                    let name = displayName(for: partNumber, in: data)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(name)
                                .font(productFont)
                            Spacer()
                        }
                        if showPDPPreview, let preview = productURL(partNumber)?.absoluteString {
                            Text(preview)
                                .font(useLargeText ? .caption : .caption2)
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                        if let info = pickupInfo[partNumber] {
                            let countText = info.count == 1 ? "1 store" : "\(info.count) stores"
                            let quoteText = info.quote ?? "Available for pickup"
                            Text("Pickup: \(quoteText) • \(countText)")
                                .font(useLargeText ? .caption : .caption2)
                                .foregroundColor(.green)
                        } else {
                            Text("Pickup: Unavailable")
                                .font(useLargeText ? .caption : .caption2)
                                .foregroundColor(.secondary)
                        }
                        Button(action: {
                            if let url = productURL(partNumber) {
                                NSWorkspace.shared.open(url)
                            } else if let url = categoryURL() {
                                NSWorkspace.shared.open(url)
                            }
                        }) {
                            Text("Order Online")
                                .font(useLargeText ? .caption : .caption2)
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .padding(.vertical, 2)
                }
            }
        } else {
            Text("No SKUs available")
                .foregroundColor(.secondary)
        }
    }
}