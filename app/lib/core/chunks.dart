import 'dart:math' as math;

/// Découpage d'un poème en morceaux pour l'apprendre progressivement.
///
/// Un morceau vise environ 15 vers de longueur courante (alexandrins). Chaque vers
/// « pèse » selon sa longueur : un alexandrin (~12 syllabes) pèse 1, un vers court
/// pèse moins (jusqu'à 0,7), un vers long davantage (jusqu'à 1,5). Un morceau est
/// plein quand la somme des poids atteint ~15 : les vers plus courts que l'octosyllabe
/// donnent donc des morceaux d'un peu plus de vers, les vers longs des morceaux plus courts.
///
/// Les coupures se font de préférence entre deux strophes. Une strophe n'est coupée
/// que si elle est trop longue pour tenir dans un morceau. Le découpage équilibre
/// les morceaux pour ne pas laisser un dernier morceau minuscule.

/// Longueur de référence : l'alexandrin (12 syllabes).
const double kReferenceSyllables = 12;

/// Poids visé d'un morceau (≈ 15 alexandrins).
const double kChunkTarget = 15;

/// En dessous de ce poids total, le poème tient en un seul morceau (pas de découpage proposé).
const double kMinSplitWeight = 23;

final _vowels = RegExp('[aeiouyàâäéèêëîïôöùûüœæ]', caseSensitive: false);
final _letters = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _wordSplit = RegExp(r"[^\p{L}œæ]+", unicode: true);

/// Ligne décorative (séparation de sections : « * », « *** »…) : ni vers ni texte.
bool isDecorativeLine(String l) => l.trim().isNotEmpty && !_letters.hasMatch(l);

/// Vrai si la ligne est un vers.
bool isVerseLine(String l) => l.trim().isNotEmpty && _letters.hasMatch(l);

int _wordSyllables(String w) {
  var groups = 0;
  var inGroup = false;
  for (final ch in w.split('')) {
    final v = _vowels.hasMatch(ch);
    if (v && !inGroup) groups++;
    inGroup = v;
  }
  if (groups == 0) return 1;
  // « e » muet final (et « es » du pluriel) ne compte pas, sauf dans un monosyllabe (le, de, mes…).
  if (groups > 1 && RegExp(r'e[s]?$').hasMatch(w) && !w.endsWith('ée') && !w.endsWith('ées')) groups--;
  return groups;
}

/// Estimation simple du nombre de syllabes d'un vers (suffisante pour doser les morceaux).
int estimateSyllables(String line) {
  var n = 0;
  for (final w in line.toLowerCase().split(_wordSplit)) {
    if (w.isNotEmpty) n += _wordSyllables(w);
  }
  return n;
}

/// Poids d'un vers : 1 pour un octosyllabe ou un alexandrin (longueurs courantes),
/// moins (jusqu'à 0,7) pour un vers plus court, davantage (jusqu'à 1,5) au-delà de 13 syllabes.
double verseWeight(String line) {
  final s = estimateSyllables(line);
  if (s >= 8) return (1 + (s - 13) * 0.12).clamp(1.0, 1.5).toDouble();
  return (1 - (8 - s) * 0.075).clamp(0.7, 1.0).toDouble();
}

/// Un morceau : lignes [start, end) de la liste `lines` du poème.
class ChunkSpan {
  final int start;
  final int end;
  const ChunkSpan(this.start, this.end);
  @override
  String toString() => 'ChunkSpan($start, $end)';
}

class _Unit {
  int start;
  int end;
  double weight = 0;
  bool startsSection = false;
  _Unit(this.start, this.end);
}

List<_Unit> _stanzas(List<String> lines) {
  final out = <_Unit>[];
  _Unit? cur;
  var sectionPending = false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty) {
      cur = null;
      continue;
    }
    if (isDecorativeLine(l)) {
      cur = null;
      sectionPending = true;
      continue;
    }
    if (cur == null) {
      cur = _Unit(i, i + 1)..startsSection = sectionPending;
      sectionPending = false;
      out.add(cur);
    }
    cur.end = i + 1;
    cur.weight += verseWeight(l);
  }
  return _mergeBrokenStanzas(out, lines);
}

final _continues = RegExp(r"[,\-–—]$|[^\s\p{P}]$|'$|’$", unicode: true);

/// Sur Wikisource, un changement de page coupe parfois une strophe en deux blocs séparés
/// par une ligne vide. Si un bloc se termine au milieu d'une phrase (virgule, trait d'union,
/// sans ponctuation), on le recolle au bloc suivant.
List<_Unit> _mergeBrokenStanzas(List<_Unit> st, List<String> lines) {
  final out = <_Unit>[];
  for (final u in st) {
    if (out.isNotEmpty && !u.startsSection) {
      final prev = out.last;
      final lastLine = lines.sublist(prev.start, prev.end).lastWhere(isVerseLine).trim();
      if (_continues.hasMatch(lastLine)) {
        prev.end = u.end;
        prev.weight += u.weight;
        continue;
      }
    }
    out.add(u);
  }
  return out;
}

/// Poids total du poème.
double poemWeight(List<String> lines) => lines.where(isVerseLine).fold(0.0, (s, l) => s + verseWeight(l));

/// Découpe le poème en morceaux. Renvoie un seul morceau si le poème est court.
List<ChunkSpan> splitIntoChunks(List<String> lines) {
  final stanzas = _stanzas(lines);
  if (stanzas.isEmpty) return const [];
  final total = stanzas.fold(0.0, (s, u) => s + u.weight);
  final whole = [ChunkSpan(0, lines.length)];
  if (total < kMinSplitWeight) return whole;

  // Strophes trop longues : coupées en parts équilibrées, à l'intérieur de la strophe.
  const maxUnit = kChunkTarget * 1.35;
  final units = <_Unit>[];
  for (final s in stanzas) {
    if (s.weight <= maxUnit) {
      units.add(s);
      continue;
    }
    final parts = math.max(2, (s.weight / kChunkTarget).round());
    final goal = s.weight / parts;
    var piece = _Unit(s.start, s.start)..startsSection = s.startsSection;
    var acc = 0.0;
    var made = 0;
    for (var i = s.start; i < s.end; i++) {
      final l = lines[i];
      piece.end = i + 1;
      if (!isVerseLine(l)) continue;
      final w = verseWeight(l);
      piece.weight += w;
      acc += w;
      final rest = lines.sublist(i + 1, s.end).any(isVerseLine);
      if (made < parts - 1 && rest && acc >= goal * (made + 1) - w / 2) {
        units.add(piece);
        made++;
        piece = _Unit(i + 1, i + 1);
      }
    }
    if (lines.sublist(piece.start, piece.end).any(isVerseLine)) units.add(piece);
  }

  // Programmation dynamique : regrouper les unités consécutives en morceaux proches de la cible,
  // avec un nombre de morceaux choisi pour que chacun fasse environ 15.
  final n = units.length;
  final k = math.max(2, (total / kChunkTarget).round());
  final ideal = total / k;
  final pre = List<double>.filled(n + 1, 0);
  for (var i = 0; i < n; i++) {
    pre[i + 1] = pre[i] + units[i].weight;
  }
  double cost(int i, int j) {
    final w = pre[j] - pre[i];
    var c = math.pow((w - ideal) / ideal, 2).toDouble() * 10;
    if (w > kChunkTarget * 1.6) c += (w - kChunkTarget * 1.6) * 2;
    if (w < kChunkTarget * 0.5) c += (kChunkTarget * 0.5 - w) * 2;
    if (j < n && units[j].startsSection) c -= 0.15;
    return c;
  }

  final best = List<double>.filled(n + 1, double.infinity);
  final from = List<int>.filled(n + 1, 0);
  best[0] = 0;
  for (var j = 1; j <= n; j++) {
    for (var i = 0; i < j; i++) {
      final c = best[i] + cost(i, j);
      if (c < best[j]) {
        best[j] = c;
        from[j] = i;
      }
    }
  }
  final starts = <int>[];
  for (var j = n; j > 0; j = from[j]) {
    starts.add(from[j]);
  }
  final order = starts.reversed.toList();
  if (order.length < 2) return whole;
  final spans = <ChunkSpan>[];
  for (var c = 0; c < order.length; c++) {
    final a = c == 0 ? 0 : units[order[c]].start;
    final b = c == order.length - 1 ? lines.length : units[order[c + 1]].start;
    spans.add(ChunkSpan(a, b));
  }
  return spans;
}

/// Le poème est-il assez long pour être appris en plusieurs morceaux ?
bool canSplitIntoChunks(List<String> lines) => splitIntoChunks(lines).length >= 2;

/// Nombre de vers d'un morceau.
int chunkVerses(List<String> lines, int start, int end) => lines.sublist(start, end).where(isVerseLine).length;

/// Lignes d'un morceau, sans lignes vides ni séparateurs décoratifs au début ou à la fin.
List<String> chunkLines(List<String> lines, int start, int end) {
  var a = start, b = end;
  bool skip(String l) => l.trim().isEmpty || isDecorativeLine(l);
  while (a < b && skip(lines[a])) {
    a++;
  }
  while (b > a && skip(lines[b - 1])) {
    b--;
  }
  return lines.sublist(a, b);
}
