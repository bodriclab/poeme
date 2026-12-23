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
| `TZ` | Fuseau pour la série quotidienne (Europe/Paris) |

## Sans Docker

```bash
python -m venv .venv && . .venv/bin/activate && pip install -r requirements-prod.txt
INVITE_CODE=monCode GEMINI_API_KEY=... POEME_DB=./poeme.db uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## Tests

`python -m pytest -q` (9 tests) ; `tests/e2e_curl.sh` exerce l'API avec curl sur un serveur lancé.
