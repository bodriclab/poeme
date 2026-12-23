import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

/// Modernisation prudente de l'orthographe ancienne (avant ~1835).
/// Principes : on ne transforme un mot que si le résultat est un mot du français moderne
/// (lexique embarqué, dérivé de hunspell-fr) ; si plusieurs résultats restent possibles et
/// qu'aucune règle de préférence ne tranche, on garde l'original. Les mots déjà modernes ne
/// sont jamais modifiés (sauf formes anciennes encore présentes dans le dictionnaire, traitées
/// par une liste explicite).

Set<String>? _lexicon;

bool get lexiconReady => _lexicon != null;

/// Charge le lexique (asset gzip). Sans lexique, la modernisation est désactivée (texte inchangé).
Future<void> loadLexicon() async {
  if (_lexicon != null) return;
  try {
    final data = await rootBundle.load('assets/lexicon/fr_words.txt.gz');
    final bytes = gzip.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    setLexicon(utf8.decode(bytes).split('\n'));
  } catch (_) {
    // pas de lexique : on n'altère rien
  }
}

void setLexicon(Iterable<String> words) {
  _lexicon = {for (final w in words) if (w.isNotEmpty) w.trim().toLowerCase()};
}

bool _known(String w) => _lexicon?.contains(w) ?? false;

const _vowels = 'aeiouyàâäéèêëîïôöùûü';
bool _isVowel(String c) => _vowels.contains(c);

const _accents = <String, String>{
  'a': 'àâ',
  'e': 'éèêë',
  'i': 'îï',
  'o': 'ô',
  'u': 'ùûü',
};

Set<String> _accentVariants(String w) {
  final out = <String>{};
  final idx = [for (var i = 0; i < w.length; i++) if (_accents.containsKey(w[i])) i];
  for (final i in idx) {
    for (final a in _accents[w[i]]!.split('')) {
      out.add(w.substring(0, i) + a + w.substring(i + 1));
    }
  }
  for (var x = 0; x < idx.length; x++) {
    for (var y = x + 1; y < idx.length; y++) {
      final i = idx[x], j = idx[y];
      for (final a in _accents[w[i]]!.split('')) {
        for (final b in _accents[w[j]]!.split('')) {
          out.add(w.substring(0, i) + a + w.substring(i + 1, j) + b + w.substring(j + 1));
        }
      }
    }
  }
  return out;
}

/// Formes anciennes encore présentes dans le dictionnaire moderne (ou contrôlées).
const _overrides = <String, String>{
  'estes': 'êtes', 'roy': 'roi', 'roys': 'rois', 'gay': 'gai', 'gays': 'gais',
  'abysme': 'abîme', 'abyme': 'abîme', 'abymes': 'abîmes',
  'françois': 'français', 'françoise': 'française', 'françoises': 'françaises',
  'amere': 'amère', 'ameres': 'amères',
  'hazard': 'hasard', 'hazards': 'hasards', 'hazardeux': 'hasardeux',
  'proye': 'proie', 'proyes': 'proies', 'joye': 'joie', 'joyes': 'joies',
  'avecque': 'avec', 'avecques': 'avec', 'doncques': 'donc',
  'vuide': 'vide', 'vuides': 'vides', 'vuider': 'vider', 'vuida': 'vida',
  'tems': 'temps', 'printems': 'printemps', 'nud': 'nu', 'nuds': 'nus',
  'piez': 'pieds', 'pié': 'pied', 'piés': 'pieds',
  'poinct': 'point', 'poincts': 'points',
  'cestuy': 'celui', 'ceste': 'cette', 'cest': 'cet', 'este': 'été',
  'veu': 'vu', 'veue': 'vue', 'veues': 'vues', 'veuë': 'vue',
  'aage': 'âge', 'aages': 'âges', 'eage': 'âge', 'fouyer': 'foyer',
  'asseurer': 'assurer', 'asseure': 'assure', 'droicte': 'droite',
  'nuict': 'nuit', 'nuicts': 'nuits', 'luy': 'lui', 'cogneu': 'connu',
  'maistre': 'maître', 'maistres': 'maîtres', 'maistresse': 'maîtresse',
  'prester': 'prêter', 'presté': 'prêté', 'presteuse': 'prêteuse',
  'seche': 'sèche', 'seches': 'sèches', 'secher': 'sécher',
  'inquiete': 'inquiète', 'inquietes': 'inquiètes', 'voute': 'voûte', 'voutes': 'voûtes',
  'aisle': 'aile', 'aisles': 'ailes', 'desir': 'désir', 'desirs': 'désirs', 'desirer': 'désirer',
  'frere': 'frère', 'freres': 'frères', 'pere': 'père',
  'fidele': 'fidèle', 'fideles': 'fidèles', 'fidelle': 'fidèle', 'fidelles': 'fidèles',
  'estre': 'être', 'mesme': 'même', 'mesmes': 'mêmes',
  'toûjours': 'toujours', 'tousjours': 'toujours',
  'sçait': 'sait', 'sçavez': 'savez', 'sçavoir': 'savoir', 'sçais': 'sais', 'sçavent': 'savent',
  'sçaurois': 'saurais', 'sçauroit': 'saurait',
  'desja': 'déjà', 'desia': 'déjà', 'encores': 'encore', 'tres': 'très',
  'eust': 'eût', 'fust': 'fût', 'peust': 'pût', 'pleust': 'plût', 'fist': 'fit',
  'fustes': 'fûtes', 'fismes': 'fîmes', 'languist': 'languit',
  'oyseau': 'oiseau', 'oyseaux': 'oiseaux', 'oyseaulx': 'oiseaux',
  'desdaing': 'dédain', 'desdain': 'dédain', 'cueur': 'cœur', 'cueurs': 'cœurs',
  'vueille': 'veuille', 'congnoistre': 'connaître', 'cognoistre': 'connaître', 'cognoist': 'connaît',
  'icy': 'ici', 'hyver': 'hiver', 'chascun': 'chacun', 'chascune': 'chacune', 'void': 'voit', 'ny': 'ni',
  'couraus': 'coraux',
};

/// Mots modernes qu'il ne faut jamais toucher.
const _keep = {'monstre', 'monstres', 'amy', 'lis', 'sur', 'or', 'ou', 'a', 'la', 'dedans', 'encor'};

const _elided = {'jusqu', 'lorsqu', 'puisqu', 'quoiqu', 'qu', 'l', 'd', 'm', 't', 's', 'n', 'c', 'j', 'i'};

Set<String> _step(String w) {
  final out = <String>{};
  final n = w.length;
  if (n > 1 && w.endsWith('y')) out.add('${w.substring(0, n - 1)}i');
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 'y' && !_isVowel(w[i - 1]) && !_isVowel(w[i + 1])) out.add('${w.substring(0, i)}i${w.substring(i + 1)}');
  }
  if (n > 1 && w[0] == 'i' && _isVowel(w[1])) out.add('j${w.substring(1)}');
  if (n > 1 && w[0] == 'v' && !_isVowel(w[1]) && !'rlh'.contains(w[1])) out.add('u${w.substring(1)}');
  if (n > 1 && w[0] == 'u' && _isVowel(w[1])) out.add('v${w.substring(1)}');
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 'u' && _isVowel(w[i - 1]) && _isVowel(w[i + 1])) out.add('${w.substring(0, i)}v${w.substring(i + 1)}');
  }
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 'u' && !_isVowel(w[i - 1]) && !'qg'.contains(w[i - 1]) && _isVowel(w[i + 1])) {
      out.add('${w.substring(0, i)}v${w.substring(i + 1)}');
    }
  }
  if (w.startsWith('es') && n > 3 && !_isVowel(w[2]) && w[2] != 's') out.add('é${w.substring(2)}');
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 's' && 'aeiou'.contains(w[i - 1]) && !_isVowel(w[i + 1]) && w[i + 1] != 's') {
      out.add(w.substring(0, i) + w.substring(i + 1));
      const circ = {'a': 'â', 'e': 'ê', 'i': 'î', 'o': 'ô', 'u': 'û'};
      out.add(w.substring(0, i - 1) + circ[w[i - 1]]! + w.substring(i + 1));
      if (w[i - 1] == 'e') out.add('${w.substring(0, i - 1)}é${w.substring(i + 1)}');
    }
  }
  for (final e in const [['oient', 'aient'], ['oit', 'ait'], ['ois', 'ais']]) {
    if (w.endsWith(e[0]) && n > e[0].length + 1) out.add(w.substring(0, n - e[0].length) + e[1]);
  }
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 'o' && w[i + 1] == 'i') out.add('${w.substring(0, i)}ai${w.substring(i + 2)}');
  }
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 'e' && w[i + 1] == 'u') out.add(w.substring(0, i) + w.substring(i + 1));
  }
  if (w.endsWith('us') && n > 3) out.add('${w.substring(0, n - 1)}x');
  for (final e in const [['ẽ', 'en'], ['õ', 'on'], ['ã', 'an']]) {
    if (w.contains(e[0])) out.add(w.replaceAll(e[0], e[1]));
  }
  out.remove(w);
  return out;
}

Set<String> _variants(String w) {
  final res = <String>{};
  final stack = <(String, int)>[(w, 0)];
  final seen = <String>{w};
  while (stack.isNotEmpty) {
    final (cur, d) = stack.removeLast();
    if (d > 3) continue;
    for (final nxt in _step(cur)) {
      if (seen.add(nxt)) {
        res.add(nxt);
        stack.add((nxt, d + 1));
      }
    }
  }
  return res;
}

Set<String> _extraSteps(String w) {
  final out = <String>{};
  final n = w.length;
  if (w.contains('uu')) out.add(w.replaceAll('uu', 'uv'));
  for (var i = 0; i < n - 1; i++) {
    if (w[i] == 'ç' && !_isVowel(w[i + 1])) out.add('${w.substring(0, i)}c${w.substring(i + 1)}');
    if (w[i] == 'ç' && 'ei'.contains(w[i + 1])) out.add('${w.substring(0, i)}c${w.substring(i + 1)}');
  }
  if (w.contains('eû')) out.add(w.replaceAll('eû', 'û'));
  if (w.contains('uë')) out.add(w.replaceAll('uë', 'ue'));
  for (var i = 1; i < n; i++) {
    if ('mnlrt'.contains(w[i]) && _isVowel(w[i - 1])) out.add(w.substring(0, i) + w[i] + w.substring(i));
  }
  for (final m in RegExp(r'[ou]l(?=[^aeiouyàâéèêëîïôùû])').allMatches(w)) {
    out.add(w.substring(0, m.end - 1) + w.substring(m.end));
  }
  if (w.contains('ct')) out.add(w.replaceAll('ct', 't'));
  for (final m in RegExp('ei').allMatches(w)) {
    out.add('${w.substring(0, m.start)}é${w.substring(m.end)}');
  }
  if (n > 1 && w[0] == 'v' && !_isVowel(w[1]) && !'rh'.contains(w[1])) out.add('u${w.substring(1)}');
  for (var i = 1; i < n - 1; i++) {
    if (w[i] == 's' && !_isVowel(w[i - 1]) && !_isVowel(w[i + 1]) && w[i + 1] != 's') out.add(w.substring(0, i) + w.substring(i + 1));
    if (w[i] == 'i' && _isVowel(w[i - 1]) && _isVowel(w[i + 1])) out.add('${w.substring(0, i)}j${w.substring(i + 1)}');
    if (w[i] == 'u' && _isVowel(w[i - 1]) && !_isVowel(w[i + 1])) out.add('${w.substring(0, i)}v${w.substring(i + 1)}');
  }
  for (var i = 1; i < n; i++) {
    if (w[i] == 'y') out.add('${w.substring(0, i)}i${w.substring(i + 1)}');
  }
  out.remove(w);
  return out;
}

Set<String> _variants2(String w) {
  final base = _variants(w)..add(w);
  final out = <String>{...base};
  var frontier = <String>{...base};
  for (var k = 0; k < 2; k++) {
    final nxt = <String>{};
    for (final c in frontier) {
      nxt.addAll(_extraSteps(c));
    }
    nxt.removeAll(out);
    out.addAll(nxt);
    frontier = nxt;
  }
  for (final c in out.toList()) {
    out.addAll(_variants(c));
  }
  out.remove(w);
  return out;
}

String _caseLike(String orig, String modern) {
  if (orig.length > 1 && orig == orig.toUpperCase() && orig != orig.toLowerCase()) return modern.toUpperCase();
  if (orig.isNotEmpty && orig[0] == orig[0].toUpperCase() && orig[0] != orig[0].toLowerCase()) {
    return modern[0].toUpperCase() + modern.substring(1);
  }
  return modern;
}

const _stripMap = <String, String>{
  'à': 'a', 'â': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'î': 'i', 'ï': 'i',
  'ô': 'o', 'ö': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'ÿ': 'y',
};
String _stripAcc(String w) => w.split('').map((c) => _stripMap[c] ?? c).join();

int _lev(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      final c1 = prev[j] + 1, c2 = cur[j - 1] + 1, c3 = prev[j - 1] + (a[i - 1] != b[j - 1] ? 1 : 0);
      cur.add(c1 < c2 ? (c1 < c3 ? c1 : c3) : (c2 < c3 ? c2 : c3));
    }
    prev = cur;
  }
  return prev[b.length];
}

bool _hasCirc(String c) => c.split('').any((ch) => 'âêîôû'.contains(ch));

String? _resolve(String lw, Set<String> good) {
  var g = {...good};
  if (lw.endsWith('e')) {
    final f = g.where((c) => c.endsWith('e')).toSet();
    if (f.isNotEmpty) g = f;
  }
  if (lw.contains('oy')) {
    final f = g.where((c) => c.contains('oi')).toSet();
    if (f.isNotEmpty) g = f;
  }
  if (lw.endsWith('ay')) {
    final f = g.where((c) => c.endsWith('ai')).toSet();
    if (f.isNotEmpty) g = f;
  }
  if (const {'vostre', 'nostre', 'vostres', 'nostres'}.contains(lw)) {
    final f = g.where((c) => (c.startsWith('vot') || c.startsWith('not')) && !c.contains('ô')).toSet();
    if (f.isNotEmpty) g = f;
  }
  if (lw.endsWith('us')) {
    final f = g.where((c) => c.endsWith('ux')).toSet();
    if (f.isNotEmpty) g = f;
  }
  if (g.length == 1) return g.first;
  if (lw.contains('s')) {
    final f = g.where(_hasCirc).toSet();
    if (f.length == 1) return f.first;
  } else {
    final f = g.where((c) => !_hasCirc(c)).toSet();
    if (f.length == 1) return f.first;
    if (f.isNotEmpty) g = f;
  }
  final grave = g.where((c) => c.split('').any((ch) => 'àèù'.contains(ch))).toSet();
  if (grave.length == 1) return grave.first;
  int count(String c) => c.split('').where((ch) => 'àâéèêëîïôùûü'.contains(ch)).length;
  final mn = g.map(count).reduce((a, b) => a < b ? a : b);
  final f = g.where((c) => count(c) == mn).toSet();
  if (f.length == 1) return f.first;
  return null;
}

/// Modernise un mot (minuscules ou non). Retourne le mot inchangé si rien de sûr.
String modernizeWord(String w) {
  if (_lexicon == null) return w;
  final lw = w.toLowerCase().replaceAll("'", '’');
  final ap = lw.indexOf('’');
  if (ap > 0 && ap < lw.length - 1) {
    final pre = lw.substring(0, ap);
    if (_elided.contains(pre) && !lw.substring(ap + 1).contains('’')) {
      var p = w.substring(0, ap);
      if (pre == 'i') p = w[0] == 'I' ? 'I' : 'j';
      return p + w.substring(ap, ap + 1) + modernizeWord(w.substring(ap + 1));
    }
  }
  if (w.contains('-') && w.length > 2) {
    return w.split('-').map((p) => p.isEmpty ? p : modernizeWord(p)).join('-');
  }
  if (_keep.contains(lw)) return w;
  final ov = _overrides[lw];
  if (ov != null) return _caseLike(w, ov);
  if (_known(lw)) return w;
  final cands = _variants2(lw)..add(lw);
  var good = <String>{};
  for (final c in cands) {
    if (_known(c) && c != lw) good.add(c);
    for (final a in _accentVariants(c)) {
      if (_known(a) && a != lw) good.add(a);
    }
  }
  if (lw.endsWith('e')) {
    good = good.where((c) => !const ['é', 'è', 'ê', 'ë'].any(c.endsWith)).toSet();
  }
  if (good.isEmpty) return w;
  if (good.length == 1) return _caseLike(w, good.first);
  final dist = {for (final c in good) c: _lev(_stripAcc(lw), _stripAcc(c))};
  final md = dist.values.reduce((a, b) => a < b ? a : b);
  good = good.where((c) => dist[c] == md).toSet();
  if (good.length == 1) return _caseLike(w, good.first);
  final pick = _resolve(lw, good);
  if (pick != null) return _caseLike(w, pick);
  return w;
}

final _tok = RegExp(r"[\p{L}\p{M}]+(?:['’][\p{L}\p{M}]+)*", unicode: true);

/// Modernise une ligne de vers.
String modernizeLine(String line) => line.replaceAllMapped(_tok, (m) => modernizeWord(m[0]!));

List<String> modernizeLines(List<String> lines) => [for (final l in lines) modernizeLine(l)];

/// Vrai si la modernisation changerait quelque chose.
bool wouldModernize(List<String> lines) {
  if (_lexicon == null) return false;
  for (final l in lines) {
    if (modernizeLine(l) != l) return true;
  }
  return false;
}
