// Lleva los datos de Salud al NAS: cada vez que se abre la app (como mucho cada 15 minutos) o a mano.
import Foundation
import Security
import SwiftUI

/// La clave del NAS se guarda en el llavero del iPhone, no en un fichero.
enum Llavero {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "cumbre", kSecAttrAccount as String: "nas"]
    static func leer() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func guardar(_ clave: String) -> Bool {
        SecItemDelete(base as CFDictionary)
        if clave.isEmpty { return true }
        var q = base
        q[kSecValueData as String] = Data(clave.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

@MainActor
final class Sincronia: ObservableObject {
    static let compartida = Sincronia()

    @Published private(set) var dias: [Dia] = []
    @Published private(set) var ocupado = false
    @Published private(set) var error: String?
    @Published private(set) var enviado: String?
    /// Se pidió permiso de Salud alguna vez: a partir de ahí se lee solo al abrir.
    @AppStorage("saludActiva") private(set) var activa = false
    @AppStorage("historialEnviado") private var historialEnviado = false
    private var ultima = Date.distantPast
    private let demo = UserDefaults.standard.bool(forKey: "demo")

    func alAbrir() async {
        guard activa || demo, Date().timeIntervalSince(ultima) > 15 * 60 else { return }
        await actualizar()
    }

    func actualizar() async {
        guard !ocupado else { return }
        ocupado = true
        error = nil
        defer { ocupado = false }
        do {
            let envio: Envio
            if demo { envio = Salud.ejemplo() } else {
                let salud = Salud()
                try await salud.pedirPermiso()
                activa = true
                // 60 días: lo que el NAS usa como «tu normal».
                envio = try await salud.leer(dias: 60)
            }
            dias = envio.dias
            ultima = Date()
            guard !dias.isEmpty else { return }
            try await mandar(envio)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func mandar(_ envio: Envio) async throws {
        guard let direccion = Navegacion.compartida.direccion, let clave = demo ? "ejemplo" : Llavero.leer() else { return }
        var e = envio
        if historialEnviado { e.dias = Array(e.dias.suffix(10)) }
        var p = URLRequest(url: direccion.appendingPathComponent("api/entreno"), timeoutInterval: 30)
        p.httpMethod = "POST"
        p.setValue("Bearer \(clave)", forHTTPHeaderField: "Authorization")
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        p.httpBody = try JSONEncoder().encode(e)
        let (_, r) = try await URLSession.shared.data(for: p)
        switch (r as? HTTPURLResponse)?.statusCode {
        case 200:
            historialEnviado = true
            enviado = "Enviados \(e.dias.count) días a tu NAS a las \(Salud.hora(Date()))."
        case 401: throw Aviso("El NAS dice que la clave no es correcta.")
        case 403: throw Aviso("El NAS no acepta el envío: falta la clave en el NAS o no estás en tu red.")
        case let c: throw Aviso("El NAS ha contestado con el error \(c ?? 0).")
        }
    }

    struct Aviso: LocalizedError {
        let errorDescription: String?
        init(_ t: String) { errorDescription = t }
    }
}
