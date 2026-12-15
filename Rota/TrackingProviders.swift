import Foundation

enum TrackingProviderError: LocalizedError {
    case http(Int), rejected, noEvents
    var errorDescription: String? {
        switch self {
        case .http(let status): "Serviço de rastreio retornou HTTP \(status). Verifique a chave e as permissões."
        case .rejected: "O serviço recusou a consulta. Verifique a chave, a cota e a transportadora."
        case .noEvents: "O serviço ainda não disponibilizou movimentações."
        }
    }
}

enum TrackingProviders {
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: value) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: value) { return d }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy HH:mm:ss"] {
            local.dateFormat = format
            if let d = local.date(from: value) { return d }
        }
        return nil
    }
    static func normalizedStatus(_ value: String) -> ParcelStatus {
        let s = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        if s.contains("nao entregue") || s.contains("nao foi entregue") || s.contains("tentativa") || s.contains("returned") || s.contains("undelivered") || s.contains("exception") { return .unknown }
        if s.contains("entregue ao destinatario") || s.contains("objeto entregue") || s == "delivered" { return .delivered }
        if s.contains("saiu para entrega") || s.contains("outfordelivery") || s.contains("out_for_delivery") { return .outForDelivery }
        if s.contains("transito") || s.contains("transferencia") || s.contains("encaminhado") || s.contains("postado") || s.contains("recebido") || s == "intransit" || s == "in_transit" || s == "collected" { return .inTransit }
        return .unknown
    }
    static func json(_ request: URLRequest) async throws -> [String: Any] {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TrackingProviderError.rejected }
        guard (200..<300).contains(http.statusCode) else { throw TrackingProviderError.http(http.statusCode) }
        guard bytes.count < 5_000_000, let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw TrackingProviderError.rejected }
        return root
    }

    // Correios Rastro API: only objects authorized for the bearer token's contract.
    static func correios(code: String, token: String) async throws -> RemoteParcel {
        guard code.range(of: "^[A-Z]{2}[0-9]{9}BR$", options: .regularExpression) != nil else { throw TrackingProviderError.rejected }
        let url = URL(string: "https://api.correios.com.br/srorastro/v1/objetos/\(code)?resultado=T")!
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let root = try await json(request)
        guard let objects = root["objetos"] as? [[String: Any]], let object = objects.first(where: { ($0["codObjeto"] as? String)?.uppercased() == code }),
              let raw = object["eventos"] as? [[String: Any]] else { throw TrackingProviderError.noEvents }
        let events = raw.compactMap { item -> Movement? in
            guard let time = date(item["dtHrCriado"] as? String), let description = item["descricao"] as? String else { return nil }
            let unit = item["unidade"] as? [String: Any]
            let address = unit?["endereco"] as? [String: Any]
            let location = [address?["cidade"] as? String, address?["uf"] as? String].compactMap { $0 }.joined(separator: " - ")
            return Movement(date: time, description: description, location: location.isEmpty ? nil : location)
        }.sorted { $0.date > $1.date }
        guard let latest = events.first else { throw TrackingProviderError.noEvents }
        return RemoteParcel(code: code, carrier: "Correios", name: nil, status: normalizedStatus(latest.description), updatedAt: latest.date, estimatedDelivery: date(object["dtPrevista"] as? String), movements: events)
    }

    // 17TRACK, registration only when gettrackinfo explicitly reports not registered.
    static func seventeen(codes: [String], token: String) async throws -> [RemoteParcel] {
        var results: [RemoteParcel] = []
        for start in stride(from: 0, to: codes.count, by: 40) {
            let batch = Array(codes[start..<min(start+40, codes.count)])
            let data = try await seventeenRequest("gettrackinfo", codes: batch, token: token)
            let rejected = data["rejected"] as? [[String: Any]] ?? []
            let unregistered = rejected.compactMap { row -> String? in
                guard let error = row["error"] as? [String: Any], error["code"] as? Int == -18019902 else { return nil }
                return row["number"] as? String
            }.filter { batch.contains($0) }
            if !unregistered.isEmpty {
                _ = try await seventeenRequest("register", codes: unregistered, token: token)
            }
            let accepted = data["accepted"] as? [[String: Any]] ?? []
            results.append(contentsOf: accepted.compactMap(parseSeventeen))
        }
        return results
    }
    private static func seventeenRequest(_ endpoint: String, codes: [String], token: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.17track.net/track/v2.4/\(endpoint)")!, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue(token, forHTTPHeaderField: "17token")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: codes.map { ["number": $0] })
        let root = try await json(req)
        guard root["code"] as? Int == 0, let data = root["data"] as? [String: Any] else { throw TrackingProviderError.rejected }
        return data
    }
    static func parseSeventeen(_ row: [String: Any]) -> RemoteParcel? {
        guard let code = row["number"] as? String, let info = row["track_info"] as? [String: Any] else { return nil }
        let latest = info["latest_status"] as? [String: Any]
        let providers = (info["tracking"] as? [String: Any])?["providers"] as? [[String: Any]] ?? []
        var events: [Movement] = []
        for provider in providers {
            for event in provider["events"] as? [[String: Any]] ?? [] {
                guard let when = date(event["time_iso"] as? String) ?? date(event["time_utc"] as? String),
                      let description = event["description"] as? String else { continue }
                let address = event["address"] as? [String: Any]
                let location = event["location"] as? String ?? [address?["city"] as? String, address?["state"] as? String].compactMap { $0 }.joined(separator: " - ")
                let movement = Movement(date: when, description: description, location: location.isEmpty ? nil : location)
                if !events.contains(where: { $0.id == movement.id }) { events.append(movement) }
            }
        }
        events.sort { $0.date > $1.date }
        let status = normalizedStatus(latest?["status"] as? String ?? "")
        guard !events.isEmpty || status != .unknown else { return nil }
        let carrier = (providers.first?["provider"] as? [String: Any])?["name"] as? String
        return RemoteParcel(code: code, carrier: carrier, name: nil, status: status, updatedAt: events.first?.date, estimatedDelivery: nil, movements: events.isEmpty ? nil : events)
    }
}
