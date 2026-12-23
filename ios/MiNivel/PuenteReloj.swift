// El reloj no habla con el NAS: se lo pide al iPhone, que tiene la dirección y la clave.
import Foundation
import WatchConnectivity

final class PuenteReloj: NSObject, WCSessionDelegate {
    static let compartido = PuenteReloj()
    private static let acciones: Set<String> = ["siguiente", "serie", "saltar", "deshacer"]

    func empezar() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ s: WCSession, activationDidCompleteWith e: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }

    func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let accion = m["accion"] as? String, Self.acciones.contains(accion) else { return replyHandler(["error": "No entiendo al reloj."]) }
        let cuerpo = m["cuerpo"] as? Data
        Task {
            do { replyHandler(["datos": try await Self.pedir(accion, cuerpo)]) } catch { replyHandler(["error": error.localizedDescription]) }
        }
    }

    private static func pedir(_ accion: String, _ cuerpo: Data?) async throws -> Data {
        guard let direccion = await Navegacion.compartida.direccion else { throw Aviso("Abre Cumbre en el iPhone y pon la dirección.") }
        guard let clave = Llavero.leer() else { throw Aviso("Falta la clave: Cumbre en el iPhone, botón del corazón.") }
        var p = URLRequest(url: direccion.appendingPathComponent("api/fuerza/\(accion)").appending(queryItems: [URLQueryItem(name: "formato", value: "json")]), timeoutInterval: 15)
        p.httpMethod = "POST"
        p.setValue("Bearer \(clave)", forHTTPHeaderField: "Authorization")
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        p.httpBody = cuerpo ?? Data("{}".utf8)
        let (datos, r) = try await URLSession.shared.data(for: p)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Aviso("El NAS no lo ha aceptado.") }
        // La respuesta trae el gimnasio entero y no cabe en un mensaje al reloj: solo va lo que enseña.
        let todo = try JSONSerialization.jsonObject(with: datos) as? [String: Any] ?? [:]
        var corto: [String: Any] = [:]
        if let t = todo["terminado"] as? String { corto["terminado"] = t }
        if let s = todo["siguiente"] as? [String: Any] { corto["siguiente"] = s }
        return try JSONSerialization.data(withJSONObject: corto)
    }
}
