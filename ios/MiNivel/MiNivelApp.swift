// Prueba de la fase 0: una pantalla nativa mínima para comprobar que se compila sin Mac
// y que se puede ver una captura. Los números son inventados; no lee ningún dato real.
import HealthKit
import SwiftUI

@main
struct MiNivelApp: App {
    var body: some Scene {
        WindowGroup { Inicio() }
    }
}

struct Anillo: View {
    let valor: Double
    let color: Color
    let titulo: String

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: valor)
                    .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(valor * 100))")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
            }
            .frame(width: 104, height: 104)
            Text(titulo).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct Inicio: View {
    var body: some View {
        VStack(spacing: 24) {
            Text("Mi Nivel").font(.largeTitle.bold())
            Text("Prueba de compilación sin Mac").foregroundStyle(.secondary)
            HStack(spacing: 28) {
                Anillo(valor: 0.72, color: .green, titulo: "Recuperación")
                Anillo(valor: 0.85, color: .indigo, titulo: "Sueño")
            }
            Text(HKHealthStore.isHealthDataAvailable() ? "Apple Salud disponible" : "Apple Salud no disponible")
                .font(.footnote)
            Text("Datos de ejemplo").font(.caption).foregroundStyle(.tertiary)
        }
        .padding()
    }
}
