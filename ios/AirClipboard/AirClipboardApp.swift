import SwiftUI

@main
struct AirClipboardApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { model.handle(url: $0) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        Task { await model.onForeground() }
                        model.startLiveSync()
                    case .inactive, .background:
                        model.stopLiveSync()
                    @unknown default:
                        break
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let pairing = model.pairing {
                HomeView(pairing: pairing)
            } else {
                UnpairedView()
            }
        }
        .sheet(item: $model.pendingURI) { uri in
            PairConfirmView(
                uri: uri,
                isUpdatingExisting: model.registry.containsChannel(for: uri)
            )
        }
        .alert(
            "AirClipboard",
            isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } }),
            presenting: model.alert
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}
