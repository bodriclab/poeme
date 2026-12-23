# Poème — avancement

- [x] SDK / projet Flutter (3.47.7, build debug + release OK)
- [x] Scheduler (répétition espacée + étalement) + score — tests unitaires (30 tests Flutter OK)
- [x] Serveur FastAPI + SQLite (comptes, fil, série, classement avec score, défis, commentaires IA) — 9 tests pytest + e2e curl OK
- [x] Wikisource (recherche, parcours, extraction des vers) — test réel 153/153 poèmes du catalogue
- [x] UI (Aujourd'hui, Poèmes, Ajouter + suggestions, import, calendrier, Amis, Réglages, thèmes)
- [x] Notifications locales quotidiennes (code + tests de planification ; non vérifié sur appareil)
- [x] Amis (client serveur, sync, fil, classement, défis)
- [x] CI/release (GitHub Actions, keystore en secrets, mise à jour en un clic)
- [x] README racine + server/README
- [x] Dépôt public, tags v0.1.0 puis v0.1.1 (correctif localisation française)
- [ ] Non vérifié : exécution sur vrai téléphone, notifications reçues, installation de mise à jour, build Docker

- [x] v0.1.1 : correctif localisations fr (zones grises)
- [x] v0.1.2 : serveur par défaut + champs partagés/persistés, bouton « J'ai appris »
- [x] v0.2.0 : gemmes + 10 grades, fiches amis, serveur 0.2.0, nettoyage des glyphes anciens (ſ…)
- [x] v0.2.1 : bouton « J'ai appris » dans la carte du poème ; orthographe moderne des poèmes anciens (original consultable, réglage)
- [x] v0.3.0 : interface d'administration (liste/suppression des comptes) ; poèmes des amis avec statut ; suggestions de poèmes entre amis ; indication « un ami apprend ce poème » dans les suggestions
- [x] v0.3.0 : changement de niveau d un poème déjà connu depuis sa fiche ; texte d import reformulé
