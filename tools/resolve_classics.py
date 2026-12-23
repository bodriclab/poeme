#!/usr/bin/env python3
"""Resolve curated classic poems to real fr.wikisource page titles (verified by fetching the page).
Usage: python3 resolve_classics.py classics_candidates.txt > resolved.json"""
import json, sys, re, urllib.request, urllib.parse, time, html
UA = {'User-Agent': 'Poeme-app/0.1 (https://github.com/bodriclab/poeme)'}
def api(**k):
    k.update(format='json', formatversion=2)
    u = 'https://fr.wikisource.org/w/api.php?' + urllib.parse.urlencode(k)
    for i in range(3):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=30))
        except Exception as e:
            time.sleep(1.5)
    return {}
def norm(s):
    s = html.unescape(re.sub('<[^>]+>', '', s)).lower().replace('’', "'")
    return re.sub(r'[^a-zà-ÿ0-9 ]', ' ', s)
def surname(p):
    return p.replace('-', ' ').split()[-1].lower()
out = []
for line in open(sys.argv[1], encoding='utf-8'):
    line = line.strip()
    if not line: continue
    poet, title = line.split('|')
    q = f'{title} {poet}'
    d = api(action='query', list='search', srsearch=q, srnamespace=0, srlimit=8, srprop='')
    cands = [x['title'] for x in d.get('query', {}).get('search', [])]
    best = None
    for t in cands:
        p = api(action='parse', page=t, prop='text', disableeditsection=1, disablelimitreport=1)
        txt = p.get('parse', {}).get('text')
        if not txt: continue
        m = re.search(r'class="ws-author">(.*?)</span>', txt)
        author = html.unescape(re.sub('<[^>]+>', '', m.group(1))).strip() if m else ''
        if not re.search(r'class="poem[ "]', txt): continue
        if surname(poet) not in norm(author) and surname(poet) not in norm(t): continue
        words = [w for w in norm(title).split() if len(w) > 3][:3]
        if words and not all(w in norm(t) or w in norm(re.sub('<[^>]+>', ' ', txt[:6000])) for w in words[:2]): continue
        best = (t, author)
        break
    out.append({'poet': poet, 'title': title, 'page': best[0] if best else None, 'author': best[1] if best else None, 'candidates': cands[:3]})
    print(('OK  ' if best else 'MISS'), poet, '|', title, '->', best[0] if best else cands[:3], file=sys.stderr)
json.dump(out, sys.stdout, ensure_ascii=False, indent=1)
