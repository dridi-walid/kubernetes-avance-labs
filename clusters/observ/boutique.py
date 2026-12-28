#!/usr/bin/env python3
"""Une petite boutique instrumentée, sans dépendance.

Métriques : compteur par route et par code, histogramme de durée, exemplaires (trace_id).
Journaux  : une ligne JSON par requête, avec le même trace_id.
Réglages  : /reglage?erreurs=0.05&lenteur=0.02 (parts de requêtes en échec, et lentes).
"""
import http.server, json, os, random, sys, threading, time, urllib.parse

ROUTES = ("/panier", "/paiement")
BORNES = (0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5)
verrou = threading.Lock()
compteurs = {(r, c): 0 for r in ROUTES for c in ("200", "500")}      # à zéro dès le départ : sinon rate() rate le premier
seaux = {r: [0] * (len(BORNES) + 1) for r in ROUTES}
sommes = {r: 0.0 for r in ROUTES}
exemplaires = {}
reglage = {"erreurs": 0.0, "lenteur": 0.0}


def metriques():
    lignes = ["# TYPE boutique_requetes counter", "# HELP boutique_requetes Requêtes traitées."]
    with verrou:
        for (route, code), n in compteurs.items():
            lignes.append(f'boutique_requetes_total{{route="{route}",code="{code}"}} {n}')
        lignes += ["# TYPE boutique_duree_seconds histogram", "# UNIT boutique_duree_seconds seconds",
                   "# HELP boutique_duree_seconds Durée des requêtes."]
        for route in ROUTES:
            cumul = 0
            for i, borne in enumerate([*BORNES, "+Inf"]):
                cumul += seaux[route][i]
                ligne = f'boutique_duree_seconds_bucket{{route="{route}",le="{borne}"}} {cumul}'
                if (route, i) in exemplaires:
                    trace, duree, quand = exemplaires[route, i]
                    ligne += f' # {{trace_id="{trace}"}} {duree:.4f} {quand:.3f}'
                lignes.append(ligne)
            lignes += [f'boutique_duree_seconds_sum{{route="{route}"}} {sommes[route]:.4f}',
                       f'boutique_duree_seconds_count{{route="{route}"}} {cumul}']
    return "\n".join([*lignes, "# EOF", ""])


class Boutique(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def repondre(self, code, corps, genre="text/plain; charset=utf-8"):
        donnees = corps.encode()
        self.send_response(code)
        self.send_header("Content-Type", genre)
        self.send_header("Content-Length", str(len(donnees)))
        self.end_headers()
        self.wfile.write(donnees)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        if url.path == "/metrics":
            return self.repondre(200, metriques(), "application/openmetrics-text; version=1.0.0; charset=utf-8")
        if url.path == "/reglage":
            for cle, valeur in urllib.parse.parse_qsl(url.query):
                if cle in reglage:
                    reglage[cle] = float(valeur)
            return self.repondre(200, json.dumps(reglage) + "\n")
        if url.path not in ROUTES:                                   # surtout pas de compteur par chemin inconnu
            return self.repondre(200 if url.path == "/sante" else 404, "\n")
        debut, trace = time.time(), f"{random.getrandbits(128):032x}"
        lente, echec = random.random() < reglage["lenteur"], random.random() < reglage["erreurs"]
        time.sleep(random.uniform(0.6, 0.9) if lente else random.uniform(0.002, 0.02))
        code = "500" if echec else "200"
        duree = time.time() - debut
        i = next((i for i, b in enumerate(BORNES) if duree <= b), len(BORNES))
        with verrou:
            compteurs[url.path, code] += 1
            seaux[url.path][i] += 1
            sommes[url.path] += duree
            exemplaires[url.path, i] = (trace, duree, debut)
        message = "stock indisponible" if echec else "verrou attendu sur la table stock" if lente else "ok"
        print(json.dumps({"niveau": "error" if echec else "warn" if lente else "info", "route": url.path, "code": code,
                          "duree": round(duree, 4), "trace_id": trace, "message": message}, ensure_ascii=False), flush=True)
        self.repondre(int(code), message + "\n")

    def do_POST(self):                                               # reçoit les notifications d'Alertmanager
        corps = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for alerte in corps["alerts"]:
            print(json.dumps({"alerte": alerte["labels"]["alertname"], "etat": alerte["status"], "gravite": alerte["labels"].get("gravite"),
                              "resume": alerte["annotations"].get("resume")}, ensure_ascii=False), flush=True)
        self.repondre(200, "\n")

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer.request_queue_size = 128
serveur = http.server.ThreadingHTTPServer(("", int(os.environ.get("PORT", "8080"))), Boutique)
sys.stdout.reconfigure(line_buffering=True)
serveur.serve_forever()
