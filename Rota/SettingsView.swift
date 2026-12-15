import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: ParcelStore
    @State private var editingCPF = false
    @State private var editingService = false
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
                    Text("O CPF fica protegido no iPhone. A busca automática requer um serviço autorizado configurado abaixo.")
                }
                Section {
                    Button {
                        Task { await store.refresh() }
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
                    Button {
                        editingService = true
                    } label: {
                        HStack {
                            Label("Serviço autorizado", systemImage: "network").foregroundStyle(.primary)
                            Spacer()
                            Text(store.configured ? "Configurado" : "Não conectado").font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    Link("Portal oficial dos Correios", destination: URL(string: "https://rastreamento.correios.com.br/")!)
                } header: { Text("Integração") } footer: {
                    Text("O Rota não acessa a API restrita dos Correios sem autorização. É possível manter pedidos e status manualmente.")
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
                    LabeledContent("Versão", value: "1.0")
                }
            }
            .navigationTitle("Ajustes")
            .sheet(isPresented: $editingCPF) { CPFEditor() }
            .sheet(isPresented: $editingService) { ServiceEditor() }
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
                    Text("O CPF será armazenado no Keychain do iPhone. Somente será transmitido se você configurar explicitamente um serviço autorizado de rastreamento.")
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
                    if store.configured {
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
