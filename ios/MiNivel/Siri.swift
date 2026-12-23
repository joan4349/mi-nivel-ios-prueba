// «Oye Siri, tengo 10 minutos en Cumbre». Sale también en Atajos y en la búsqueda del iPhone.
import AppIntents

struct TengoDiezMinutos: AppIntent {
    static var title: LocalizedStringResource = "Tengo 10 minutos"
    static var description = IntentDescription("Abre Cumbre en «Tengo 10 minutos».")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Navegacion.compartida.pantalla = "#/10min"
        return .result()
    }
}

struct AtajosCumbre: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TengoDiezMinutos(), phrases: ["Tengo 10 minutos en \(.applicationName)", "Abre 10 minutos en \(.applicationName)"],
                    shortTitle: "Tengo 10 minutos", systemImageName: "mountain.2.fill")
    }
}
