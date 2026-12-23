import SwiftUI
import UserNotifications

struct Panel: View {
    @Environment(\.dismiss) private var cerrar
    @AppStorage("recordatorio") private var activo = false
    @AppStorage("recordatorioMinuto") private var minuto = 21 * 60
    @State private var sinPermiso = false
    @State private var confirmar = false

    var body: some View {
        NavigationStack {
            Form {
                SeccionSalud { pantalla in Navegacion.compartida.recargas += 1; Navegacion.compartida.pantalla = pantalla; cerrar() }
                Section {
                    Toggle("Recordatorio diario", isOn: $activo)
                    if activo { DatePicker("Hora", selection: hora, displayedComponents: .hourAndMinute) }
                    if sinPermiso { Text("Los avisos están apagados: Ajustes → Notificaciones → Cumbre.").foregroundStyle(.red) }
                } header: { Text("Aviso propio de la app") } footer: { Text("Al tocarlo se abre «Tengo 10 minutos».") }
                Section {
                    Button("Recargar Cumbre") { Navegacion.compartida.recargas += 1; cerrar() }
                    Button("Cambiar la dirección", role: .destructive) { confirmar = true }
                } footer: {
                    if let c = Self.caducidad() { Text("Esta instalación caduca el \(c.formatted(date: .long, time: .shortened)).") }
                }
            }
            .navigationTitle("Cumbre en este aparato")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Hecho") { cerrar() } } }
            .confirmationDialog("Tendrás que volver a pegar la dirección. Tu progreso no se pierde.", isPresented: $confirmar, titleVisibility: .visible) {
                Button("Cambiar la dirección", role: .destructive) { cerrar(); Navegacion.compartida.direccion = nil }
            }
            .onChange(of: activo) { programar() }
            .onChange(of: minuto) { programar() }
        }
    }

    private var hora: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minuto / 60, minute: minuto % 60, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minuto = (c.hour ?? 21) * 60 + (c.minute ?? 0) })
    }

    private func programar() {
        let centro = UNUserNotificationCenter.current()
        centro.removePendingNotificationRequests(withIdentifiers: ["diario"])
        guard activo else { return }
        let m = minuto
        Task {
            let ok = (try? await centro.requestAuthorization(options: [.alert, .sound])) ?? false
            sinPermiso = !ok
            guard ok else { activo = false; return }
            let aviso = UNMutableNotificationContent()
            aviso.title = "¿Tienes 10 minutos?"
            aviso.body = "Un rato en Cumbre antes que en el móvil sin rumbo."
            aviso.sound = .default
            let cuando = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: m / 60, minute: m % 60), repeats: true)
            try? await centro.add(UNNotificationRequest(identifier: "diario", content: aviso, trigger: cuando))
        }
    }

    /// La fecha de caducidad viene en el permiso que pone Apple al instalar (7 días con cuenta gratuita).
    static func caducidad() -> Date? {
        guard let ruta = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let datos = try? Data(contentsOf: ruta),
              let a = datos.range(of: Data("<?xml".utf8)), let b = datos.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let p = try? PropertyListSerialization.propertyList(from: datos[a.lowerBound..<b.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return p["ExpirationDate"] as? Date
    }
}

/// Tocar el recordatorio abre «Tengo 10 minutos».
final class Avisos: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        PuenteReloj.compartido.empezar()
        return true
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        await MainActor.run { Navegacion.compartida.pantalla = "#/10min" }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
