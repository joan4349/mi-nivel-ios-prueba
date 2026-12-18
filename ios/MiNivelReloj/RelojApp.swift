// Prueba de la fase 0: pantalla mínima del reloj (kilos con la corona) para comprobar que compila.
import SwiftUI

@main
struct MiNivelRelojApp: App {
    var body: some Scene {
        WindowGroup { Serie() }
    }
}

struct Serie: View {
    @State private var kilos = 60.0

    var body: some View {
        VStack(spacing: 6) {
            Text("Press banca").font(.headline)
            Text("Serie 2 de 3").font(.footnote).foregroundStyle(.secondary)
            Text(String(format: "%.1f kg", kilos))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .focusable()
                .digitalCrownRotation($kilos, from: 0, through: 300, by: 2.5, sensitivity: .medium)
            Button("Hecha") {}
        }
    }
}
