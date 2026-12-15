import Foundation

enum PortalParser {
    static let codePattern = #"(?i)\b[A-Z]{2}\s*\d{3}\s*\d{3}\s*\d{3}\s*BR\b"#
    static let datePattern = #"\b\d{2}/\d{2}/\d{4}\s+\d{2}:\d{2}(?::\d{2})?\b"#
    static func parse(_ text: String, selectedCode: String) -> [RemoteParcel] {
        let selected = Parcel.normalized(selectedCode)
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var current = selected.range(of: "^[A-Z]{2}[0-9]{9}BR$", options: .regularExpression) == nil ? "" : selected
        var records: [String: [Movement]] = [:]
        var title: String?
        var location: String?
        for line in lines {
            // Require a standalone tracking-code heading; ignore URLs/survey references.
            if let match = line.range(of: "^" + codePattern.replacingOccurrences(of: "(?i)", with: "") + "$", options: [.regularExpression, .caseInsensitive]) {
                let code = Parcel.normalized(String(line[match]))
                if code != current { title = nil; location = nil }
                current = code
                continue
            }
            let lower = line.lowercased()
            if lower.hasPrefix("objeto ") || lower.hasPrefix("etiqueta ") || lower.hasPrefix("tentativa ") ||
                lower.hasPrefix("aguardando ") || lower.hasPrefix("fiscalização ") || lower.hasPrefix("pagamento ") {
                // An event title must not overwrite an active one with its explanatory subtitle.
                if title == nil || lower.hasPrefix("objeto ") || lower.hasPrefix("etiqueta ") {
                    title = line; location = nil
                }
                continue
            }
            if let match = line.range(of: datePattern, options: .regularExpression),
               let date = TrackingProviders.date(String(line[match])), let description = title, !current.isEmpty {
                records[current, default: []].append(Movement(date: date, description: description, location: location))
                title = nil; location = nil
                continue
            }
            if title != nil && location == nil && line.count < 180 && !lower.contains("http") && !lower.contains("queremos te ouvir") {
                if line.range(of: #"(?i)\b[A-Z]{2}\s*$"#, options: .regularExpression) != nil || lower.contains("unidade") || lower.contains("agência") { location = line }
            }
        }
        return records.compactMap { code, events in
            let sorted = events.sorted { $0.date > $1.date }
            guard let newest = sorted.first else { return nil }
            return RemoteParcel(code: code, carrier: "Correios", name: nil, status: TrackingProviders.normalizedStatus(newest.description), updatedAt: newest.date, estimatedDelivery: nil, movements: sorted)
        }.sorted { $0.code < $1.code }
    }
}
