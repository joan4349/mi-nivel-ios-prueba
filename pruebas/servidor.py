# Hace de NAS en las pruebas del simulador: sirve la página y guarda el envío (inventado) que hace la app.
import http.server, os, sys

destino = os.path.abspath(sys.argv[1])

class NAS(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a):
        super().__init__(*a, directory=os.path.dirname(os.path.abspath(__file__)))

    def do_POST(self):
        cuerpo = self.rfile.read(int(self.headers['Content-Length']))
        ok = self.path == '/api/entreno' and self.headers.get('Authorization') == 'Bearer ejemplo'
        if ok:
            open(destino, 'wb').write(cuerpo)
        self.send_response(200 if ok else 401)
        self.end_headers()

http.server.ThreadingHTTPServer(('127.0.0.1', 8000), NAS).serve_forever()
