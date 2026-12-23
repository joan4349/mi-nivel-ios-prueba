import SwiftUI
import WebKit

struct PantallaWeb: View {
    let direccion: URL
    @Binding var pantalla: String?
    @State private var fallo: String?
    @State private var intento = 0

    var body: some View {
        ZStack {
            Web(direccion: direccion, pantalla: $pantalla, fallo: $fallo).id(intento)
            if let fallo {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.slash").font(.largeTitle)
                    Text("No llego a tu NAS").font(.title2.bold())
                    Text("Comprueba que Tailscale está encendido en este aparato y que el NAS no está apagado.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Text(fallo).font(.caption).foregroundStyle(.tertiary)
                    Button("Volver a probar") { self.fallo = nil; intento += 1 }.buttonStyle(.borderedProminent)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
            }
        }
    }
}

private struct Web: UIViewRepresentable {
    let direccion: URL
    @Binding var pantalla: String?
    @Binding var fallo: String?

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        // La web usa esto para saber que está instalada y no ofrecer «Añadir a inicio».
        c.userContentController.addUserScript(WKUserScript(
            source: "Object.defineProperty(navigator,'standalone',{get:()=>true});window.cumbreNativa='0.1.0';",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Con la clave ya puesta en la app, el Gimnasio de la web no la vuelve a pedir.
        if let clave = Llavero.leer(), let js = try? String(data: JSONEncoder().encode(clave), encoding: .utf8) {
            c.userContentController.addUserScript(WKUserScript(
                source: "if(location.origin===\(origen)&&!localStorage.getItem('mi-nivel:clave-gimnasio'))localStorage.setItem('mi-nivel:clave-gimnasio',\(js));",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = context.coordinator
        w.uiDelegate = context.coordinator
        w.allowsBackForwardNavigationGestures = true
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.isOpaque = false
        w.backgroundColor = UIColor(named: "Fondo")
        w.load(URLRequest(url: destino(pantalla)))
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        context.coordinator.padre = self
        guard let p = pantalla else { return }
        if w.url != nil, let js = try? String(data: JSONEncoder().encode(p), encoding: .utf8) {
            w.evaluateJavaScript("location.hash=\(js)")
        } else {
            w.load(URLRequest(url: destino(p)))
        }
        DispatchQueue.main.async { pantalla = nil }
    }

    /// «https://host» entre comillas, para comparar en la web: la clave no se escribe en ninguna otra página.
    private var origen: String { "'" + direccion.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "'" }

    private func destino(_ p: String?) -> URL {
        guard let p else { return direccion }
        return URL(string: direccion.absoluteString + p) ?? direccion
    }

    final class Coordinador: NSObject, WKNavigationDelegate, WKUIDelegate {
        var padre: Web
        init(_ p: Web) { padre = p }

        private func esDeCasa(_ u: URL?) -> Bool {
            u?.host == padre.direccion.host && u?.port == padre.direccion.port && u?.scheme == padre.direccion.scheme
        }

        // Lo que no es de Cumbre se abre en Safari, no dentro de la app.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let u = a.request.url, a.targetFrame?.isMainFrame ?? true else { return decisionHandler(.allow) }
            if esDeCasa(u) || ["about", "blob", "data"].contains(u.scheme ?? "") { return decisionHandler(.allow) }
            UIApplication.shared.open(u)
            decisionHandler(.cancel)
        }

        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url {
                if esDeCasa(u) { w.load(a.request) } else { UIApplication.shared.open(u) }
            }
            return nil
        }

        // El micrófono y la cámara, solo para la propia Cumbre (iOS pregunta igualmente la primera vez).
        func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo,
                     type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(o.host == padre.direccion.host ? .grant : .deny)
        }

        // Los avisos de la web (alert y confirm) no salen en una app si no se pintan aquí.
        func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo,
                     completionHandler: @escaping () -> Void) {
            avisar(w, m, cancelar: false) { _ in completionHandler() }
        }

        func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo,
                     completionHandler: @escaping (Bool) -> Void) {
            avisar(w, m, cancelar: true, fin: completionHandler)
        }

        private func avisar(_ w: WKWebView, _ m: String, cancelar: Bool, fin: @escaping (Bool) -> Void) {
            var c = w.window?.rootViewController
            while let otro = c?.presentedViewController { c = otro }
            guard let c else { return fin(false) }
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            if cancelar { a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in fin(false) }) }
            a.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in fin(true) })
            c.present(a, animated: true)
        }

        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            if (e as NSError).code == NSURLErrorCancelled || (e as NSError).code == 102 { return }
            padre.fallo = e.localizedDescription
        }

        // iOS cierra la web si falta memoria: se recarga sola en vez de quedarse en blanco.
        func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }
    }
}
