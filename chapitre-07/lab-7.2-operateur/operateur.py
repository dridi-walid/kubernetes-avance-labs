#!/usr/bin/env python3
"""Un opérateur complet, sans framework : on y voit chaque mécanisme.

Pour chaque Site, il garde en place une ConfigMap, un Deployment et un Service,
inscrit le domaine dans un annuaire, écrit le status, et nettoie à la suppression.
"""
import datetime, json, os, queue, signal, ssl, sys, threading, time, urllib.error, urllib.request

GROUPE, NOM = "lab-72.kav.example", "operateur-sites"
FINALISEUR = f"{GROUPE}/annuaire"
SITES = f"/apis/{GROUPE}/v1/namespaces/{{}}/sites"
ESPACE, MOI = os.environ["ESPACE"], os.environ["HOSTNAME"]
SA = "/var/run/secrets/kubernetes.io/serviceaccount/"
TLS = ssl.create_default_context(cafile=SA + "ca.crt")


def journal(*mots):
    print(f"{time.time() % 86400:.1f}", *mots, flush=True)


def api(methode, chemin, corps=None, genre="application/json", delai=10):
    requete = urllib.request.Request("https://kubernetes.default.svc" + chemin, method=methode,
                                     data=None if corps is None else json.dumps(corps).encode())
    requete.add_header("Authorization", "Bearer " + open(SA + "token").read())  # relu : le jeton tourne
    requete.add_header("Content-Type", genre)
    return urllib.request.urlopen(requete, context=TLS, timeout=delai)


def lire(chemin):
    try:
        return json.load(api("GET", chemin))
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


def appliquer(chemin, objet):
    """Server-side apply : créer ou corriger, sans toucher aux champs des autres."""
    return json.load(api("PATCH", f"{chemin}?fieldManager={NOM}&force=true", objet, "application/apply-patch+yaml"))


# ---------------------------------------------------------------- réconciliation
def reconcilier(espace, nom):
    """Compare le voulu et le réel, corrige l'écart. Peut être rappelée cent fois sans effet."""
    chemin = SITES.format(espace) + "/" + nom
    site = lire(chemin)
    if site is None:
        return
    meta, spec = site["metadata"], site["spec"]
    annuaire = f"/api/v1/namespaces/{ESPACE}/configmaps/annuaire"

    if meta.get("deletionTimestamp"):                        # suppression demandée : nettoyer dehors, puis lâcher
        if FINALISEUR in meta.get("finalizers", []):
            api("PATCH", annuaire, {"data": {spec["domaine"]: None}}, "application/merge-patch+json")
            finaliseurs = [f for f in meta["finalizers"] if f != FINALISEUR]
            api("PATCH", chemin, {"metadata": {"finalizers": finaliseurs, "resourceVersion": meta["resourceVersion"]}},
                "application/merge-patch+json")
            journal(nom, "domaine retiré de l'annuaire")
        return
    if FINALISEUR not in meta.get("finalizers", []):         # poser le finaliseur AVANT toute action extérieure
        finaliseurs = meta.get("finalizers", []) + [FINALISEUR]
        api("PATCH", chemin, {"metadata": {"finalizers": finaliseurs, "resourceVersion": meta["resourceVersion"]}},
            "application/merge-patch+json")
    api("PATCH", annuaire, {"data": {spec["domaine"]: f"{nom}.{espace}"}}, "application/merge-patch+json")

    commun = {"name": nom, "namespace": espace, "labels": {"app": nom, "app.kubernetes.io/managed-by": NOM},
              "ownerReferences": [{"apiVersion": f"{GROUPE}/v1", "kind": "Site", "name": nom, "uid": meta["uid"],
                                   "controller": True, "blockOwnerDeletion": True}]}
    appliquer(f"/api/v1/namespaces/{espace}/configmaps/{nom}",
              {"apiVersion": "v1", "kind": "ConfigMap", "metadata": commun, "data": {"index.html": spec["page"] + "\n"}})
    appliquer(f"/api/v1/namespaces/{espace}/services/{nom}",
              {"apiVersion": "v1", "kind": "Service", "metadata": commun,
               "spec": {"selector": {"app": nom}, "ports": [{"port": 80, "targetPort": 8080}]}})
    deploiement = appliquer(f"/apis/apps/v1/namespaces/{espace}/deployments/{nom}", {
        "apiVersion": "apps/v1", "kind": "Deployment", "metadata": commun,
        "spec": {"replicas": spec["replicas"], "selector": {"matchLabels": {"app": nom}},
                 "template": {"metadata": {"labels": {"app": nom}}, "spec": {
                     "terminationGracePeriodSeconds": 0,
                     "containers": [{"name": "web", "image": "busybox:1.38.0",
                                     "command": ["httpd", "-f", "-p", "8080", "-h", "/www"],
                                     "readinessProbe": {"httpGet": {"port": 8080}, "periodSeconds": 1},
                                     "resources": {"requests": {"cpu": "10m", "memory": "8Mi"}},
                                     "volumeMounts": [{"name": "page", "mountPath": "/www"}]}],
                     "volumes": [{"name": "page", "configMap": {"name": nom}}]}}}})

    prets = deploiement.get("status", {}).get("readyReplicas", 0)
    pret = "True" if prets >= spec["replicas"] else "False"
    ancienne = next((c for c in site.get("status", {}).get("conditions", []) if c["type"] == "Ready"), {})
    maintenant = datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
    status = {"observedGeneration": meta["generation"], "replicas": prets, "conditions": [
        {"type": "Ready", "status": pret, "reason": "Complet" if pret == "True" else "EnCours",
         "message": f"{prets} pod(s) prêt(s) sur {spec['replicas']}", "observedGeneration": meta["generation"],
         "lastTransitionTime": ancienne["lastTransitionTime"] if ancienne.get("status") == pret else maintenant}]}
    if status != site.get("status"):                         # écrire pour rien réveillerait tout le monde
        api("PATCH", chemin + "/status", {"status": status}, "application/merge-patch+json")
        journal(nom, status["conditions"][0]["message"])


# ---------------------------------------------------------------- observation et file de travail
file, en_attente, verrou = queue.Queue(), set(), threading.Lock()


def ajouter(cle):
    with verrou:                                             # dix événements pour un objet : un seul passage
        if cle not in en_attente:
            en_attente.add(cle)
            file.put(cle)


def observer(chemin, cle_de):
    """LIST puis WATCH. À la moindre coupure, on recommence par LIST : rien ne peut être manqué."""
    while True:
        try:
            liste = json.load(api("GET", chemin))
            for objet in liste["items"]:
                ajouter(cle_de(objet))
            version = liste["metadata"]["resourceVersion"]
            suite = f"{chemin}{'&' if '?' in chemin else '?'}watch=1&allowWatchBookmarks=true&timeoutSeconds=300&resourceVersion={version}"
            for ligne in api("GET", suite, delai=310):
                evenement = json.loads(ligne)
                if evenement["type"] == "ERROR":             # 410 Gone : l'historique est trop vieux
                    break
                if evenement["type"] != "BOOKMARK":
                    ajouter(cle_de(evenement["object"]))
        except Exception as e:
            journal("observation interrompue :", e)
            time.sleep(1)


def du_site(objet):
    return objet["metadata"]["namespace"], objet["metadata"]["name"]


def travailler():
    echecs = {}
    while True:
        cle = file.get()
        with verrou:
            en_attente.discard(cle)                          # avant le travail : un nouvel événement sera retenu
        try:
            reconcilier(*cle)
            echecs.pop(cle, None)
        except Exception as e:
            echecs[cle] = echecs.get(cle, 0) + 1
            attente = min(0.2 * 2 ** echecs[cle], 60)        # délai exponentiel, jamais de boucle serrée
            journal(cle[1], f"échec {echecs[cle]}, nouvel essai dans {attente:.1f} s :", e)
            threading.Timer(attente, ajouter, [cle]).start()


# ---------------------------------------------------------------- un seul actif à la fois
def diriger(duree=6):
    """Élection par un objet Lease. resourceVersion garantit qu'un seul gagne."""
    chemin = f"/apis/coordination.k8s.io/v1/namespaces/{ESPACE}/leases"
    chef, vu, depuis = False, None, time.monotonic()
    while True:
        try:
            bail = lire(f"{chemin}/{NOM}")
            maintenant = datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
            voulu = {"holderIdentity": MOI, "leaseDurationSeconds": duree, "renewTime": maintenant}
            if bail is None:
                api("POST", chemin, {"apiVersion": "coordination.k8s.io/v1", "kind": "Lease",
                                     "metadata": {"name": NOM}, "spec": voulu})
                continue
            if bail["spec"].get("renewTime") != vu:          # mesuré sur NOTRE horloge, pas sur la leur
                vu, depuis = bail["spec"].get("renewTime"), time.monotonic()
            expire = time.monotonic() - depuis > duree or not bail["spec"].get("holderIdentity")
            if bail["spec"].get("holderIdentity") == MOI or expire:
                bail["spec"].update(voulu)
                api("PUT", f"{chemin}/{NOM}", bail)
                dernier = time.monotonic()
                if not chef:
                    chef = True
                    journal("je dirige", MOI)
                    demarrer()
        except Exception as e:
            journal("bail :", e)
            if chef and time.monotonic() - dernier > duree * 2 / 3:
                sys.exit("bail perdu : on s'arrête plutôt que d'agir à deux")
        time.sleep(1)


def demarrer():
    threading.Thread(target=observer, args=(f"/apis/{GROUPE}/v1/sites", du_site), daemon=True).start()
    enfants = f"/apis/apps/v1/deployments?labelSelector=app.kubernetes.io/managed-by={NOM}"
    threading.Thread(target=observer, args=(enfants, du_site), daemon=True).start()   # un enfant change : revoir le parent
    threading.Thread(target=travailler, daemon=True).start()


def partir(*_):
    """Arrêt demandé : rendre le bail tout de suite, l'autre n'aura pas à attendre son expiration."""
    chemin = f"/apis/coordination.k8s.io/v1/namespaces/{ESPACE}/leases/{NOM}"
    bail = lire(chemin)
    if bail and bail["spec"].get("holderIdentity") == MOI:
        api("PATCH", chemin, {"spec": {"holderIdentity": ""}}, "application/merge-patch+json")
        journal("bail rendu", MOI)
    os._exit(0)


signal.signal(signal.SIGTERM, partir)
journal("démarrage", MOI)
diriger()
