import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/services/poem_parser.dart';

ParsedPoem load(String name) {
  final pages = jsonDecode(File('test/fixtures/_pages.json').readAsStringSync()) as Map<String, dynamic>;
  return parsePoemHtml(File('test/fixtures/$name.html').readAsStringSync(), pages[name] as String);
}

List<List<String>> stanzas(ParsedPoem p) {
  final out = <List<String>>[];
  var cur = <String>[];
  for (final l in p.lines) {
    if (l.isEmpty) {
      out.add(cur);
      cur = [];
    } else {
      cur.add(l);
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

void main() {
  test('Hugo, Demain dès l\'aube : 3 quatrains, métadonnées de l\'en-tête', () {
    final p = load('hugo_demain');
    expect(p.poet, 'Victor Hugo');
    expect(p.collection, 'Les Contemplations');
    expect(p.title, 'Demain, dès l’aube…');
    expect(stanzas(p).map((s) => s.length), [4, 4, 4]);
    expect(p.lines.first, 'Demain, dès l’aube, à l’heure où blanchit la campagne,');
    expect(p.lines.last, 'Un bouquet de houx vert et de bruyère en fleur.');
  });

  test('Baudelaire, Le Balcon : poème coupé sur deux pages Wikisource, 6 strophes de 5 vers', () {
    final p = load('baudelaire_balcon');
    expect(p.title, 'Le Balcon');
    expect(stanzas(p).map((s) => s.length), [5, 5, 5, 5, 5, 5]);
    expect(p.verses, 30);
    expect(p.lines.any((l) => l.contains('\u00A0') == false && l.contains('  ')), false); // pas de doubles espaces
  });

  test('Apollinaire, Pont Mirabeau : titre en capitales normalisé, refrain', () {
    final p = load('apollinaire_pont');
    expect(p.title, 'Le Pont Mirabeau');
    expect(p.poet, 'Guillaume Apollinaire');
    expect(p.verses, 24);
    expect(p.lines.first, 'Sous le pont Mirabeau coule la Seine');
  });

  test('Rimbaud, Le Dormeur du val : sonnet 14 vers (4-4-3-3)', () {
    final p = load('rimbaud_dormeur');
    expect(p.verses, 14);
    expect(stanzas(p).map((s) => s.length), [4, 4, 3, 3]);
    expect(p.collection, 'Poésies');
  });

  test('La Fontaine, La Cigale : vers courts, pas de lignes vides en trop', () {
    final p = load('fontaine_cigale');
    expect(p.verses, 22);
    expect(p.lines.first, startsWith('La cigale'));
    expect(p.lines.last.replaceAll('\u00A0', ' '), 'Eh bien ! dansez maintenant.');
    expect(p.lines.contains(''), true);
    expect(p.lines.last.isNotEmpty && p.lines.first.isNotEmpty, true);
  });

  test('Heredia, Verlaine, Hugo (long) : vers comptés, aucune ligne vide double', () {
    expect(load('heredia_soleil').verses, 14);
    expect(load('verlaine_chanson').verses, 18);
    expect(load('hugo_veni').verses, 32);
    final booz = load('hugo_booz');
    expect(booz.verses, 91);
    for (final p in [booz, load('hugo_veni'), load('verlaine_chanson')]) {
      for (var i = 1; i < p.lines.length; i++) {
        expect(p.lines[i].isEmpty && p.lines[i - 1].isEmpty, false);
      }
      expect(p.lines.first.isNotEmpty && p.lines.last.isNotEmpty, true);
    }
  });

  test('page qui n\'est pas un poème (page d\'accueil d\'un recueil) : refusée', () {
    expect(() => load('hub_contemplations'), throwsA(isA<PoemParseException>()));
  });

  test('HTML <poem> avec un <p> par strophe et <br> par vers', () {
    const h = '<div class="mw-parser-output"><div class="poem"><p>Un<br />deux<br />trois</p><p>quatre<br />cinq</p></div></div>';
    final p = parsePoemHtml(h, 'Test/Poème');
    expect(p.lines, ['Un', 'deux', 'trois', '', 'quatre', 'cinq']);
    expect(p.title, 'Poème');
    expect(p.collection, 'Test');
  });

  test('HTML sans classe poem : repli sur les <p> à <br>', () {
    const h = '<div class="mw-parser-output"><p>Intro sans vers</p><p>Vers un<br/>Vers deux<br/>Vers trois</p></div>';
    final p = parsePoemHtml(h, 'X');
    expect(p.poemMarkup, false);
    expect(p.lines, ['Vers un', 'Vers deux', 'Vers trois']);
  });

  test('numéros de page et notes retirés', () {
    const h = '<div class="mw-parser-output"><div class="poem"><p>Vers un<sup class="reference">[1]</sup><br/><span class="pagenum">12</span>Vers deux</p></div></div>';
    expect(parsePoemHtml(h, 'X/Y').lines, ['Vers un', 'Vers deux']);
  });

  group('glyphes anciens', () {
    test('normalizeText : ſ, ligatures, & isolé, espaces spéciaux, invisibles', () {
      expect(normalizeText('eſt auſſi ſont'), 'est aussi sont');
      expect(normalizeText('\uFB01n \uFB02euve \uFB00 o\uFB03ce \uFB05 \uFB06'), 'fin fleuve ff office st st');
      expect(normalizeText('Pierre & Paul, & moi'), 'Pierre et Paul, et moi');
      expect(normalizeText('AT&T'), 'AT&T'); // & collé à un mot : inchangé
      expect(normalizeText('Dieu\u00A0!\u202FOui\u2009ici'), 'Dieu ! Oui ici');
      expect(normalizeText('ab\u00ADc\u200Bd\uFEFFe\u0346'), 'abcde');
      expect(normalizeText('cœur æther'), 'cœur æther'); // œ/æ conservés
      expect(normalizeText("riuage vn pouuoit"), 'riuage vn pouuoit'); // orthographe d'époque conservée
    });

    test('Marbeuf (vraie page Wikisource) : aucun ſ, orthographe d\'époque conservée', () {
      final raw = File('test/fixtures/marbeuf_mer.html').readAsStringSync();
      expect(raw.contains('\u017F'), isTrue); // la source contient bien des ſ
      final p = load('marbeuf_mer');
      expect(p.poet, 'Pierre de Marbeuf');
      final all = p.lines.join('\n');
      expect(all.contains('\u017F'), isFalse);
      expect(all.contains('\u00A0'), isFalse);
      expect(p.lines.first, 'Et la mer et l’amour ont l’amer pour partage,');
      expect(all, contains('riuage'));
      expect(all, contains('pouuoit'));
      expect(p.verses, 14);
    });
  });
}
