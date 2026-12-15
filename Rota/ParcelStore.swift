import Foundation
import Security
import SwiftUI

enum SecureStorage {
    private static let service = "com.rota.personal.tracker"
    static func read(_ account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let bytes = result as? Data else { return "" }
        return String(data: bytes, encoding: .utf8) ?? ""
    }
    static func write(_ value: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if value.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw StorageError.keychain }
            return
        }
        let data = Data(value.utf8)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw StorageError.keychain }
        var entry = query
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw StorageError.keychain }
    }
}

enum StorageError: LocalizedError {
    case keychain, invalidCPF, invalidEndpoint, duplicate, invalidCode, response
    var errorDescription: String? {
        switch self {
        case .keychain: "Não foi possível salvar os dados protegidos."
        case .invalidCPF: "Informe um CPF válido com 11 dígitos."
        case .invalidEndpoint: "Informe uma URL HTTPS válida, sem credenciais ou parâmetros."
        case .duplicate: "Esta encomenda já foi cadastrada."
        case .invalidCode: "Informe um código de rastreio válido (3 a 100 caracteres)."
        case .response: "O serviço retornou uma resposta inválida ou indisponível."
        }
    }
}

@MainActor
final class ParcelStore: ObservableObject {
    @Published private(set) var data = LocalData()
    @Published private(set) var cpf = SecureStorage.read("cpf")
    @Published private(set) var token = SecureStorage.read("token")
    @Published private(set) var correiosToken = SecureStorage.read("correiosToken")
    @Published private(set) var seventeenToken = SecureStorage.read("seventeenToken")
    @Published private(set) var isRefreshing = false
    @Published var message: String?
    private var lastAttempt: Date?
    private let file: URL

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = directory.appendingPathComponent("Rota.json")
        if FileManager.default.fileExists(atPath: file.path) {
            do { data = try JSONDecoder().decode(LocalData.self, from: Data(contentsOf: file)) }
            catch { message = "Não foi possível ler os dados locais. O arquivo original foi preservado até uma nova gravação." }
        }
    }
    var parcels: [Parcel] {
        data.parcels.sorted {
            if ($0.status == .delivered) != ($1.status == .delivered) { return $0.status != .delivered }
            return $0.createdAt > $1.createdAt
        }
    }
    var maskedCPF: String { cpf.isEmpty ? "Não cadastrado" : "***.***.***-\(cpf.suffix(2))" }
    var customConfigured: Bool { !data.endpoint.isEmpty }
    var configured: Bool { customConfigured || !correiosToken.isEmpty || !seventeenToken.isEmpty }
    func saveProvider(_ provider: String, key: String) throws {
        guard ["correiosToken", "seventeenToken"].contains(provider) else { throw StorageError.keychain }
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try SecureStorage.write(clean, account: provider)
        if provider == "correiosToken" { correiosToken = clean } else { seventeenToken = clean }
    }
    func count(_ status: ParcelStatus) -> Int { data.parcels.filter { $0.status == status }.count }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(data)
            try encoded.write(to: file, options: [.atomic, .completeFileProtection])
        } catch { message = "Não foi possível salvar as alterações no iPhone." }
    }
    func add(code: String, name: String, carrier: String, status: ParcelStatus) throws {
        let key = Parcel.normalized(code.trimmingCharacters(in: .whitespacesAndNewlines))
        guard (3...100).contains(key.count), key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }) else { throw StorageError.invalidCode }
        guard !data.parcels.contains(where: { $0.key == key }) else { throw StorageError.duplicate }
        data.hiddenCodes.remove(key)
        let guessed = key.range(of: "^[A-Z]{2}[0-9]{9}BR$", options: .regularExpression) != nil ? "Correios" : ""
        let enteredCarrier = carrier.trimmingCharacters(in: .whitespacesAndNewlines)
        data.parcels.append(Parcel(code: key, name: name.trimmingCharacters(in: .whitespacesAndNewlines), carrier: enteredCarrier.isEmpty ? guessed : enteredCarrier, manualStatus: status == .unknown ? nil : status))
        persist()
    }
    func remove(_ id: UUID) {
        guard let parcel = data.parcels.first(where: { $0.id == id }) else { return }
        data.hiddenCodes.insert(parcel.key)
        data.parcels.removeAll { $0.id == id }
        persist()
    }
    func rename(_ id: UUID, to name: String) {
        guard let i = data.parcels.firstIndex(where: { $0.id == id }) else { return }
        data.parcels[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }
    func setStatus(_ id: UUID, _ status: ParcelStatus?) {
        guard let i = data.parcels.firstIndex(where: { $0.id == id }) else { return }
        data.parcels[i].manualStatus = status
        persist()
    }
    func setAutoRefresh(_ value: Bool) { data.autoRefresh = value; persist() }
    func setTheme(_ value: ThemeChoice) { data.theme = value; persist() }
    func clearHidden() { data.hiddenCodes.removeAll(); persist() }

    static func validCPF(_ cpf: String) -> Bool {
        let digits = cpf.compactMap { $0.wholeNumberValue }
        guard digits.count == 11, Set(digits).count > 1 else { return false }
        func check(_ count: Int) -> Int {
            let sum = (0..<count).reduce(0) { $0 + digits[$1] * (count + 1 - $1) }
            let remainder = (sum * 10) % 11
            return remainder == 10 ? 0 : remainder
        }
        return check(9) == digits[9] && check(10) == digits[10]
    }
    func saveCPF(_ raw: String) throws {
        let value = raw.filter { "0123456789".contains($0) }
        guard value.isEmpty || Self.validCPF(value) else { throw StorageError.invalidCPF }
        try SecureStorage.write(value, account: "cpf")
        cpf = value
    }
    func saveEndpoint(_ raw: String, token newToken: String) throws {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            guard let components = URLComponents(string: clean), components.scheme == "https",
                  let host = components.host, !host.isEmpty, components.user == nil,
                  components.password == nil, components.fragment == nil, components.query == nil else { throw StorageError.invalidEndpoint }
        }
        let secret = clean.isEmpty ? "" : newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        try SecureStorage.write(secret, account: "token")
        token = secret
        data.endpoint = clean
        persist()
    }

    func refreshIfNeeded() async {
        guard data.autoRefresh, configured else { return }
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < 300 { return }
        await refresh()
    }
    @discardableResult
    func importRemote(_ parcels: [RemoteParcel]) -> Int {
        var count = 0
        for remote in parcels {
            let key = Parcel.normalized(remote.code)
            guard !key.isEmpty, !data.hiddenCodes.contains(key) else { continue }
            if let i = data.parcels.firstIndex(where: { $0.key == key }) {
                let previousDate = data.parcels[i].movements.map(\.date).max()
                let newDate = remote.movements?.map(\.date).max() ?? remote.updatedAt
                if let incoming = remote.movements {
                    var merged = data.parcels[i].movements
                    for event in incoming where !merged.contains(where: { $0.id == event.id }) { merged.append(event) }
                    data.parcels[i].movements = merged.sorted { $0.date > $1.date }
                }
                if previousDate == nil || newDate.map({ $0 >= previousDate! }) == true {
                    if remote.status != .unknown || remote.movements?.isEmpty == false || data.parcels[i].remoteStatus == .unknown {
                        data.parcels[i].remoteStatus = remote.status
                    }
                    if let carrier = remote.carrier, !carrier.isEmpty { data.parcels[i].carrier = carrier }
                    data.parcels[i].updatedAt = remote.updatedAt ?? Date()
                    if let estimate = remote.estimatedDelivery { data.parcels[i].estimatedDelivery = estimate }
                }
            } else {
                var parcel = Parcel(code: key, name: remote.name ?? "", carrier: remote.carrier ?? "", remoteStatus: remote.status)
                parcel.updatedAt = remote.updatedAt ?? Date()
                parcel.estimatedDelivery = remote.estimatedDelivery
                parcel.movements = remote.movements ?? []
                data.parcels.append(parcel)
            }
            count += 1
        }
        if count > 0 { data.lastRefresh = Date(); persist() }
        return count
    }
    func refresh() async {
        guard !isRefreshing else { return }
        guard configured else {
            message = "Use Consultar Correios para importar o histórico sem chave ou configure 17TRACK em Ajustes."
            return
        }
        guard !cpf.isEmpty || !data.parcels.isEmpty else {
            message = "Cadastre seu CPF ou adicione um código de rastreio."
            return
        }
        isRefreshing = true
        lastAttempt = Date()
        defer { isRefreshing = false }
        let codes = data.parcels.map(\.code)
        var count = 0
        var errors: [String] = []
        var pending = codes
        if !correiosToken.isEmpty {
            for code in codes where code.range(of: "^[A-Z]{2}[0-9]{9}BR$", options: .regularExpression) != nil {
                do {
                    let remote = try await TrackingProviders.correios(code: code, token: correiosToken)
                    count += importRemote([remote])
                    pending.removeAll { $0 == code }
                } catch { errors.append("Correios: " + error.localizedDescription) }
            }
        }
        if !seventeenToken.isEmpty, !pending.isEmpty {
            do { count += importRemote(try await TrackingProviders.seventeen(codes: pending, token: seventeenToken)) }
            catch { errors.append("17TRACK: " + error.localizedDescription) }
        }
        if customConfigured, let url = URL(string: data.endpoint) {
            do {
                var request = URLRequest(url: url, timeoutInterval: 25)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                request.httpBody = try JSONEncoder().encode(LookupRequest(cpf: cpf.isEmpty ? nil : cpf, codes: codes))
                let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                let (bytes, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), bytes.count <= 5_000_000 else { throw StorageError.response }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .custom { decoder in
                    let container = try decoder.singleValueContainer()
                    let value = try container.decode(String.self)
                    guard let parsed = TrackingProviders.date(value) else {
                        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Data inválida")
                    }
                    return parsed
                }
                let result = try decoder.decode(LookupResponse.self, from: bytes)
                count += importRemote(result.parcels)
            } catch { errors.append("Serviço personalizado: " + error.localizedDescription) }
        }
        if count == 0 {
            message = errors.first ?? "Ainda não há novos eventos. O 17TRACK pode demorar alguns minutos após registrar um código. Para consultar por CPF, use o portal Correios."
        }
    }

}

final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
