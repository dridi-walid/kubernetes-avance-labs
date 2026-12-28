#!/usr/bin/env python3
"""Webhook de validation : une image doit figurer au catalogue de l'entreprise.

Le catalogue vit hors de Kubernetes. C'est ce qu'une règle CEL ne sait pas faire.
"""
import http.server, json, ssl, time

CONF = "/conf/"


def lire(nom):
    with open(CONF + nom) as f:
        return f.read().split()


class Webhook(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        revue = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        demande = revue["request"]
        time.sleep(float(lire("retard")[0]))                  # pour simuler une dépendance lente
        pod = demande["object"]["spec"]
        images = [c["image"] for c in pod["containers"] + pod.get("initContainers", [])]
        inconnues = [i for i in images if i not in lire("catalogue")]
        reponse = {"uid": demande["uid"], "allowed": not inconnues}
        if inconnues:
            reponse["status"] = {"code": 403, "message": "hors catalogue : " + ", ".join(inconnues)}
        corps = json.dumps({"apiVersion": "admission.k8s.io/v1", "kind": "AdmissionReview", "response": reponse}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(corps)))
        self.end_headers()
        self.wfile.write(corps)
        print("appel", demande["operation"], demande["namespace"], images, "accepté" if not inconnues else "refusé", flush=True)

    def do_GET(self):                                         # sonde
        self.send_response(200)
        self.end_headers()

    def log_message(self, *_):
        pass


serveur = http.server.ThreadingHTTPServer(("", 8443), Webhook)
tls = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
tls.load_cert_chain("/tls/tls.crt", "/tls/tls.key")
serveur.socket = tls.wrap_socket(serveur.socket, server_side=True, do_handshake_on_connect=False)
serveur.serve_forever()
