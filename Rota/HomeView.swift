import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: ParcelStore
    @State private var filter: ParcelStatus?
    @State private var adding = false
    @State private var portalQuery: PortalQuery?
    @State private var editing: Parcel?
    @State private var deleting: Parcel?
    @State private var newName = ""

    private var visibleParcels: [Parcel] {
        store.parcels.filter { filter == nil || $0.status == filter }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        metric(nil, title: "Total", count: store.parcels.count, icon: "shippingbox", color: .secondary)
                        metric(.outForDelivery, title: "Em rota", count: store.count(.outForDelivery), icon: "truck.box", color: .orange)
                        metric(.inTransit, title: "Em trânsito", count: store.count(.inTransit), icon: "arrow.left.arrow.right", color: .blue)
                        metric(.delivered, title: "Entregues", count: store.count(.delivered), icon: "checkmark.circle", color: .green)
                    }
                    Button {
                        portalQuery = PortalQuery(value: store.cpf)
                    } label: {
                        HStack {
                            Label(store.cpf.isEmpty ? "Consultar Correios" : "Consultar pelo CPF", systemImage: "magnifyingglass")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.font(.subheadline.weight(.semibold)).padding(.vertical, 6)
                    }.buttonStyle(.glass)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Meus pedidos").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        if visibleParcels.isEmpty {
                            ContentUnavailableView {
                                Label(filter == nil ? "Nenhuma encomenda" : "Nenhum pedido neste status", systemImage: "shippingbox")
                            } description: {
                                Text(filter == nil ? "Adicione um código de rastreio para começar." : "Toque em Total para ver todas as encomendas.")
                            } actions: {
                                if filter == nil {
                                    Button("Adicionar encomenda") { adding = true }.buttonStyle(.glassProminent)
                                }
                            }
                            .frame(minHeight: 220)
                        } else {
                            ForEach(visibleParcels) { parcel in
                                NavigationLink(value: parcel.id) { ParcelCard(parcel: parcel) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Menu {
                                            ForEach(ParcelStatus.allCases) { status in
                                                Button { store.setStatus(parcel.id, status) } label: {
                                                    Label(status.label, systemImage: status.symbol)
                                                }
                                            }
                                            Button { store.setStatus(parcel.id, nil) } label: {
                                                Label("Status automático", systemImage: "arrow.clockwise")
                                            }
                                        } label: { Label("Alterar status", systemImage: "pencil") }
                                        Button {
                                            newName = parcel.name
                                            editing = parcel
                                        } label: { Label("Alterar nome", systemImage: "text.cursor") }
                                        Button {
                                            UIPasteboard.general.string = parcel.code
                                        } label: { Label("Copiar código", systemImage: "doc.on.doc") }
                                        Button(role: .destructive) { deleting = parcel } label: {
                                            Label("Excluir encomenda", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 22)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { await store.refresh() }
            .navigationTitle("Encomendas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                ParcelDetailView(id: id)
            }
            .sheet(isPresented: $adding) { AddParcelView() }
            .sheet(item: $portalQuery) { q in CorreiosPortal(query: q.value) }
            .alert("Alterar nome", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                TextField("Nome", text: $newName)
                Button("Salvar") { if let editing { store.rename(editing.id, to: newName) }; editing = nil }
                Button("Cancelar", role: .cancel) { editing = nil }
            }
            .confirmationDialog("Excluir encomenda?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Excluir encomenda", role: .destructive) {
                    if let deleting { store.remove(deleting.id) }
                    deleting = nil
                }
                Button("Cancelar", role: .cancel) { deleting = nil }
            } message: { Text("O pedido não será importado novamente automaticamente.") }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Rota").font(.headline.weight(.semibold))
            } icon: {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.blue, in: Circle())
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Encomendas")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        if store.isRefreshing {
                            ProgressView().controlSize(.small)
                            Text("Atualizando…")
                        } else if let date = store.data.lastRefresh {
                            Text("Atualizado \(date, style: .relative) atrás")
                        } else {
                            Text(store.configured ? "Aguardando atualização" : "Correios disponível")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button { adding = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.medium))
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Adicionar encomenda")
            }
        }
    }

    private func metric(_ status: ParcelStatus?, title: String, count: Int, icon: String, color: Color) -> some View {
        Button {
            withAnimation(.snappy) { filter = status }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon).font(.title2).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(status == nil ? Color.primary : color)
                    Text(count.formatted()).font(.title.bold()).monospacedDigit().foregroundStyle(status == nil ? Color.primary : color)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 91, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 22).fill(color.opacity(status == nil ? 0.09 : 0.12))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(filter == status ? (status == nil ? Color.secondary.opacity(0.4) : color.opacity(0.65)) : Color.clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(filter == status ? .isSelected : [])
    }
}

struct ParcelCard: View {
    let parcel: Parcel
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "shippingbox")
                .font(.title2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 54, height: 54)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 5) {
                Text(parcel.title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                Text(parcel.code).font(.subheadline.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 5) {
                    StatusPill(status: parcel.status)
                    if parcel.manualStatus != nil {
                        Image(systemName: "pencil").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("Status manual")
                    }
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.subheadline.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary.opacity(0.045), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}

struct StatusPill: View {
    let status: ParcelStatus
    var body: some View {
        Text(status.label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(status.color.opacity(0.14), in: Capsule())
    }
}

struct AddParcelView: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var name = ""
    @State private var carrier = ""
    @State private var status = ParcelStatus.unknown
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Rastreio") {
                    TextField("Código de rastreio", text: $code)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField("Nome (opcional)", text: $name)
                    TextField("Transportadora (opcional)", text: $carrier)
                }
                Section("Status inicial") {
                    Picker("Status", selection: $status) {
                        ForEach(ParcelStatus.allCases) { Text($0.label).tag($0) }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                Section {
                    Button {
                        do {
                            try store.add(code: code, name: name, carrier: carrier, status: status)
                            dismiss()
                            if store.configured { Task { await store.refresh() } }
                        } catch { self.error = error.localizedDescription }
                    } label: {
                        Text("Adicionar encomenda").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .listRowBackground(Color.clear)
                    .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Nova encomenda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

struct ParcelDetailView: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var showingPortal = false
    let id: UUID

    var body: some View {
        Group {
            if let parcel = store.data.parcels.first(where: { $0.id == id }) {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(parcel.title, systemImage: "shippingbox.fill").font(.title2.bold())
                            StatusPill(status: parcel.status)
                            if parcel.manualStatus != nil {
                                Label("Status definido manualmente", systemImage: "pencil").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                        LabeledContent("Código", value: parcel.code)
                        if !parcel.carrier.isEmpty { LabeledContent("Transportadora", value: parcel.carrier) }
                        if let estimate = parcel.estimatedDelivery {
                            LabeledContent("Previsão") { Text(estimate, style: .date) }
                        }
                        if let updated = parcel.updatedAt {
                            LabeledContent("Última atualização") { Text(updated, style: .date) }
                        }
                        Button { UIPasteboard.general.string = parcel.code } label: { Label("Copiar código", systemImage: "doc.on.doc") }
                        if parcel.code.range(of: "^[A-Z]{2}[0-9]{9}BR$", options: .regularExpression) != nil {
                            Button { showingPortal = true } label: {
                                Label("Consultar e importar dos Correios", systemImage: "tray.and.arrow.down")
                            }
                        }
                        if store.configured {
                            Button { Task { await store.refresh() } } label: {
                                Label("Atualizar rastreamento", systemImage: "arrow.clockwise")
                            }.disabled(store.isRefreshing)
                        }
                    }
                    Section("Status") {
                        Picker("Alterar status", selection: Binding<ParcelStatus?>(
                            get: { parcel.manualStatus },
                            set: { store.setStatus(id, $0) }
                        )) {
                            Text("Automático").tag(nil as ParcelStatus?)
                            ForEach(ParcelStatus.allCases) { Text($0.label).tag(Optional($0)) }
                        }
                        .pickerStyle(.menu)
                        if parcel.manualStatus != nil {
                            LabeledContent("Status recebido", value: parcel.remoteStatus.label)
                        }
                    }
                    Section("Histórico") {
                        if parcel.movements.isEmpty {
                            Text("Nenhuma movimentação recebida.").foregroundStyle(.secondary)
                        } else {
                            ForEach(parcel.movements.sorted { $0.date > $1.date }) { movement in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(movement.description).font(.headline)
                                    if let location = movement.location { Text(location).font(.subheadline) }
                                    Text(movement.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 5)
                            }
                        }
                    }
                    Section {
                        Button("Excluir encomenda", role: .destructive) { confirmDelete = true }
                    }
                }
                .sheet(isPresented: $showingPortal) { CorreiosPortal(query: parcel.code) }
                .navigationTitle("Detalhes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .confirmationDialog("Excluir encomenda?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Excluir", role: .destructive) { store.remove(id); dismiss() }
                    Button("Cancelar", role: .cancel) {}
                }
            } else {
                ContentUnavailableView("Encomenda removida", systemImage: "shippingbox")
            }
        }
    }
}
