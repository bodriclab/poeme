#!/usr/bin/env python3
"""Builds app/assets/catalog.json: curated poets -> verified Wikisource collections + resolved famous poems.
Usage: python3 build_catalog.py resolved.json > ../app/assets/catalog.json   (needs network)"""
import json, sys, urllib.request, urllib.parse, time

UA = {'User-Agent': 'Poeme-app/0.1 (https://github.com/bodriclab/poeme)'}
def api(**k):
    k.update(format='json', formatversion=2)
    u = 'https://fr.wikisource.org/w/api.php?' + urllib.parse.urlencode(k)
    for i in range(3):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=30))
        except Exception:
            time.sleep(1.5)
    return {}

POETS = [
 ('Victor Hugo', '1802–1885', ['Les Contemplations', 'Les Châtiments', 'Les Orientales', 'Les Feuilles d’automne', 'Les Chants du crépuscule', 'Les Voix intérieures', 'Les Rayons et les Ombres', 'Odes et Ballades', 'La Légende des siècles']),
 ('Charles Baudelaire', '1821–1867', ['Les Fleurs du mal (1868)', 'Les Fleurs du mal (1861)']),
 ('Paul Verlaine', '1844–1896', ['Poèmes saturniens (1902)', 'Fêtes galantes (1902)', 'Romances sans paroles (1902)', 'Sagesse (1902)', 'Jadis et naguère (1902)']),
 ('Arthur Rimbaud', '1854–1891', ['Poésies (Rimbaud)/éd. Vanier, 1895', 'Œuvres (Rimbaud)/Poésies']),
 ('Guillaume Apollinaire', '1880–1918', ['Alcools', 'Calligrammes']),
 ('Alfred de Musset', '1810–1857', ['Poésies nouvelles (1836-1852)', 'Premières Poésies (Musset, éd. 1863)']),
 ('Alphonse de Lamartine', '1790–1869', ['Méditations poétiques (éd. originale 1820)', 'Harmonies poétiques et religieuses', 'Recueillements poétiques', 'Œuvres complètes de Lamartine (1860)/Tome 1']),
 ('Alfred de Vigny', '1797–1863', ['Les Destinées (recueil)', 'Poèmes antiques et modernes']),
 ('José-Maria de Heredia', '1842–1905', ['Les Trophées']),
 ('Leconte de Lisle', '1818–1894', ['Poèmes antiques']),
 ('Gérard de Nerval', '1808–1855', ['Les Chimères']),
 ('Théophile Gautier', '1811–1872', ['Émaux et Camées', 'España']),
 ('Stéphane Mallarmé', '1842–1898', ['Poésies (Mallarmé, 1914, 8e éd.)', 'Vers et Prose (Mallarmé)']),
 ('Marceline Desbordes-Valmore', '1786–1859', ['Poésies (Desbordes-Valmore, 1830)', 'Élégies (Marceline Desbordes-Valmore, 1860)']),
 ('Jules Laforgue', '1860–1887', ['Poésies complètes de Jules Laforgue/Les Complaintes']),
 ('Sully Prudhomme', '1839–1907', ['Œuvres de Sully Prudhomme/Poésies 1866-1872']),
 ('Théodore de Banville', '1823–1891', ['Odes funambulesques', 'Les Cariatides (Théodore de Banville)']),
 ('Jean de La Fontaine', '1621–1695', ['Fables de La Fontaine (éd. Barbin)', 'Fables de La Fontaine (éd. 1874)']),
 ('Pierre de Ronsard', '1524–1585', ['Le premier livre des Sonnets pour Hélène', 'Le second livre des Sonnets pour Hélène', 'Les Amours (1553)']),
 ('Joachim du Bellay', '1522–1560', ['Les Regrets (du Bellay)', 'L’Olive']),
 ('Charles Cros', '1842–1888', ['Le Coffret de santal (éd. 1879)']),
 ('François Villon', '1431–1463?', []),
 ('Paul Valéry', '1871–1945', []),
 ('Tristan Corbière', '1845–1875', []),
 ('André Chénier', '1762–1794', []),
 ('Charles d’Orléans', '1394–1465', []),
 ('Émile Verhaeren', '1855–1916', []),
 ('Émile Nelligan', '1879–1941', []),
 ('Louise Labé', '1524–1566', []),
 ('Paul Éluard', '1895–1952', []),
 ('Charles Péguy', '1873–1914', []),
]
MANUAL = [  # pages vérifiées à la main quand la recherche automatique échoue
 ('Charles d’Orléans', 'Le temps a laissié son manteau', 'Le temps a laissié son manteau'),
 ('Joachim du Bellay', 'Heureux qui, comme Ulysse, a fait un beau voyage', 'Le Livre des sonnets/Heureux qui, comme Ulysse, a fait un beau voyage'),
]
BAD = {'L’Art romantique/Théophile Gautier', 'Boileau - Œuvres poétiques/L’Art poétique/Chant I'}

resolved = json.load(open(sys.argv[1], encoding='utf-8'))
out = []
for name, dates, colls in POETS:
    cc = []
    for c in colls:
        d = api(action='query', list='allpages', apprefix=c + '/', aplimit=500, apfilterredir='nonredirects')
        n = len(d.get('query', {}).get('allpages', []))
        print(('OK  ' if n >= 5 else 'DROP'), n, c, file=sys.stderr)
        if n >= 5:
            cc.append({'title': c.split('/')[-1] if c.count('/') and '(' not in c.split('/')[-1] else c, 'prefix': c + '/'})
    pop = []
    for r in resolved:
        if r['poet'] == name and r['page'] and r['page'] not in BAD:
            pop.append({'title': r['title'], 'page': r['page']})
    for p, t, pg in MANUAL:
        if p == name:
            pop.append({'title': t, 'page': pg})
    out.append({'name': name, 'dates': dates, 'collections': cc, 'popular': pop})
print(sum(len(p['popular']) for p in out), 'poèmes populaires', file=sys.stderr)
json.dump({'version': 1, 'poets': out}, sys.stdout, ensure_ascii=False, indent=1)
