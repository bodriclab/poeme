# Poème

Application Android (Flutter) pour **apprendre par cœur les grands poèmes français** avec une répétition espacée, plus un petit serveur optionnel pour partager sa progression entre amis.

- Poèmes issus exclusivement de **Wikisource (fr)** (API publique), avec poète et recueil.
- Révisions à J+1, J+3, J+7, J+14, J+30, J+60 puis entretien tous les 90 jours, étalées pour viser ~1 poème par jour ; auto-évaluation Raté / Difficile / Bien / Parfait qui ajuste l'intervalle.
- Notification locale quotidienne (heure réglable) listant les poèmes à réciter.
- Barre de recherche unique (titre, poète, recueil), 3 suggestions à la fois (grands classiques d'abord, époques variées).
- Import des poèmes déjà connus (fragile / moyen / bien) avec révisions étalées.
- **Gemmes** (monnaie visuelle) : le même calcul que l'ancien « score », soit pour chaque poème appris ou déjà su, nombre de vers × solidité de mémorisation (30 % juste après l'apprentissage, 100 % quand il est bien installé ; baisse si une révision est en retard).
- **10 grades** débloqués selon les gemmes, avec barre de progression vers le suivant, message sobre au passage de grade et écran « Mes grades » (touche la carte d'accueil) :

  | Grade | Gemmes | Grade | Gemmes |
  |---|---|---|---|
  | Apprenti | 0 | Maître | 450 |
  | Récitant | 10 | Grand Maître | 800 |
  | Lettré | 40 | Poète | 1 300 |
  | Rhapsode | 100 | Immortel | 2 000 |
  | Aède | 220 | Légende | 3 000 |

  Calibrage : un premier poème donne vite « Récitant » ; à ~20 gemmes par semaine (un poème de 20 vers bien su par semaine), « Maître » demande environ 6 mois et « Légende » plus de deux ans. Les seuils sont dans `app/lib/core/grades.dart` et `server/app/main.py` (GRADES) : à garder identiques.
- **Amis** : classement par gemmes (ou par poèmes) avec le grade de chacun, série de jours, récitations de la semaine et dernier poème appris ; fiche détaillée par ami (gemmes, grade, progression, poèmes, série, derniers poèmes appris, activité récente), fil d'activité, défis.
- Texte des poèmes nettoyé des glyphes anciens de Wikisource (ſ→s, ligatures, « & »→« et », espaces insécables…) ; l'orthographe d'époque est conservée. Les poèmes déjà enregistrés sont migrés au lancement.
- **Orthographe moderne (v0.2.1)** : les poèmes en orthographe ancienne (avant ~1835) sont affichés en orthographe moderne, par règles prudentes vérifiées par un lexique du français moderne embarqué (dérivé de hunspell-fr, ~580 000 formes, licence GPL/LGPL/MPL comme le dictionnaire d'origine) : *celuy → celui*, *riuage → rivage*, *pouuoit → pouvait*, *vn → un*, *i'eusse → j'eusse*, *estoit → était*, *mere → mère*, *ame → âme*, *hazard → hasard*… En cas d'ambiguïté, la forme d'origine est conservée. Wikisource ne propose pas d'édition en orthographe moderne pour ces textes (vérifié pour Marbeuf), la modernisation est donc faite dans l'appli. Les textes des poètes nés à partir de 1820 (XIXe/XXe siècles) ne sont jamais modifiés. Le texte d'origine reste enregistré : bouton « Voir l'orthographe d'origine » dans la fiche du poème, et réglage « Orthographe moderne » pour désactiver la modernisation. Comme l'affichage est calculé à partir du texte enregistré, les poèmes déjà stockés sont modernisés sans migration des données.
- Bouton « J'ai appris ce poème » placé **dans** la carte du poème concerné (accueil et calendrier), sous un filet discret.
- Commentaire IA par poème (contexte historique + figures de style), généré côté serveur, mis en cache, marqué « Généré par IA ».
- Fonctionne **entièrement hors ligne** pour l'apprentissage personnel. Thème papier / sombre, police à empattements.

## Installer l'application

1. Télécharger `poeme-X.Y.Z.apk` depuis la page [Releases](https://github.com/bodriclab/poeme/releases/latest) sur le téléphone.
2. Autoriser l'installation depuis cette source si Android le demande, puis installer.
3. Accepter les notifications au premier lancement.

**Mises à jour en un clic** : au démarrage, l'appli interroge `releases/latest` ; si une version plus récente existe, un bouton « Mettre à jour » télécharge l'APK et ouvre l'installeur Android. Les APK sont toujours signés avec la même clé, la mise à jour s'installe donc par-dessus la version précédente sans perdre les données.

## Serveur « amis » (optionnel)

Voir [server/README.md](server/README.md). En bref :

```bash
git clone https://github.com/bodriclab/poeme.git && cd poeme/server
cp .env.example .env && nano .env      # INVITE_CODE et GEMINI_API_KEY
docker compose up -d --build
docker compose logs poeme | grep "Code d'invitation"
curl http://localhost:8000/api/health
```

**Valeurs par défaut du formulaire serveur** : l'adresse `http://100.69.195.23:8000` et le code d'invitation `123` sont préremplis. Ce sont des valeurs propres au groupe d'amis de Cédric (constantes `kDefaultServerUrl` / `kDefaultInviteCode` dans `app/lib/state/app_state.dart`) : modifiables dans l'appli, à changer dans le code pour un autre groupe. Seul le pseudo est à saisir. Les saisies sont enregistrées dès la frappe et partagées entre l'onboarding, Amis et Réglages.

Puis, dans l'appli : onglet Amis → adresse du serveur (`http://<IP-Tailscale>:8000`), pseudo, code d'invitation.

### API du serveur (0.2.0)

Compatible avec les clients 0.1.x : les champs existants sont inchangés, des champs ont été ajoutés.

- `GET /api/leaderboard` et `POST /api/sync` (réponse `me`) : en plus des champs 0.1.x, `gems`, `grade`, `grade_index`, `next_grade`, `next_grade_at` et `recent` (5 derniers poèmes appris ou ajoutés comme déjà sus : `type, poem_key, poem_title, poet, day`).
- `GET /api/friends/{pseudo}` (nouveau) : fiche détaillée (mêmes champs + `recent` sur 10, `activity`, `days_active`, `joined`). Un client 0.2 face à un serveur 0.1.x retombe sur le score (gemmes = score arrondi, grade calculé localement).
- L'image Docker `ghcr.io/bodriclab/poeme-server:latest` est reconstruite à chaque tag `v*` par `.github/workflows/docker.yml` : mettre le serveur à jour avec `git pull && docker compose up -d --build` (compose standard, construit depuis les sources) ou, avec le compose CasaOS qui utilise l'image publiée, `docker compose -f docker-compose.casaos.yml pull && docker compose -f docker-compose.casaos.yml up -d`.

## Publier une nouvelle version

1. Modifier `version:` dans `app/pubspec.yaml` (ex. `0.2.0+1`) et commiter.
2. `git tag v0.2.0 && git push origin main v0.2.0`
3. L'Action `.github/workflows/release.yml` vérifie que le tag = version du pubspec, lance les tests, construit l'APK release signé (arm64 + arm32) et publie une Release GitHub avec `poeme-0.2.0.apk`.

Secrets GitHub Actions requis (déjà configurés) : `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD`, `KEY_ALIAS`. Le keystore ne doit **jamais** être dans le dépôt ; sans lui, les mises à jour ne s'installeront plus par-dessus l'existant (à sauvegarder hors dépôt).

## Développement

```bash
cd app && flutter pub get && flutter analyze && flutter test
flutter build apk --release --target-platform android-arm64,android-arm
cd ../server && python -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt && python -m pytest -q
```

Structure : `app/lib/core` (scheduler, score), `services` (Wikisource, stockage, serveur amis, mises à jour, notifications), `state/app_state.dart`, `ui/`. `tools/` : génération du catalogue embarqué (`app/assets/catalog.json`, poèmes vérifiés sur Wikisource) et de l'icône.

## Limites connues

- Prévert n'est pas sur Wikisource (droits d'auteur) : il ne peut pas être proposé.
- Pas de récitation vocale en v1 (le code est structuré pour l'ajouter ensuite). Pas d'iOS pour l'instant.
- Les notifications sont programmées pour 21 jours et reprogrammées à chaque ouverture de l'appli (alarmes inexactes).
- Commentaire IA et fonctions « amis » nécessitent le serveur ; le HTTP en clair est autorisé pour les adresses Tailscale.
