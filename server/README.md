# Serveur Poème (amis)

FastAPI + SQLite. Comptes par pseudo + code d'invitation (pas d'e-mail), fil d'activité, série quotidienne, classement (nombre de poèmes et score), défis, commentaires IA mis en cache. 10 utilisateurs maximum par défaut.

## Déploiement (Docker)

```bash
git clone https://github.com/bodriclab/poeme.git && cd poeme/server
cp .env.example .env
nano .env          # INVITE_CODE=... ; GEMINI_API_KEY=... (optionnel) ; MAX_USERS=10
docker compose up -d --build
docker compose logs poeme | grep "Code d'invitation"
curl http://localhost:8000/api/health
```

Données dans le volume Docker `poeme-data` (`/data/poeme.db`). Sauvegarde : `docker compose cp poeme:/data/poeme.db ./backup.db`.
Mise à jour : `git pull && docker compose up -d --build`.

Les amis se connectent via Tailscale : `tailscale ip -4` donne l'adresse ; dans l'appli, saisir `http://<IP-Tailscale>:8000`.

## Variables d'environnement

| Variable | Rôle |
|---|---|
| `INVITE_CODE` | Code d'invitation partagé (généré et affiché au démarrage si absent) |
| `GEMINI_API_KEY` | Clé Gemini pour les commentaires IA. Absente → l'appli affiche « commentaire indisponible », rien ne casse |
| `GEMINI_MODEL` | Modèle à essayer en premier (facultatif). Sinon `gemini-flash-latest`, `gemini-flash-lite-latest`, etc. ; en dernier recours le serveur interroge ListModels |
| `MAX_USERS` | Nombre maximum de comptes (10) |
| `ADMIN_PSEUDO` | Pseudo du compte administrateur (défaut `Cédric`, sans tenir compte de la casse). Ce compte voit « Administration » dans les réglages de l'appli et peut supprimer des comptes abandonnés |
| `TZ` | Fuseau pour la série quotidienne (Europe/Paris) |

## Sans Docker

```bash
python -m venv .venv && . .venv/bin/activate && pip install -r requirements-prod.txt
INVITE_CODE=monCode GEMINI_API_KEY=... POEME_DB=./poeme.db uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## Tests

`python -m pytest -q` (9 tests) ; `tests/e2e_curl.sh` exerce l'API avec curl sur un serveur lancé.

## Administration

Le compte dont le pseudo est `ADMIN_PSEUDO` (par défaut `Cédric`) est administrateur. Dans l'appli (v0.3.0+), **Réglages → Administration** liste les comptes (date de création, dernière activité, poèmes, score) et permet d'en supprimer. Supprimer un compte efface aussi ses événements et les défis où il apparaît ; l'administrateur ne peut pas se supprimer lui-même. Il n'y a **pas** de récupération de compte par mot de passe : un ami qui a perdu son compte peut en créer un nouveau une fois l'ancien supprimé (son pseudo redevient libre), mais sa progression sur le serveur de l'ancien compte est perdue.

API : `GET /api/me` renvoie `is_admin` ; `GET /api/admin/users` et `DELETE /api/admin/users/{pseudo}` (jeton de l'administrateur, 403 sinon).

## Poèmes des amis et suggestions de poèmes (v0.3.0)

- L'appli v0.3.0 envoie à chaque synchro la liste de ses poèmes avec leur statut (`poems` dans `POST /api/sync`). `GET /api/friends/{pseudo}` renvoie `poems` et `poems_shared` (false si l'ami a une ancienne appli : seuls les poèmes appris ou déjà connus, tirés des événements, sont connus).
- `GET /api/poems/friends` : poèmes des autres utilisateurs avec leur statut (pour les suggestions).
- Suggestions de poèmes : `POST /api/poem-suggestions` (`to`, `poem_key`, `poem_title`, `poet`, `collection`), `GET /api/poem-suggestions` (`received`, `sent`), `POST /api/poem-suggestions/{id}/accept|decline`. Pas de notification push : l'ami voit la suggestion à la prochaine synchronisation.
- Les anciennes applis continuent de fonctionner : les nouveaux champs sont facultatifs.
