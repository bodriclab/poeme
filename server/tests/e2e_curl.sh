#!/usr/bin/env bash
# Test de bout en bout avec curl contre un serveur lancé (par défaut http://127.0.0.1:8765, code SECRET1)
set -euo pipefail
B="${1:-http://127.0.0.1:8765}"; CODE="${2:-SECRET1}"
j() { python3 -c "import sys,json; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }
echo "# health";    curl -fsS "$B/api/health"; echo
echo "# mauvais code"; curl -s -o /dev/null -w "%{http_code}\n" -X POST "$B/api/register" -H 'content-type: application/json' -d '{"pseudo":"Pierre","invite_code":"nope"}'
TA=$(curl -fsS -X POST "$B/api/register" -H 'content-type: application/json' -d "{\"pseudo\":\"Cedric\",\"invite_code\":\"$CODE\"}" | j "d['token']")
TB=$(curl -fsS -X POST "$B/api/register" -H 'content-type: application/json' -d "{\"pseudo\":\"Pierre\",\"invite_code\":\"$CODE\"}" | j "d['token']")
echo "# pseudo déjà pris"; curl -s -o /dev/null -w "%{http_code}\n" -X POST "$B/api/register" -H 'content-type: application/json' -d "{\"pseudo\":\"cedric\",\"invite_code\":\"$CODE\"}"
TODAY=$(date +%F)
H() { echo "authorization: Bearer $1"; }
echo "# sync Cedric"
curl -fsS -X POST "$B/api/sync" -H "$(H $TA)" -H 'content-type: application/json' -d "{\"stats\":{\"poems_count\":3,\"known_count\":1,\"verses\":60,\"words\":420,\"score\":31.5},\"events\":[{\"client_id\":\"learned:Le Lac\",\"type\":\"learned\",\"poem_key\":\"Le Lac\",\"poem_title\":\"Le Lac\",\"poet\":\"Lamartine\",\"day\":\"$TODAY\"},{\"client_id\":\"r1\",\"type\":\"review\",\"poem_key\":\"Le Lac\",\"poem_title\":\"Le Lac\",\"poet\":\"Lamartine\",\"rating\":\"bien\",\"day\":\"$TODAY\"}]}" | j "{k:d[k] for k in ('ok','accepted')}"
curl -fsS -X POST "$B/api/sync" -H "$(H $TB)" -H 'content-type: application/json' -d '{"stats":{"poems_count":5,"verses":50,"words":300,"score":12.0},"events":[]}' >/dev/null
echo "# classement"; curl -fsS "$B/api/leaderboard" -H "$(H $TA)" | j "[(r['rank'],r['pseudo'],r['score'],r['poems_count'],r['streak']) for r in d]"
echo "# fil";        curl -fsS "$B/api/feed" -H "$(H $TB)" | j "[(r['pseudo'],r['type'],r['poem_title']) for r in d]"
echo "# défi";       CID=$(curl -fsS -X POST "$B/api/challenges" -H "$(H $TA)" -H 'content-type: application/json' -d '{"to":"Pierre","kind":"most_reviews","days":7}' | j "d['id']")
curl -fsS -X POST "$B/api/challenges/$CID/accept" -H "$(H $TB)" | j "(d['status'], d['days_left'])"
echo "# commentaire IA"
curl -fsS -X POST "$B/api/comment" -H "$(H $TA)" -H 'content-type: application/json' -d '{"poem_key":"Les Contemplations/Demain","title":"Demain, dès l’aube…","poet":"Victor Hugo","collection":"Les Contemplations","excerpt":"Demain, dès l’aube, à l’heure où blanchit la campagne,\nJe partirai. Vois-tu, je sais que tu m’attends."}' | j "d"
echo "# (2e appel = cache)"; curl -fsS -X POST "$B/api/comment" -H "$(H $TA)" -H 'content-type: application/json' -d '{"poem_key":"Les Contemplations/Demain","title":"x","poet":"x","excerpt":"x"}' | j "(d['available'], d.get('cached'))"
echo "# sans jeton"; curl -s -o /dev/null -w "%{http_code}\n" "$B/api/me"
