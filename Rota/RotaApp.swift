import SwiftUI

@main
@MainActor
struct RotaApp: App {
    @StateObject private var store = ParcelStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Encomendas", systemImage: "shippingbox.fill") {
                    HomeView()
                }
                Tab("Ajustes", systemImage: "gearshape.fill") {
                    SettingsView()
                }
            }
            .environmentObject(store)
            .tint(.blue)
            .preferredColorScheme(store.data.theme.colorScheme)
            .task { await store.refreshIfNeeded() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.refreshIfNeeded() } }
            }
            .alert("Rota", isPresented: Binding(
                get: { store.message != nil },
                set: { if !$0 { store.message = nil } }
            )) {
                Button("OK", role: .cancel) { store.message = nil }
            } message: { Text(store.message ?? "") }
        }
    }
}
