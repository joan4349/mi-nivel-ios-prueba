// Cumbre en el reloj: la serie que toca, los kilos con la corona y «Hecha». Lo apunta el NAS a través del iPhone.
import SwiftUI
import WatchConnectivity
import WatchKit

@main
struct MiNivelRelojApp: App {
    var body: some Scene { WindowGroup { Gimnasio() } }
}

struct Siguiente: Codable, Equatable {
    var ejercicio: String
    var nombre: String
    var serie: Int
    var de: Int
    var kg: Double?
    var reps: Int
    var unidad: String
    var descanso: Double?
}
private struct Respuesta: Codable { var siguiente: Siguiente?; var terminado: String? }
private struct Hecha: Codable { var ejercicio: String; var kg: Double; var reps: Int }

@MainActor
final class Conexion: NSObject, ObservableObject, WCSessionDelegate {
    @Published var siguiente: Siguiente?
    @Published var terminado: String?
    @Published var error: String?
    @Published var ocupado = false

    func empezar() {
        if UserDefaults.standard.bool(forKey: "demo") {
            siguiente = Siguiente(ejercicio: "press-banca", nombre: "Press banca", serie: 2, de: 4, kg: 60, reps: 8, unidad: "reps", descanso: 120)
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func session(_ s: WCSession, activationDidCompleteWith e: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.pedir("siguiente") }
    }

    func apuntar(kg: Double, reps: Int) {
        guard let s = siguiente, let d = try? JSONEncoder().encode(Hecha(ejercicio: s.ejercicio, kg: kg, reps: reps)) else { return }
        pedir("serie", d)
    }

    func pedir(_ accion: String, _ cuerpo: Data? = nil) {
        guard !ocupado else { return }
        guard WCSession.default.isReachable else { error = "No encuentro el iPhone. Tenlo cerca y abre Cumbre."; return }
        ocupado = true
        error = nil
        var m: [String: Any] = ["accion": accion]
        if let cuerpo { m["cuerpo"] = cuerpo }
        WCSession.default.sendMessage(m, replyHandler: { r in
            let datos = r["datos"] as? Data
            let fallo = r["error"] as? String
            Task { @MainActor in
                self.ocupado = false
                if let datos, let x = try? JSONDecoder().decode(Respuesta.self, from: datos) {
                    self.siguiente = x.siguiente
                    self.terminado = x.terminado
                    WKInterfaceDevice.current().play(accion == "serie" ? .success : .click)
                } else {
                    self.error = fallo ?? "No entiendo la respuesta."
                    WKInterfaceDevice.current().play(.failure)
                }
            }
        }, errorHandler: { e in
            let t = e.localizedDescription
            Task { @MainActor in self.ocupado = false; self.error = t }
        })
    }
}

struct Gimnasio: View {
    @StateObject private var c = Conexion()
    @State private var kilos = 0.0
    @State private var reps = 8

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if let s = c.siguiente {
                    Text(s.nombre).font(.headline).multilineTextAlignment(.center)
                    Text("Serie \(s.serie) de \(s.de)").font(.footnote).foregroundStyle(.secondary)
                    Text("\(kilos.formatted(.number.precision(.fractionLength(0...2)))) kg")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .focusable()
                        .digitalCrownRotation($kilos, from: 0, through: 400, by: 0.5, sensitivity: .low)
                    Stepper(value: $reps, in: 1...100) { Text("\(reps) \(s.unidad == "segundos" ? "s" : "reps")").font(.footnote) }
                    Button("Hecha") { c.apuntar(kg: kilos, reps: reps) }.buttonStyle(.borderedProminent).disabled(c.ocupado)
                    Button("Deshacer la última") { c.pedir("deshacer") }.font(.footnote).disabled(c.ocupado)
                } else if let t = c.terminado {
                    Text(t).multilineTextAlignment(.center)
                } else if c.ocupado { ProgressView() }
                if let e = c.error { Text(e).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center) }
                if c.siguiente == nil { Button("Actualizar") { c.pedir("siguiente") }.disabled(c.ocupado) }
            }
        }
        .onAppear { c.empezar() }
        .onChange(of: c.siguiente, initial: true) { _, s in
            guard let s else { return }
            kilos = s.kg ?? 0
            reps = s.reps
        }
    }
}
