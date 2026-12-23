import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

class PoemParseException implements Exception {
  final String message;
  PoemParseException(this.message);
  @override
  String toString() => message;
}

/// Poème extrait d'une page Wikisource. `lines` : '' = séparation de strophes.
class ParsedPoem {
  final String page; // titre de la page Wikisource
  final String title;
  final String poet;
  final String collection;
  final List<String> lines;
  final bool poemMarkup; // false si extrait par heuristique (balisage <poem> absent)
  const ParsedPoem({
    required this.page,
    required this.title,
    required this.poet,
    required this.collection,
    required this.lines,
    this.poemMarkup = true,
  });

  int get verses => lines.where((l) => l.trim().isNotEmpty).length;
  String get firstLine => lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
}

/// Glyphes anciens de Wikisource -> caractères d'aujourd'hui. L'orthographe d'époque est conservée.
/// ſ -> s, ligatures ﬁ ﬂ ﬀ ﬃ ﬄ ﬅ ﬆ décomposées, « & » isolé -> « et », espaces insécables/fines -> espace,
/// caractères invisibles (soft hyphen, zéro-largeur, BOM) et U+0346 supprimés. æ/œ sont gardés.
String normalizeText(String s) {
  if (s.isEmpty) return s;
  var t = s
      .replaceAll('\u017F', 's')
      .replaceAll('\uFB00', 'ff')
      .replaceAll('\uFB01', 'fi')
      .replaceAll('\uFB02', 'fl')
      .replaceAll('\uFB03', 'ffi')
      .replaceAll('\uFB04', 'ffl')
      .replaceAll('\uFB05', 'st')
      .replaceAll('\uFB06', 'st')
      .replaceAll(RegExp('[\u00A0\u202F\u2009\u200A\u2007\u2008\u2002\u2003\u2004\u2005\u2006\u3000]'), ' ')
      .replaceAll(RegExp('[\u00AD\u200B\u200C\u200D\u2060\uFEFF\u0346]'), '');
  t = t.replaceAllMapped(RegExp(r'(^|[\s(«“"—–-])&(?=$|[\s,;.:!?)»”"])'), (m) => '${m[1]}et');
  return t;
}

String _clean(String s) => normalizeText(s).replaceAll(RegExp(r'[ \t\r\n]+'), ' ').trim();

String _cleanTitle(String s) {
  var t = _clean(s.replaceAll('\u00A0', ' ').replaceAll('\u202F', ' '));
  // «  Demain, dès l’aube…  » -> Demain, dès l’aube…
  final m = RegExp(r'^[«"“]\s*(.*?)\s*[»"”]$').firstMatch(t);
  if (m != null) t = m.group(1)!;
  return t;
}

String _text(Element? e) => e == null ? '' : _clean(e.text);

const _noise = [
  'style', 'script', '.ws-noexport', '.pagenum', '.ws-pagenum', 'sup.reference', '.reference', '.mw-editsection',
  '.noprint', '.mw-empty-elt', '.ws-footer', '.mw-cite-backlink', 'audio', 'figure', 'img', '.numeral', '.numero',
];

class _Builder {
  final paragraphs = <List<String>>[<String>[]];
  final StringBuffer buf = StringBuffer();
  bool hasText = false;

  List<String> get _cur => paragraphs.last;

  void text(String s) {
    buf.write(s);
    if (s.trim().isNotEmpty) hasText = true;
  }

  void flush({bool force = false}) {
    final line = _clean(buf.toString());
    buf.clear();
    if (line.isNotEmpty) {
      _cur.add(line);
    } else if (force) {
      _cur.add('');
    }
    hasText = false;
  }

  /// <br> : fin de ligne ; un <br> sur une ligne vide = ligne blanche (strophe).
  void br() => flush(force: true);

  void newParagraph() {
    flush();
    if (_cur.isNotEmpty) paragraphs.add(<String>[]);
  }
}

void _walk(Node n, _Builder b) {
  if (n is Text) {
    b.text(n.text);
    return;
  }
  if (n is! Element) return;
  switch (n.localName) {
    case 'br':
      b.br();
      return;
    case 'p':
      b.newParagraph();
      for (final c in n.nodes) {
        _walk(c, b);
      }
      b.flush();
      b.newParagraph();
      return;
    case 'div':
    case 'li':
    case 'dd':
    case 'dt':
    case 'blockquote':
      b.flush();
      for (final c in n.nodes) {
        _walk(c, b);
      }
      b.flush();
      return;
    default:
      for (final c in n.nodes) {
        _walk(c, b);
      }
  }
}

/// Assemble les paragraphes en lignes avec '' entre strophes.
List<String> _assemble(List<List<String>> paragraphs) {
  final paras = paragraphs.where((p) => p.any((l) => l.isNotEmpty)).toList();
  final out = <String>[];
  // Un poème où chaque <p> ne contient qu'une ligne : les <p> sont des vers, pas des strophes.
  final singleLine = paras.length > 3 && paras.every((p) => p.where((l) => l.isNotEmpty).length <= 1);
  for (final p in paras) {
    if (out.isNotEmpty && !singleLine && out.last != '') out.add('');
    out.addAll(p);
  }
  // dédoublonne les lignes vides et rogne les bords
  final res = <String>[];
  for (final l in out) {
    if (l.isEmpty && (res.isEmpty || res.last.isEmpty)) continue;
    res.add(l);
  }
  while (res.isNotEmpty && res.last.isEmpty) {
    res.removeLast();
  }
  return res;
}

bool _insidePoem(Element e) {
  for (Element? p = e.parent; p != null; p = p.parent) {
    if (p.classes.contains('poem')) return true;
  }
  return false;
}

/// Extrait titre, poète, recueil et vers d'une page Wikisource rendue par action=parse.
/// Lance [PoemParseException] si la page ne contient pas de poème.
ParsedPoem parsePoemHtml(String htmlText, String pageTitle) {
  final doc = html_parser.parse(htmlText);
  final root = doc.querySelector('.mw-parser-output') ?? doc.body ?? doc.documentElement!;

  // --- métadonnées (avant de retirer .ws-noexport qui contient l'en-tête)
  String poet = _text(root.querySelector('.ws-author'));
  if (poet.isEmpty) poet = _text(root.querySelector('.headertemplate-author'));
  if (poet.isEmpty) poet = _text(root.querySelector('[itemprop="author"] [itemprop="name"]'));
  poet = poet.replaceAll('\u00A0', ' ');

  final segs = pageTitle.split('/');
  final last = _cleanTitle(segs.last);
  // Titre de page court et sans guillemets : on le garde ; sinon (incipit) on prend l'en-tête.
  String title = (last.isNotEmpty && last.length <= 60 && !segs.last.contains('«') && !segs.last.contains('('))
      ? last
      : _cleanTitle(_text(root.querySelector('.ws-chapter')));
  if (title.isEmpty) title = _cleanTitle(_text(root.querySelector('.ws-title')));
  if (title.isEmpty) title = _cleanTitle(_text(root.querySelector('.headertemplate-title')));
  if (title.isEmpty) title = last;
  // Les titres tout en majuscules (« LE PONT MIRABEAU ») ne sont pas gardés tels quels.
  if (title.length > 3 && title == title.toUpperCase() && title != title.toLowerCase()) {
    title = title[0] + title.substring(1).toLowerCase();
  }

  String collection;
  if (segs.length >= 3) {
    collection = _cleanTitle(segs[segs.length - 2]);
  } else {
    final ref = root.querySelector('.headertemplate-reference [itemprop="isPartOf"] [itemprop="name"]');
    collection = _cleanTitle(_text(ref));
    if (collection.isEmpty && segs.length > 1) collection = _cleanTitle(segs[segs.length - 2]);
  }

  // --- nettoyage
  for (final sel in _noise) {
    for (final e in root.querySelectorAll(sel).toList()) {
      e.remove();
    }
  }

  // --- blocs de poème
  final nodes = root.querySelectorAll('.poem, h2, h3, h4, h5').where((e) => !_insidePoem(e)).toList();
  final b = _Builder();
  var any = false;
  var pendingBreak = false;
  for (final e in nodes) {
    if (e.classes.contains('poem')) {
      if (pendingBreak && any) {
        b.newParagraph();
        b.paragraphs.last.add('');
      }
      pendingBreak = false;
      b.flush();
      for (final c in e.nodes) {
        _walk(c, b);
      }
      b.flush();
      any = true;
    } else if (any) {
      pendingBreak = true;
    }
  }
  var lines = any ? _assemble(b.paragraphs) : <String>[];
  var markup = true;

  if (lines.length < 2) {
    // Repli : <p> contenant des <br> (vers) en dehors des en-têtes
    markup = false;
    final fb = _Builder();
    for (final p in root.querySelectorAll('p')) {
      if (p.querySelector('br') == null) continue;
      fb.newParagraph();
      for (final c in p.nodes) {
        _walk(c, fb);
      }
      fb.flush();
    }
    lines = _assemble(fb.paragraphs);
  }
  if (lines.where((l) => l.isNotEmpty).length < 2) {
    throw PoemParseException("Cette page ne contient pas de poème en vers.");
  }
  return ParsedPoem(page: pageTitle, title: title, poet: poet, collection: collection, lines: lines, poemMarkup: markup);
}
