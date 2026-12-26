"""Enregistre l'identifiant de paquet de l'appli aupres d'Apple, s'il manque.

C'est la moitie de la mise en place qu'une cle d'API peut faire seule. L'autre
moitie — la fiche de l'application dans App Store Connect — ne se cree que
depuis le site : l'API d'Apple n'offre pas de creation de fiche.

    python3 Tools/enregistrer-identifiant.py AuthKey.p8 KEY_ID ISSUER_ID ca.exemple.Appli "Nom"
"""
import importlib.util, json, os, sys, urllib.error, urllib.request

_ici = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("cle", os.path.join(_ici, "tester-cle-asc.py"))
cle = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cle)

API = "https://api.appstoreconnect.apple.com/v1/bundleIds"


def appeler(jeton, url, corps=None):
    requete = urllib.request.Request(
        url, data=json.dumps(corps).encode() if corps else None,
        headers={"Authorization": f"Bearer {jeton}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(requete, timeout=30) as reponse:
            return json.load(reponse), None
    except urllib.error.HTTPError as erreur:
        return None, f"HTTP {erreur.code} : {erreur.read().decode(errors='replace')[:600]}"


def main() -> int:
    chemin, key_id, issuer_id, identifiant, nom = sys.argv[1:6]
    jeton = cle.jeton(chemin, key_id, issuer_id)

    # Le filtre d'Apple rend aussi les identifiants qui commencent pareil.
    donnees, refus = appeler(jeton, f"{API}?filter[identifier]={identifiant}&limit=200")
    if donnees is None:
        print(f"Impossible de lister les identifiants. {refus}")
        return 1
    if any(b["attributes"]["identifier"] == identifiant for b in donnees.get("data", [])):
        print(f"L'identifiant {identifiant} est deja enregistre.")
        return 0

    _, refus = appeler(jeton, API, {"data": {"type": "bundleIds", "attributes": {
        "identifier": identifiant, "name": nom, "platform": "IOS"}}})
    if refus:
        print(f"Apple refuse d'enregistrer {identifiant}. {refus}")
        return 1
    print(f"Identifiant {identifiant} enregistre sous le nom « {nom} ».")
    return 0


if __name__ == "__main__":
    sys.exit(main())
