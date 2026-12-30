import SwiftData
import SwiftUI

/// Une seule base pour l'interface et pour Siri, qui peut lancer l'app en arrière-plan.
@MainActor
enum AppData {
    static let container: ModelContainer = {
        let demo = ProcessInfo.processInfo.arguments.contains("-demo")
        do {
            let c = try CloudSync.makeContainer(AppSchema.current, inMemory: demo)
            #if DEBUG
            if demo { try DemoData.fill(c.mainContext) }
            #endif
            return c
        } catch {
            fatalError("Base de données inaccessible : \(error)")
        }
    }()
}

@main
struct SoupapeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView().environment(\.locale, Fmt.locale).overlay { LaunchOverlay() }
        }
        .modelContainer(AppData.container)
    }
}

struct RootView: View {
    enum Screen: String { case mileage, fuel, service, insurance, expenses }

    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.light
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var screen = Screen(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .mileage
    @State private var request: FillRequest?

    var body: some View {
        TabView(selection: $screen) {
            Tab("Kilométrage", systemImage: "gauge.with.needle", value: .mileage) { MileageScreen() }
            Tab("Essence", systemImage: "fuelpump.fill", value: .fuel) { FuelScreen() }
            Tab("Entretien", systemImage: "wrench.and.screwdriver.fill", value: .service) { ServiceScreen() }
            Tab("Assurance", systemImage: "shield.lefthalf.filled", value: .insurance) { InsuranceScreen() }
            Tab("Frais", systemImage: "creditcard.fill", value: .expenses) { ExpensesScreen() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory { QuickFill(request: $request) }
        .tint(Theme.ink)
        .preferredColorScheme(appearance.scheme)
        .sheet(item: $request) { FillEditor($0) }
        .onChange(of: phase, initial: true) {
            if phase == .active { try? AutoInsurance.catchUp(context) } else { Alerts.refresh(context) }
        }
    }
}

/// Le geste le plus fréquent, toujours sous le pouce : noter un plein.
private struct QuickFill: View {
    @Binding var request: FillRequest?

    var body: some View {
        HStack(spacing: 0) {
            Button { request = .new() } label: {
                Label("Ajouter un plein", systemImage: "fuelpump.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("quickFill")
            Button { request = .scan } label: {
                Image(systemName: "text.viewfinder").font(.body.weight(.semibold)).frame(width: 44).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .accessibilityLabel("Scanner un ticket")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .padding(.leading, 18)
        .padding(.trailing, 6)
    }
}
