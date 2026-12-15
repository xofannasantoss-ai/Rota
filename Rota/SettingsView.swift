import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: ParcelStore
    @State private var editingCPF = false
    @State private var editingService = false
    @State private var showingPortal = false
    @State private var provider: ProviderChoice?
    @State private var confirmRestore = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { editingCPF = true } label: {
                        HStack {
                            Image(systemName: "person.text.rectangle").foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Meu CPF").foregroundStyle(.primary)
                                Text(store.maskedCPF).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    Toggle(isOn: Binding(get: { store.data.autoRefresh }, set: store.setAutoRefresh)) {
                        Label("Buscar ao abrir", systemImage: "arrow.trianglehead.clockwise.rotate.90")
                    }
                } header: { Text("Rastreamento") } footer: {
                    Text("O CPF fica protegido no iPhone. Consulte pelo CPF no portal oficial; a busca automática por códigos usa uma API conectada.")
                }
                Section {
                    Button {
                        if store.configured { Task { await store.refresh() } } else { showingPortal = true }
                    } label: {
                        HStack {
                            if store.isRefreshing { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                            Text(store.isRefreshing ? "Buscando…" : "Buscar agora").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(store.isRefreshing)
                    .listRowBackground(Color.clear)
                }
                Section {
                    Button { showingPortal = true } label: {
                        HStack {
                            Label("Correios — portal oficial", systemImage: "shippingbox").foregroundStyle(.primary)
                            Spacer()
                            Text("Disponível").font(.caption).foregroundStyle(.green)
                        }
                    }
                    Button { provider = .correios } label: {
                        HStack {
                            Label("Correios — API Rastro", systemImage: "network").foregroundStyle(.primary)
                            Spacer()
                            Text(store.correiosToken.isEmpty ? "Conectar" : "Conectado").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button { provider = .seventeen } label: {
                        HStack {
                            Label("17TRACK", systemImage: "globe.americas").foregroundStyle(.primary)
                            Spacer()
                            Text(store.seventeenToken.isEmpty ? "Conectar" : "Conectado").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button { editingService = true } label: {
                        HStack {
                            Label("Serviço personalizado", systemImage: "server.rack").foregroundStyle(.primary)
                            Spacer()
                            Text(store.customConfigured ? "Conectado" : "Opcional").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Serviços de rastreamento") } footer: {
                    Text("O portal Correios funciona sem chave, com consulta e importação assistidas. A API Rastro exige contrato e token autorizado; 17TRACK exige chave e consulta por código. O CPF não é enviado ao 17TRACK.")
                }
                Section("Aparência") {
                    Picker("Tema", selection: Binding(get: { store.data.theme }, set: store.setTheme)) {
                        ForEach(ThemeChoice.allCases) { Text($0.label).tag($0) }
                    }
                }
                if !store.data.hiddenCodes.isEmpty {
                    Section("Encomendas excluídas") {
                        Button("Permitir importação novamente") { confirmRestore = true }
                        Text("\(store.data.hiddenCodes.count) código(s) ignorado(s)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    LabeledContent("Versão", value: "1.1")
                }
            }
            .navigationTitle("Ajustes")
            .sheet(isPresented: $editingCPF) { CPFEditor() }
            .sheet(isPresented: $editingService) { ServiceEditor() }
            .sheet(isPresented: $showingPortal) { CorreiosPortal(query: store.cpf) }
            .sheet(item: $provider) { ProviderEditor(provider: $0) }
            .confirmationDialog("Permitir importar encomendas excluídas novamente?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Permitir") { store.clearHidden() }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }
}

struct CPFEditor: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("CPF") {
                    SecureField("11 dígitos", text: $value).keyboardType(.numberPad)
                    Button("Salvar CPF") {
                        do { try store.saveCPF(value); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                    .disabled(value.isEmpty)
                    if !store.cpf.isEmpty {
                        Button("Remover CPF", role: .destructive) {
                            do { try store.saveCPF(""); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                }
                Section {
                    Text("O CPF será armazenado no Keychain do iPhone. Só é enviado ao portal Correios quando você consulta, ou ao seu serviço personalizado autorizado.")
                        .foregroundStyle(.secondary)
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Meu CPF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ServiceEditor: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint = ""
    @State private var token = ""
    @State private var consent = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…/lookup", text: $endpoint)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Token (opcional)", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Endpoint HTTPS") } footer: {
                    Text("Use somente um serviço de sua confiança e autorizado a consultar suas encomendas. O endpoint deve implementar o contrato de integração do Rota.")
                }
                Section {
                    Toggle("Autorizo o envio do meu CPF e códigos a este serviço", isOn: $consent)
                    Button("Salvar integração") {
                        do { try store.saveEndpoint(endpoint, token: token); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                    .disabled(!consent || endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if store.customConfigured {
                        Button("Desconectar serviço", role: .destructive) {
                            do { try store.saveEndpoint("", token: ""); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Serviço autorizado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .onAppear { endpoint = store.data.endpoint; token = store.token }
        }
    }
}

enum ProviderChoice: String, Identifiable {
    case correios, seventeen
    var id: String { rawValue }
    var title: String { self == .correios ? "Correios API" : "17TRACK" }
    var account: String { self == .correios ? "correiosToken" : "seventeenToken" }
    var website: URL { URL(string: self == .correios ? "https://cws.correios.com.br/" : "https://api.17track.net/")! }
}

struct ProviderEditor: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    let provider: ProviderChoice
    @State private var key = ""
    @State private var consent = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(provider == .correios ? "Token Bearer autorizado" : "Chave de API 17token", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Link("Obter acesso ao serviço", destination: provider.website)
                } header: { Text("Credencial da API") } footer: {
                    Text(provider == .correios ? "Token da API Rastro, não sua senha do Meu Correios. A consulta só funciona para objetos autorizados pelo contrato. Tokens podem expirar." : "Crie uma conta API no 17TRACK e adicione sua chave pessoal. O app envia apenas os códigos; cadastros novos podem consumir cota.")
                }
                Section {
                    Toggle("Autorizo o envio dos códigos para este serviço", isOn: $consent)
                    Button("Salvar e conectar") {
                        do {
                            try store.saveProvider(provider.account, key: key)
                            dismiss()
                            Task { await store.refresh() }
                        } catch { self.error = error.localizedDescription }
                    }.disabled(!consent || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Desconectar", role: .destructive) {
                        do { try store.saveProvider(provider.account, key: ""); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(provider.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}
