// Lee Apple Salud (lo que apuntan el Apple Watch, el iPhone y la báscula) y lo convierte en días con el
// formato que entiende el NAS del usuario. De este aparato solo sale hacia ese NAS, y solo si se pone la clave.
import HealthKit

struct EntrenoDia: Codable, Equatable {
    var tipo: String
    var minutos: Int
    var kcal: Int?
    var fc_media: Int?
    var fc_max: Int?
}

struct Muestra: Codable, Equatable { var hora: String; var ppm: Int }

/// Los nombres son los de /api/entreno: no se cambian sin cambiar el NAS.
struct Dia: Codable, Identifiable, Equatable {
    var id: String { fecha }
    var fecha: String
    var pasos: Int?
    var minutos_ejercicio: Int?
    var kcal_activas: Int?
    var fc_reposo: Double?
    var entrenos: [EntrenoDia] = []
    var sueno_min: Int?
    var profundo_min: Int?
    var rem_min: Int?
    var despierto_min: Int?
    var acostarse: String?
    var despertar: String?
    var vfc_ms: Double?
    var vfc_lecturas: Int?
    var respiracion: Double?
    var spo2_noche: Double?
    var vo2max: Double?
    var peso_kg: Double?
    var grasa_pct: Double?
    var masa_magra_kg: Double?
    var fc_muestras: [Muestra]?

    var vacio: Bool { var d = self; d.fecha = ""; return d == Dia(fecha: "") }
}

struct Perfil: Codable { var edad: Int?; var sexo: String?; var altura_cm: Double? }
struct Envio: Codable { var dias: [Dia]; var perfil: Perfil? }

struct Salud {
    private let almacen = HKHealthStore()
    private let cal = Calendar.current

    private static let cantidades: [HKQuantityTypeIdentifier] = [
        .stepCount, .appleExerciseTime, .activeEnergyBurned, .restingHeartRate, .heartRate, .heartRateVariabilitySDNN,
        .respiratoryRate, .oxygenSaturation, .vo2Max, .bodyMass, .bodyFatPercentage, .leanBodyMass, .height,
    ]

    func pedirPermiso() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw Fallo.sinSalud }
        var tipos = Set<HKObjectType>(Self.cantidades.map { HKQuantityType($0) })
        tipos.formUnion([HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)])
        try await almacen.requestAuthorization(toShare: [], read: tipos)
    }

    enum Fallo: LocalizedError {
        case sinSalud
        var errorDescription: String? { "Este aparato no tiene Apple Salud." }
    }

    func leer(dias cuantos: Int) async throws -> Envio {
        let hoy = cal.startOfDay(for: Date())
        let desde = cal.date(byAdding: .day, value: 1 - cuantos, to: hoy)!
        var porFecha: [String: Dia] = [:]
        for i in 0..<cuantos {
            let f = Self.fecha(cal.date(byAdding: .day, value: i, to: desde)!)
            porFecha[f] = Dia(fecha: f)
        }
        func poner(_ valores: [String: Double], _ campo: (inout Dia, Double) -> Void) {
            for (f, v) in valores where porFecha[f] != nil { campo(&porFecha[f]!, v) }
        }
        let ppm = HKUnit.count().unitDivided(by: .minute())
        let r1 = { (x: Double) in (x * 10).rounded() / 10 }

        // Sumas y medias por día: Apple ya quita lo que el reloj y el iPhone cuentan dos veces.
        poner(try await porDia(.stepCount, .count(), .cumulativeSum, desde)) { $0.pasos = Int($1.rounded()) }
        poner(try await porDia(.appleExerciseTime, .minute(), .cumulativeSum, desde)) { $0.minutos_ejercicio = Int($1.rounded()) }
        poner(try await porDia(.activeEnergyBurned, .kilocalorie(), .cumulativeSum, desde)) { $0.kcal_activas = Int($1.rounded()) }
        poner(try await porDia(.restingHeartRate, ppm, .discreteAverage, desde)) { $0.fc_reposo = r1($1) }
        poner(try await porDia(.vo2Max, HKUnit(from: "ml/kg*min"), .discreteAverage, desde)) { $0.vo2max = r1($1) }
        poner(try await porDia(.bodyMass, .gramUnit(with: .kilo), .discreteAverage, desde)) { $0.peso_kg = r1($1) }
        poner(try await porDia(.bodyFatPercentage, .percent(), .discreteAverage, desde)) { $0.grasa_pct = r1($1 * 100) }
        poner(try await porDia(.leanBodyMass, .gramUnit(with: .kilo), .discreteAverage, desde)) { $0.masa_magra_kg = r1($1) }

        // La noche: la que TERMINA ese día. Las lecturas del mediodía no cuentan (las mueve el ejercicio).
        for (f, xs) in try await nocturnas(.heartRateVariabilitySDNN, .secondUnit(with: .milli), desde) where porFecha[f] != nil {
            porFecha[f]!.vfc_ms = r1(Self.media(xs))
            porFecha[f]!.vfc_lecturas = xs.count
        }
        poner(try await nocturnas(.respiratoryRate, ppm, desde).mapValues(Self.media)) { $0.respiracion = r1($1) }
        poner(try await nocturnas(.oxygenSaturation, .percent(), desde).mapValues(Self.media)) { $0.spo2_noche = r1($1 * 100) }
        for (f, n) in try await noches(desde) where porFecha[f] != nil {
            porFecha[f]!.sueno_min = n.dormido
            porFecha[f]!.profundo_min = n.profundo
            porFecha[f]!.rem_min = n.rem
            porFecha[f]!.despierto_min = n.despierto
            porFecha[f]!.acostarse = Self.hora(n.inicio)
            porFecha[f]!.despertar = Self.hora(n.fin)
        }
        for (f, e) in try await entrenos(desde, ppm) { porFecha[f]?.entrenos.append(e) }

        // Pulso cada 5 minutos, solo de los tres últimos días: pesa mucho.
        let tresDias = max(desde, cal.date(byAdding: .day, value: -2, to: hoy)!)
        for (momento, v) in try await coleccion(.heartRate, ppm, .discreteAverage, tresDias, DateComponents(minute: 5)) {
            let f = Self.fecha(momento)
            guard var d = porFecha[f] else { continue }
            d.fc_muestras = (d.fc_muestras ?? []) + [Muestra(hora: Self.hora(momento), ppm: Int(v.rounded()))]
            porFecha[f] = d
        }
        let lista = porFecha.values.filter { !$0.vacio }.sorted { $0.fecha < $1.fecha }
        return Envio(dias: lista, perfil: try? await perfil())
    }

    // MARK: consultas

    private func coleccion(_ id: HKQuantityTypeIdentifier, _ unidad: HKUnit, _ que: HKStatisticsOptions, _ desde: Date, _ cada: DateComponents) async throws -> [(Date, Double)] {
        let tipo = HKQuantityType(id)
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: tipo, predicate: HKQuery.predicateForSamples(withStart: desde, end: nil)),
            options: que, anchorDate: desde, intervalComponents: cada)
        var salida: [(Date, Double)] = []
        try await q.result(for: almacen).enumerateStatistics(from: desde, to: Date()) { s, _ in
            let c = que == .cumulativeSum ? s.sumQuantity() : s.averageQuantity()
            if let v = c?.doubleValue(for: unidad) { salida.append((s.startDate, v)) }
        }
        return salida
    }

    private func porDia(_ id: HKQuantityTypeIdentifier, _ u: HKUnit, _ que: HKStatisticsOptions, _ desde: Date) async throws -> [String: Double] {
        Dictionary(try await coleccion(id, u, que, desde, DateComponents(day: 1)).map { (Self.fecha($0.0), $0.1) }, uniquingKeysWith: { _, b in b })
    }

    private func nocturnas(_ id: HKQuantityTypeIdentifier, _ u: HKUnit, _ desde: Date) async throws -> [String: [Double]] {
        let filtro = HKQuery.predicateForSamples(withStart: desde.addingTimeInterval(-6 * 3600), end: nil)
        let xs = try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: filtro)], sortDescriptors: []).result(for: almacen)
        var salida: [String: [Double]] = [:]
        for x in xs {
            let h = cal.component(.hour, from: x.startDate)
            guard h >= 18 || h < 12 else { continue }
            salida[Self.noche(x.startDate), default: []].append(x.quantity.doubleValue(for: u))
        }
        return salida
    }

    struct Noche { var dormido: Int; var profundo: Int?; var rem: Int?; var despierto: Int?; var inicio: Date; var fin: Date }

    private func noches(_ desde: Date) async throws -> [String: Noche] {
        let filtro = HKQuery.predicateForSamples(withStart: desde.addingTimeInterval(-6 * 3600), end: nil)
        let xs = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: filtro)], sortDescriptors: []).result(for: almacen)
        var salida: [String: Noche] = [:]
        for (f, ms) in Dictionary(grouping: xs, by: { Self.noche($0.endDate) }) {
            func tramos(_ v: Set<HKCategoryValueSleepAnalysis>) -> [(Date, Date)] {
                Self.unir(ms.filter { m in HKCategoryValueSleepAnalysis(rawValue: m.value).map(v.contains) ?? false }.map { ($0.startDate, $0.endDate) })
            }
            let dormido = tramos(HKCategoryValueSleepAnalysis.allAsleepValues)
            // Las horas de acostarse y despertar son las del sueño largo; una siesta aparte no las mueve.
            guard let largo = Self.unir(dormido, hueco: 90 * 60).max(by: { $0.1.timeIntervalSince($0.0) < $1.1.timeIntervalSince($1.0) }) else { continue }
            func min(_ v: Set<HKCategoryValueSleepAnalysis>) -> Int? { let t = tramos(v); return t.isEmpty ? nil : Self.minutos(t) }
            salida[f] = Noche(dormido: Self.minutos(dormido), profundo: min([.asleepDeep]), rem: min([.asleepREM]), despierto: min([.awake]), inicio: largo.0, fin: largo.1)
        }
        return salida
    }

    private func entrenos(_ desde: Date, _ ppm: HKUnit) async throws -> [(String, EntrenoDia)] {
        let filtro = HKQuery.predicateForSamples(withStart: desde, end: nil)
        let xs = try await HKSampleQueryDescriptor(predicates: [.workout(filtro)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: almacen)
        return xs.filter { $0.duration >= 60 }.map { w in
            let fc = w.statistics(for: HKQuantityType(.heartRate))
            return (Self.fecha(w.startDate), EntrenoDia(
                tipo: Self.nombre(w.workoutActivityType), minutos: Int((w.duration / 60).rounded()),
                kcal: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity().map { Int($0.doubleValue(for: .kilocalorie()).rounded()) },
                fc_media: fc?.averageQuantity().map { Int($0.doubleValue(for: ppm).rounded()) },
                fc_max: fc?.maximumQuantity().map { Int($0.doubleValue(for: ppm).rounded()) }))
        }
    }

    private func perfil() async throws -> Perfil {
        var p = Perfil()
        if let n = (try? almacen.dateOfBirthComponents()).flatMap({ cal.date(from: $0) }) { p.edad = cal.dateComponents([.year], from: n, to: Date()).year }
        switch (try? almacen.biologicalSex())?.biologicalSex {
        case .male: p.sexo = "hombre"
        case .female: p.sexo = "mujer"
        default: break
        }
        let altura = try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.height))], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1).result(for: almacen).first
        p.altura_cm = altura.map { ($0.quantity.doubleValue(for: .meterUnit(with: .centi)) * 10).rounded() / 10 }
        return p
    }

    // MARK: cuentas

    /// Une ratos que se pisan (reloj, iPhone y otras apps apuntan la misma noche) para contarlos una vez.
    static func unir(_ tramos: [(Date, Date)], hueco: TimeInterval = 0) -> [(Date, Date)] {
        var salida: [(Date, Date)] = []
        for t in tramos.sorted(by: { $0.0 < $1.0 }) {
            if let u = salida.last, t.0 <= u.1.addingTimeInterval(hueco) { salida[salida.count - 1].1 = max(u.1, t.1) } else { salida.append(t) }
        }
        return salida
    }
    static func minutos(_ t: [(Date, Date)]) -> Int { Int((t.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 60).rounded()) }
    static func media(_ xs: [Double]) -> Double { xs.reduce(0, +) / Double(max(1, xs.count)) }

    static func fecha(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func hora(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }
    /// A partir de las 18:00 ya es la noche del día siguiente.
    static func noche(_ d: Date) -> String {
        Calendar.current.component(.hour, from: d) >= 18 ? fecha(Calendar.current.date(byAdding: .day, value: 1, to: d)!) : fecha(d)
    }

    static func nombre(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .traditionalStrengthTraining: return "Fuerza"
        case .functionalStrengthTraining: return "Fuerza funcional"
        case .coreTraining: return "Core"
        case .highIntensityIntervalTraining: return "HIIT"
        case .crossTraining: return "Entreno cruzado"
        case .running: return "Correr"
        case .walking: return "Caminar"
        case .hiking: return "Senderismo"
        case .cycling: return "Bici"
        case .swimming: return "Natación"
        case .rowing: return "Remo"
        case .elliptical: return "Elíptica"
        case .stairClimbing, .stairs: return "Escaleras"
        case .yoga: return "Yoga"
        case .pilates: return "Pilates"
        case .flexibility: return "Estiramientos"
        case .cooldown: return "Vuelta a la calma"
        case .soccer: return "Fútbol"
        case .basketball: return "Baloncesto"
        case .tennis: return "Tenis"
        case .paddleSports: return "Remo en tabla"
        case .boxing: return "Boxeo"
        case .climbing: return "Escalada"
        case .mixedCardio: return "Cardio"
        default: return "Otro"
        }
    }

    /// Datos inventados, solo para las capturas y la prueba de envío en el simulador.
    static func ejemplo() -> Envio {
        let hoy = Calendar.current.startOfDay(for: Date())
        let dias = (0..<30).map { i -> Dia in
            let x = Double((i * 37) % 11) / 10
            var d = Dia(fecha: fecha(Calendar.current.date(byAdding: .day, value: i - 29, to: hoy)!))
            d.pasos = 5200 + Int(x * 6000)
            d.minutos_ejercicio = 12 + Int(x * 60)
            d.kcal_activas = 320 + Int(x * 400)
            d.fc_reposo = 58 - x * 4
            d.sueno_min = 390 + Int(x * 80)
            d.profundo_min = 50
            d.rem_min = 90
            d.despierto_min = 15
            d.acostarse = "23:50"
            d.despertar = "07:10"
            d.vfc_ms = 45 + x * 15
            d.vfc_lecturas = 6
            d.respiracion = 14.2
            if i % 3 == 0 { d.entrenos = [EntrenoDia(tipo: "Fuerza", minutos: 60, kcal: 350, fc_media: 118, fc_max: 151)] }
            if i == 29 { d.fc_muestras = [Muestra(hora: "07:15", ppm: 62)] }
            return d
        }
        return Envio(dias: dias, perfil: Perfil(edad: 30, sexo: "hombre", altura_cm: 175))
    }
}
