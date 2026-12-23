import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'poem_parser.dart';

class WikisourceException implements Exception {
  final String message;
  final bool offline;
  WikisourceException(this.message, {this.offline = false});
  @override
  String toString() => message;
}

class SearchHit {
  final String page;
  final String snippet;
  const SearchHit(this.page, this.snippet);
}

class CollectionItem {
  final String page;
  final String label;
  const CollectionItem(this.page, this.label);
}

String foldKey(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final lower = s.toLowerCase().replaceAll('’', "'");
  final sb = StringBuffer();
  for (final r in lower.runes) {
    final ch = String.fromCharCode(r);
    final i = from.indexOf(ch);
    sb.write(i >= 0 ? to[i] : ch);
  }
  return sb.toString();
}

/// Client de l'API publique de fr.wikisource.org (lecture seule).
class WikisourceClient {
  static const endpoint = 'https://fr.wikisource.org/w/api.php';
  static const userAgent = 'Poeme/0.1 (https://github.com/bodriclab/poeme; app de memorisation de poemes)';
  final http.Client _http;
  final Map<String, ParsedPoem> _cache = {};
  final Map<String, Future<ParsedPoem>> _inflight = {};

  WikisourceClient({http.Client? client}) : _http = client ?? http.Client();

  // Au plus 3 requêtes simultanées vers Wikisource (politesse + limites de débit).
  int _active = 0;
  final List<Completer<void>> _waiting = [];

  Future<void> _acquire() async {
    if (_active < 3) {
      _active++;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _active--;
    }
  }

  Future<Map<String, dynamic>> _get(Map<String, String> params) async {
    await _acquire();
    try {
      return await _getOnce(params);
    } finally {
      _release();
    }
  }

  Future<Map<String, dynamic>> _getOnce(Map<String, String> params) async {
    final uri = Uri.parse(endpoint).replace(queryParameters: {
      ...params,
      'format': 'json',
      'formatversion': '2',
      'origin': '*',
    });
    Object? lastError;
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        final r = await _http.get(uri, headers: {'User-Agent': userAgent, 'Api-User-Agent': userAgent}).timeout(const Duration(seconds: 25));
        if (r.statusCode == 200) {
          return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        }
        lastError = 'HTTP ${r.statusCode}';
        if (r.statusCode == 429 || r.statusCode >= 500) {
          final ra = int.tryParse(r.headers['retry-after'] ?? '');
          final wait = ra != null ? ra.clamp(1, 20) * 1000 : 1200 * (1 << attempt);
          await Future.delayed(Duration(milliseconds: wait));
          continue;
        }
        break;
      } on TimeoutException catch (e) {
        lastError = e;
      } catch (e) {
        lastError = e;
        await Future.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
    final offline = lastError is! String;
    throw WikisourceException(
        offline ? 'Wikisource est injoignable (connexion ?).' : 'Wikisource est momentanément saturé ou en erreur ($lastError). Réessaie dans un instant.',
        offline: offline);
  }

  /// Texte d'un poème (avec cache mémoire).
  Future<ParsedPoem> fetchPoem(String page) {
    final c = _cache[page];
    if (c != null) return Future.value(c);
    return _inflight.putIfAbsent(page, () async {
      try {
        final j = await _get({
          'action': 'parse',
          'page': page,
          'prop': 'text',
          'redirects': '1',
          'disableeditsection': '1',
          'disablelimitreport': '1',
        });
        if (j['error'] != null) {
          throw WikisourceException('Page introuvable sur Wikisource.');
        }
        final p = j['parse'] as Map<String, dynamic>;
        final poem = parsePoemHtml(p['text'] as String, p['title'] as String? ?? page);
        _cache[page] = poem;
        return poem;
      } on PoemParseException catch (e) {
        throw WikisourceException(e.message);
      } finally {
        _inflight.remove(page);
      }
    });
  }

  ParsedPoem? cached(String page) => _cache[page];

  /// Recherche plein texte (titre, poète, recueil, vers) dans le domaine principal.
  Future<List<SearchHit>> search(String query, {int offset = 0, int limit = 20}) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final j = await _get({
      'action': 'query',
      'list': 'search',
      'srsearch': q,
      'srnamespace': '0',
      'srlimit': '$limit',
      'sroffset': '$offset',
      'srprop': 'snippet',
    });
    final list = ((j['query'] as Map?)?['search'] as List?) ?? const [];
    return [
      for (final e in list)
        SearchHit(e['title'] as String, (e['snippet'] as String? ?? '').replaceAll(RegExp(r'<[^>]+>'), '')),
    ];
  }

  static final _skipSuffix = RegExp(
      r'/(texte entier|préface|preface|table|table des matières|notes?|titre|introduction|avertissement|sommaire|couverture|éditions|concordance|appendice|index|dédicace|epilogue|épilogue)$',
      caseSensitive: false);

  /// Recherche « vérifiée » : ne renvoie que des pages contenant bien un poème, avec
  /// poète / recueil / nombre de vers. Les pages sont récupérées en parallèle (4 à la fois).
  Future<List<ParsedPoem>> searchPoems(String query, {int offset = 0, int limit = 12}) async {
    final hits = (await search(query, offset: offset, limit: limit))
        .where((h) => !_skipSuffix.hasMatch(h.page) && !h.page.startsWith('Auteur:'))
        .toList();
    final out = List<ParsedPoem?>.filled(hits.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= hits.length) return;
        try {
          out[i] = await fetchPoem(hits[i].page);
        } on WikisourceException catch (e) {
          if (e.offline) rethrow;
        }
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));
    return out.whereType<ParsedPoem>().toList();
  }

  /// Sous-pages d'un recueil (`prefix` finit par « / »), triées alphabétiquement.
  Future<List<CollectionItem>> listCollection(String prefix) async {
    final items = <CollectionItem>[];
    String? cont;
    for (var i = 0; i < 6; i++) {
      final j = await _get({
        'action': 'query',
        'list': 'allpages',
        'apprefix': prefix,
        'aplimit': '500',
        'apfilterredir': 'nonredirects',
        if (cont != null) 'apcontinue': cont,
      });
      final pages = ((j['query'] as Map?)?['allpages'] as List?) ?? const [];
      for (final p in pages) {
        final t = p['title'] as String;
        if (_skipSuffix.hasMatch(t)) continue;
        items.add(CollectionItem(t, _cleanLabel(t.substring(prefix.length))));
      }
      cont = (j['continue'] as Map?)?['apcontinue'] as String?;
      if (cont == null) break;
    }
    items.sort((a, b) => foldKey(a.label).compareTo(foldKey(b.label)));
    return items;
  }

  static String _cleanLabel(String s) => s.replaceAll('\u00A0', ' ').trim();

  void dispose() => _http.close();
}
