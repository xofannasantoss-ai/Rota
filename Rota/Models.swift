import Foundation
import SwiftUI

enum ParcelStatus: String, Codable, CaseIterable, Identifiable {
    case unknown = "unknown"
    case inTransit = "in_transit"
    case outForDelivery = "out_for_delivery"
    case delivered = "delivered"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .unknown: "Sem atualização"
        case .inTransit: "Em trânsito"
        case .outForDelivery: "Em rota"
        case .delivered: "Entregue"
        }
    }
    var symbol: String {
        switch self {
        case .unknown: "shippingbox"
        case .inTransit: "arrow.left.arrow.right"
        case .outForDelivery: "truck.box"
        case .delivered: "checkmark.circle"
        }
    }
    var color: Color {
        switch self {
        case .unknown: .secondary
        case .inTransit: .blue
        case .outForDelivery: .orange
        case .delivered: .green
        }
    }
}

struct Movement: Codable, Identifiable, Hashable {
    var id: String { "\(date.timeIntervalSince1970)-\(description)-\(location ?? "")" }
    var date: Date
    var description: String
    var location: String?
}

struct Parcel: Codable, Identifiable, Hashable {
    var id = UUID()
    var code: String
    var name: String
    var carrier: String
    var remoteStatus: ParcelStatus = .unknown
    var manualStatus: ParcelStatus?
    var createdAt = Date()
    var updatedAt: Date?
    var estimatedDelivery: Date?
    var movements: [Movement] = []
    var status: ParcelStatus { manualStatus ?? remoteStatus }
    var title: String { name.isEmpty ? (carrier.isEmpty ? code : carrier) : name }
    var key: String { Self.normalized(code) }
    static func normalized(_ raw: String) -> String {
        raw.uppercased().filter { !$0.isWhitespace }
    }
}

enum ThemeChoice: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: "Sistema"
        case .light: "Claro"
        case .dark: "Escuro"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct LocalData: Codable {
    var parcels: [Parcel] = []
    var hiddenCodes: Set<String> = []
    var autoRefresh = true
    var theme: ThemeChoice = .system
    var endpoint = ""
    var lastRefresh: Date?
}

struct LookupRequest: Encodable {
    var cpf: String?
    var codes: [String]
}
struct LookupResponse: Decodable {
    var parcels: [RemoteParcel]
}
struct RemoteParcel: Decodable {
    var code: String
    var carrier: String?
    var name: String?
    var status: ParcelStatus
    var updatedAt: Date?
    var estimatedDelivery: Date?
    var movements: [Movement]?
}
