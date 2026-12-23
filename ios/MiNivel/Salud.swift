// Lee Apple Salud y lo enseña en el aparato. No se manda nada a ningún sitio.
import HealthKit
import SwiftUI

struct Noche {
    var sueno: TimeInterval?
    var profundo: TimeInterval?
    var rem: TimeInterval?
    var variabilidad: Double?
    var reposo: Double?
    var vacia: Bool { sueno == nil && variabilidad == nil && reposo == nil }
}

@MainActor
final class LectorSalud: ObservableObject {
    enum Situacion { case sinPedir, leyendo, lista(Noche), fallo(String) }
    @Published var situacion = Situacion.sinPedir
    private let almacen = HKHealthStore()

    func leer() async {
        guard HKHealthStore.isHealthDataAvailable() else { situacion = .fallo("Este aparato no tiene Apple Salud."); return }
        situacion = .leyendo
        do {
            let tipos: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate)]
            try await almacen.requestAuthorization(toShare: [], read: tipos)
            let ahora = Date()
            var n = try await sueno(desde: ahora.addingTimeInterval(-18 * 3600), hasta: ahora)
            let ms = HKUnit.secondUnit(with: .milli)
            let ppm = HKUnit.count().unitDivided(by: .minute())
            n.variabilidad = try await media(.heartRateVariabilitySDNN, ms, desde: ahora.addingTimeInterval(-12 * 3600))
            n.reposo = try await media(.restingHeartRate, ppm, desde: Calendar.current.startOfDay(for: ahora))
            situacion = .lista(n)
        } catch {
            situacion = .fallo(error.localizedDescription)
        }
    }

    private func sueno(desde: Date, hasta: Date) async throws -> Noche {
        let filtro = HKQuery.predicateForSamples(withStart: desde, end: hasta)
        let muestras = try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: filtro)],
            sortDescriptors: [SortDescriptor(\.startDate)]).result(for: almacen)
        func total(_ valores: Set<HKCategoryValueSleepAnalysis>) -> TimeInterval? {
            let tramos = muestras.filter { m in HKCategoryValueSleepAnalysis(rawValue: m.value).map(valores.contains) ?? false }
            return tramos.isEmpty ? nil : Self.sinSolapes(tramos.map { ($0.startDate, $0.endDate) })
        }
        return Noche(sueno: total(HKCategoryValueSleepAnalysis.allAsleepValues), profundo: total([.asleepDeep]), rem: total([.asleepREM]))
    }

    /// Reloj, iPhone y otras apps apuntan la misma noche: los ratos repetidos cuentan una sola vez.
    nonisolated static func sinSolapes(_ tramos: [(Date, Date)]) -> TimeInterval {
        var suma = 0.0
        var fin = Date.distantPast
        for (a, b) in tramos.sorted(by: { $0.0 < $1.0 }) where b > fin {
            suma += b.timeIntervalSince(max(a, fin))
            fin = b
        }
        return suma
    }

    private func media(_ id: HKQuantityTypeIdentifier, _ unidad: HKUnit, desde: Date) async throws -> Double? {
        let filtro = HKQuery.predicateForSamples(withStart: desde, end: nil)
        let muestras = try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: filtro)], sortDescriptors: []).result(for: almacen)
        guard !muestras.isEmpty else { return nil }
        return muestras.map { $0.quantity.doubleValue(for: unidad) }.reduce(0, +) / Double(muestras.count)
    }
}

struct SeccionSalud: View {
    @StateObject private var lector = LectorSalud()

    var body: some View {
        Section {
            switch lector.situacion {
            case .sinPedir:
                Button("Leer mi última noche") { Task { await lector.leer() } }
            case .leyendo:
                HStack { ProgressView(); Text("Leyendo Apple Salud…").padding(.leading, 6) }
            case .lista(let n) where n.vacia:
                Text("Apple Salud no devuelve datos. O no hay nada de esta noche o falta el permiso: Ajustes → Apps → Salud → Acceso a datos y dispositivos → Cumbre.")
                Button("Volver a leer") { Task { await lector.leer() } }
            case .lista(let n):
                fila("Dormido", n.sueno.map(horas))
                fila("Profundo", n.profundo.map(horas))
                fila("REM", n.rem.map(horas))
                fila("Variabilidad del pulso", n.variabilidad.map { "\(Int($0.rounded())) ms" })
                fila("Pulso en reposo", n.reposo.map { "\(Int($0.rounded())) ppm" })
                Button("Volver a leer") { Task { await lector.leer() } }
            case .fallo(let m):
                Text("No se puede leer Apple Salud: \(m)").foregroundStyle(.red)
                Button("Volver a probar") { Task { await lector.leer() } }
            }
        } header: { Text("Tu noche, de Apple Salud") } footer: { Text("Se lee en este aparato y no sale de él.") }
    }

    private func fila(_ t: String, _ v: String?) -> some View { LabeledContent(t, value: v ?? "Sin dato") }
    private func horas(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded())
        return "\(m / 60) h \(m % 60) min"
    }
}
