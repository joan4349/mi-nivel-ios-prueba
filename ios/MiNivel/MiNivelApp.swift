// Cumbre como app propia: la app de siempre a pantalla completa más lo que solo puede hacer una app
// instalada (leer Apple Salud, recordatorio propio, audio con la pantalla apagada y Siri).
import AVFoundation
import SwiftUI

@main
struct MiNivelApp: App {
    @UIApplicationDelegateAdaptor(Avisos.self) private var avisos

    init() {
        // Sin esto, el audio se corta al apagar la pantalla o con el interruptor de silencio puesto.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    var body: some Scene {
        WindowGroup { Raiz() }
    }
}

/// Lo que se recuerda en el aparato y la pantalla que hay que abrir.
@MainActor
final class Navegacion: ObservableObject {
    static let compartida = Navegacion()

    @Published var direccion: URL? {
        didSet { UserDefaults.standard.set(direccion?.absoluteString, forKey: "direccion") }
    }
    /// Pantalla pedida desde fuera (Siri o el recordatorio), por ejemplo «#/10min».
    @Published var pantalla: String?
    @Published var recargas = 0

    private init() {
        // En la compilación se puede pasar «-direccion http://localhost:8000» para las capturas.
        direccion = UserDefaults.standard.string(forKey: "direccion").flatMap(URL.init(string:))
    }

    /// Acepta «mi-nas.red.ts.net» o la dirección entera. Solo https; http, únicamente en localhost.
    static func validar(_ texto: String) -> URL? {
        var t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let u = URLComponents(string: t), let host = u.host, !host.isEmpty else { return nil }
        guard u.scheme == "https" || (u.scheme == "http" && host == "localhost") else { return nil }
        var limpia = URLComponents()
        limpia.scheme = u.scheme
        limpia.host = host
        limpia.port = u.port
        limpia.path = "/"
        return limpia.url
    }
}

struct Raiz: View {
    @StateObject private var nav = Navegacion.compartida
    @Environment(\.scenePhase) private var fase
    @State private var panel = UserDefaults.standard.bool(forKey: "abrirPanel")

    var body: some View {
        if let direccion = nav.direccion {
            ZStack(alignment: .trailing) {
                PantallaWeb(direccion: direccion, pantalla: $nav.pantalla)
                    .id("\(direccion.absoluteString)-\(nav.recargas)")
                    .ignoresSafeArea()
                BotonPanel { panel = true }
            }
            .background(Color("Fondo").ignoresSafeArea())
            .sheet(isPresented: $panel) { Panel() }
            .onChange(of: fase, initial: true) { if fase == .active { Task { await Sincronia.compartida.alAbrir() } } }
        } else {
            Bienvenida()
        }
    }
}

/// Pestañita en el borde derecho; se puede subir y bajar para que no tape nada.
struct BotonPanel: View {
    let abrir: () -> Void
    @AppStorage("alturaBoton") private var altura = 0.0
    @GestureState private var arrastre = 0.0

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 48)
            .background(.black.opacity(0.45), in: UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14))
            .frame(width: 44, height: 56, alignment: .trailing)
            .contentShape(Rectangle())
            .offset(y: altura + arrastre)
            .onTapGesture(perform: abrir)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($arrastre) { v, e, _ in e = v.translation.height }
                    .onEnded { v in altura = min(280, max(-280, altura + v.translation.height)) }
            )
            .accessibilityLabel("Salud y ajustes")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, abrir)
    }
}

struct Bienvenida: View {
    @State private var texto = ""
    @State private var error = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "mountain.2.fill").font(.system(size: 52)).foregroundStyle(.orange)
            Text("Cumbre").font(.largeTitle.bold())
            Text("Pega la dirección segura con la que abres Cumbre en Safari. Solo hay que hacerlo una vez.")
                .foregroundStyle(.secondary)
            TextField("https://…ts.net", text: $texto)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(entrar)
            if error {
                Text("Esa dirección no vale: tiene que empezar por https://").font(.footnote).foregroundStyle(.red)
            }
            Button(action: entrar) { Text("Entrar").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Spacer()
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: 520)
    }

    private func entrar() {
        guard let url = Navegacion.validar(texto) else { error = true; return }
        Navegacion.compartida.direccion = url
    }
}
