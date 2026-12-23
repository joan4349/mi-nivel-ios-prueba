import Charts
import SwiftUI

struct SeccionSalud: View {
    let abrir: (String) -> Void
    @ObservedObject private var s = Sincronia.compartida
    @State private var clave = ""
    @State private var hayClave = Llavero.leer() != nil
    @State private var avisoClave: String?

    private var hoy: Dia? { s.dias.last.flatMap { $0.fecha == Salud.fecha(Date()) ? $0 : nil } }

    var body: some View {
        Section {
            if let hoy {
                LabeledContent("Pasos", value: numero(hoy.pasos))
                LabeledContent("Ejercicio", value: hoy.minutos_ejercicio.map { "\($0) min" } ?? "Sin dato")
                LabeledContent("Dormido", value: hoy.sueno_min.map { "\($0 / 60) h \($0 % 60) min" } ?? "Sin dato")
                LabeledContent("Variabilidad", value: hoy.vfc_ms.map { "\(Int($0.rounded())) ms" } ?? "Sin dato")
                LabeledContent("Pulso en reposo", value: hoy.fc_reposo.map { "\(Int($0.rounded())) ppm" } ?? "Sin dato")
            }
            if s.ocupado { HStack { ProgressView(); Text("Leyendo Apple Salud…").padding(.leading, 6) } } else {
                Button(s.dias.isEmpty ? "Leer Apple Salud" : "Actualizar") { Task { await s.actualizar() } }
            }
            if let e = s.error { Text(e).foregroundStyle(.red) }
            if s.activa, !s.ocupado, s.error == nil, s.dias.isEmpty {
                Text("Apple Salud no devuelve nada. Revisa los permisos de Cumbre en la app Salud: tu foto → Apps.").foregroundStyle(.secondary)
            }
        } header: { Text("Hoy, de Apple Salud") }

        if s.dias.contains(where: { $0.pasos != nil }) {
            Section {
                grafica("Pasos", { $0.pasos.map(Double.init) }, .green)
                grafica("Horas dormidas", { $0.sueno_min.map { Double($0) / 60 } }, .indigo)
            } header: { Text("Últimos 14 días") }
        }

        Section {
            Button("Recuperación y guía de hoy") { abrir("#/recuperacion") }
            Button("Entreno y pasos") { abrir("#/entreno") }
            Button("Biología") { abrir("#/biologia") }
        } header: { Text("Estadísticas y guía en Cumbre") } footer: { Text("Se calculan en tu NAS con los datos que manda esta app.") }

        Section {
            if hayClave {
                Label("Clave guardada", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Quitar la clave", role: .destructive) { _ = Llavero.guardar(""); hayClave = false }
            } else {
                SecureField("Clave del gimnasio", text: $clave).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Guardar y enviar") {
                    if Llavero.guardar(clave.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        clave = ""
                        hayClave = true
                        avisoClave = nil
                        Task { await s.actualizar() }
                    } else { avisoClave = "El iPhone no ha dejado guardar la clave." }
                }.disabled(clave.isEmpty)
            }
            if let avisoClave { Text(avisoClave).foregroundStyle(.red) }
            if let e = s.enviado { Text(e).foregroundStyle(.secondary) }
        } header: { Text("Enviar a tu NAS") } footer: { Text("Es la misma clave que usas en Gimnasio. Tus datos solo van de este aparato a tu NAS.") }
    }

    private func numero(_ n: Int?) -> String { n.map { $0.formatted(.number.locale(Locale(identifier: "es_ES"))) } ?? "Sin dato" }

    private func grafica(_ titulo: String, _ valor: @escaping (Dia) -> Double?, _ color: Color) -> some View {
        let xs = s.dias.suffix(14).compactMap { d in valor(d).map { (dia: String(d.fecha.suffix(2)), v: $0) } }
        let media = xs.map(\.v).reduce(0, +) / Double(max(1, xs.count))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(titulo).font(.subheadline.weight(.semibold))
                Spacer()
                Text("Media \(media.formatted(.number.precision(.fractionLength(media < 100 ? 1 : 0)).locale(Locale(identifier: "es_ES"))))").font(.footnote).foregroundStyle(.secondary)
            }
            Chart(xs, id: \.dia) { x in
                BarMark(x: .value("Día", x.dia), y: .value(titulo, x.v)).foregroundStyle(color.gradient).cornerRadius(3)
                RuleMark(y: .value("Media", media)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.secondary)
            }
            .frame(height: 120)
        }
        .padding(.vertical, 4)
    }
}
