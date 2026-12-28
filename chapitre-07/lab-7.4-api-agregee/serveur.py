#!/usr/bin/env python3
"""Un serveur d'API agrégé : /apis/lab-74.kav.example/v1, sans CRD et sans etcd.

La ressource « couts » est calculée à chaque lecture, à partir des pods.
"""
import http.server, json, re, ssl, urllib.request

GV = "lab-74.kav.example/v1"
SA = "/var/run/secrets/kubernetes.io/serviceaccount/"
PRIX_CPU, PRIX_GIO = 24.0, 3.2            # euros par mois, pour un cœur et pour un Gio


def api(methode, chemin, corps=None):
    requete = urllib.request.Request("https://kubernetes.default.svc" + chemin, method=methode,
                                     data=None if corps is None else json.dumps(corps).encode())
    requete.add_header("Authorization", "Bearer " + open(SA + "token").read())
    requete.add_header("Content-Type", "application/json")
    return json.load(urllib.request.urlopen(requete, context=ssl.create_default_context(cafile=SA + "ca.crt"), timeout=5))


# L'API server principal publie ici l'autorité qui signe SES appels, et les noms qu'il présente.
CONFIANCE = api("GET", "/api/v1/namespaces/kube-system/configmaps/extension-apiserver-authentication")["data"]
NOMS_ADMIS = json.loads(CONFIANCE["requestheader-allowed-names"])


def nombre(q):
    unites = {"m": 1e-3, "Ki": 2**10, "Mi": 2**20, "Gi": 2**30, "k": 1e3, "M": 1e6, "G": 1e9}
    valeur, unite = re.fullmatch(r"([0-9.]+)(\D*)", q).groups()
    return float(valeur) * unites.get(unite, 1)


def cout(pod):
    demandes = [c.get("resources", {}).get("requests", {}) for c in pod["spec"]["containers"]]
    cpu = sum(nombre(d.get("cpu", "0")) for d in demandes)
    memoire = sum(nombre(d.get("memory", "0")) for d in demandes) / 2**30
    return {"apiVersion": GV, "kind": "Cout",
            "metadata": {k: pod["metadata"][k] for k in ("name", "namespace", "creationTimestamp")},
            "cpu": round(cpu, 3), "memoireGio": round(memoire, 3), "eurosParMois": round(cpu * PRIX_CPU + memoire * PRIX_GIO, 2)}


def tableau(couts):
    colonnes = [("Name", "string"), ("CPU", "number"), ("Mémoire Gio", "number"), ("Euros/mois", "number")]
    return {"apiVersion": "meta.k8s.io/v1", "kind": "Table", "metadata": {},
            "columnDefinitions": [{"name": n, "type": t, "format": "name" if n == "Name" else "", "description": n, "priority": 0}
                                  for n, t in colonnes],
            "rows": [{"cells": [c["metadata"]["name"], c["cpu"], c["memoireGio"], c["eurosParMois"]],
                      "object": {"apiVersion": "meta.k8s.io/v1", "kind": "PartialObjectMetadata", "metadata": c["metadata"]}}
                     for c in couts]}


class Refus(Exception):
    pass


class Serveur(http.server.BaseHTTPRequestHandler):
    def repondre(self, code, objet):
        corps = json.dumps(objet).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(corps)))
        self.end_headers()
        self.wfile.write(corps)

    def identite(self):
        """X-Remote-User n'est crédible que si l'appelant présente le certificat du front proxy."""
        certificat = self.connection.getpeercert()
        noms = [v for rdn in (certificat or {}).get("subject", ()) for k, v in rdn if k == "commonName"]
        if not noms or (NOMS_ADMIS and noms[0] not in NOMS_ADMIS):
            raise Refus(401, "Unauthorized", "certificat du front proxy absent ou inconnu")
        return self.headers["X-Remote-User"], self.headers.get_all("X-Remote-Group", [])

    def autoriser(self, utilisateur, groupes, espace, nom):
        """RBAC reste chez Kubernetes : on lui pose la question."""
        avis = api("POST", "/apis/authorization.k8s.io/v1/subjectaccessreviews", {
            "apiVersion": "authorization.k8s.io/v1", "kind": "SubjectAccessReview",
            "spec": {"user": utilisateur, "groups": groupes, "resourceAttributes": {
                "group": GV.split("/")[0], "version": "v1", "resource": "couts", "namespace": espace, "name": nom,
                "verb": "get" if nom else "list"}}})
        if not avis["status"]["allowed"]:
            raise Refus(403, "Forbidden", f"{utilisateur} n'a pas le droit de lire les coûts")

    def do_GET(self):
        chemin = self.path.split("?")[0].rstrip("/")
        if chemin == "/healthz":
            return self.repondre(200, {})
        try:
            qui = self.identite()
            if chemin == f"/apis/{GV}":                       # la découverte : ce que lit « kubectl api-resources »
                return self.repondre(200, {"apiVersion": "v1", "kind": "APIResourceList", "groupVersion": GV, "resources": [
                    {"name": "couts", "singularName": "cout", "namespaced": True, "kind": "Cout", "verbs": ["get", "list"]}]})
            trouve = re.fullmatch(rf"/apis/{GV}(?:/namespaces/([^/]+))?/couts(?:/([^/]+))?", chemin)
            if not trouve:
                raise Refus(404, "NotFound", chemin)
            espace, nom = trouve.group(1) or "", trouve.group(2) or ""
            self.autoriser(*qui, espace, nom)
            pods = api("GET", f"/api/v1/namespaces/{espace}/pods" if espace else "/api/v1/pods")["items"]
            couts = [cout(p) for p in pods if not nom or p["metadata"]["name"] == nom]
            if nom and not couts:
                raise Refus(404, "NotFound", f'couts "{nom}" introuvable')
            if "as=Table" in self.headers.get("Accept", ""):
                return self.repondre(200, tableau(couts))
            self.repondre(200, couts[0] if nom else {"apiVersion": GV, "kind": "CoutList", "metadata": {}, "items": couts})
        except Refus as r:
            code, raison, message = r.args
            self.repondre(code, {"apiVersion": "v1", "kind": "Status", "status": "Failure", "code": code, "reason": raison, "message": message})

    def log_message(self, *_):
        print(self.headers.get("X-Remote-User", "-"), self.path if hasattr(self, "path") else "", flush=True)


serveur = http.server.ThreadingHTTPServer(("", 8443), Serveur)
tls = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH, cadata=CONFIANCE["requestheader-client-ca-file"])
tls.load_cert_chain("/tls/tls.crt", "/tls/tls.key")
tls.verify_mode = ssl.CERT_OPTIONAL                           # absent : refusé plus loin. Présent et faux : refusé ici
serveur.socket = tls.wrap_socket(serveur.socket, server_side=True, do_handshake_on_connect=False)
serveur.serve_forever()
