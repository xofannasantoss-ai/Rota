import Foundation

// Stub the network redirect delegate for the standalone macOS parser tests.
final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {}

@main
struct TrackingSmoke {
    static func main() {
        let portal = """
        AB 123 456 789 BR
        SEDEX
        Objeto entregue ao destinatário.
        Pela Unidade de Distribuição, São Paulo - SP
        Queremos te ouvir!
        15/12/2026 12:28
        Objeto saiu para entrega ao destinatário.
        São Paulo - SP
        É preciso ter alguém no endereço
        15/12/2026 08:23
        Etiqueta emitida.
        BR
        Aguardando postagem pelo remetente
        09/12/2026 00:41
        CD 987 654 321 BR
        Objeto em transferência.
        Curitiba - PR
        15/12/2026 10:00
        """
        let results = PortalParser.parse(portal, selectedCode: "")
        precondition(results.count == 2)
        let first = results.first!
        precondition(first.code == "AB123456789BR")
        precondition(first.status == .delivered)
        precondition(first.movements?.count == 3)
        precondition(results.last?.status == .inTransit)
        precondition(PortalParser.parse("Digite seu CPF", selectedCode: "").isEmpty)
        let payload: [String: Any] = [
            "number": "AB123456789BR",
            "track_info": [
                "latest_status": ["status": "OutForDelivery"],
                "tracking": ["providers": [
                    ["provider": ["name": "Correios"], "events": [
                        ["time_iso":"2026-12-15T08:23:00-03:00","description":"Objeto saiu para entrega","location":"São Paulo"]
                    ]]
                ]]
            ]
        ]
        let parsed = TrackingProviders.parseSeventeen(payload)
        precondition(parsed?.status == .outForDelivery)
        precondition(parsed?.movements?.count == 1)
        precondition(TrackingProviders.normalizedStatus("Objeto não foi entregue") == .unknown)
        print("Tracking parser tests passed")
    }
}
