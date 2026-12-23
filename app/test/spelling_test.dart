import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/spelling.dart';
import 'package:poeme/services/notifications.dart';
import 'package:poeme/state/app_state.dart';

ParsedPoem load(String name) {
  final pages = jsonDecode(File('test/fixtures/_pages.json').readAsStringSync()) as Map<String, dynamic>;
  return parsePoemHtml(File('test/fixtures/$name.html').readAsStringSync(), pages[name] as String);
}

void main() {
  setUpAll(() {
    final gz = File('assets/lexicon/fr_words.txt.gz').readAsBytesSync();
    setLexicon(utf8.decode(gzip.decode(gz)).split('\n'));
  });

  test('Marbeuf : « Et la mer et l’amour » en orthographe moderne', () {
    final p = load('marbeuf_mer');
    final modern = modernizeLines(p.lines).where((l) => l.isNotEmpty).toList();
    expect(modern, [
      'Et la mer et l’amour ont l’amer pour partage,',
      'Et la mer est amère, et l’amour est amer,',
      'L’on s’abîme en l’amour aussi bien qu’en la mer,',
      'Car la mer et l’amour ne sont point sans orage.',
      'Celui qui craint les eaux qu’il demeure au rivage,',
      'Celui qui craint les maux qu’on souffre pour aimer,',
      'Qu’il ne se laisse pas à l’amour enflammer,',
      'Et tous deux ils seront sans hasard de naufrage.',
      'La mère de l’amour eut la mer pour berceau,',
      'Le feu sort de l’amour, sa mère sort de l’eau,',
      'Mais l’eau contre ce feu ne peut fournir des armes.',
      'Si l’eau pouvait éteindre un brasier amoureux,',
      'Ton amour qui me brûle est si fort douloureux,',
      'Que j’eusse éteint son feu de la mer de mes larmes.',
    ]);
    // l'original n'est pas modifié
    expect(p.lines.join('\n'), contains('Celuy'));
    expect(wouldModernize(p.lines), isTrue);
  });

  test('Marbeuf : second sonnet (ẽ, i’, vn, moy, ame)', () {
    final all = modernizeLines(load('marbeuf2').lines).join('\n');
    for (final w in ['pouvaient', 'je priai', 'lui plût', 'Un remède', 'pût', 'Montre-moi', 'cette âme', 'je lui', 'une chose', 'flèche', 'ma mère', 'Téméraire']) {
      expect(all, contains(w), reason: w);
    }
    expect(all, isNot(contains('ẽ')));
  });

  test('formes isolées', () {
    const cases = {
      'celuy': 'celui', 'Celuy': 'Celui', 'luy': 'lui', 'moy': 'moi', 'vn': 'un', 'Vn': 'Un', 'vne': 'une',
      'riuage': 'rivage', 'pouuoit': 'pouvait', 'estoit': 'était', 'estoient': 'étaient', 'estre': 'être',
      'estes': 'êtes', 'brusle': 'brûle', 'esteindre': 'éteindre', 'hazard': 'hasard', 'mere': 'mère', 'ame': 'âme',
      'i’eusse': 'j’eusse', 'ie': 'je', 'naufrage': 'naufrage', 'vous': 'vous', 'vostre': 'votre', 'nostre': 'notre',
      'mesme': 'même', 'françois': 'français', 'estoit-il': 'était-il', 'm’auoit': 'm’avait', 'qu’il': 'qu’il',
      'monstre': 'monstre', 'temps': 'temps', 'toujours': 'toujours', 'peut': 'peut', 'trois': 'trois',
    };
    cases.forEach((a, b) => expect(modernizeWord(a), b, reason: a));
  });

  test('Du Bellay : Heureux qui comme Ulysse', () {
    final all = modernizeLines(load('dubellay_ulysse').lines).join('\n');
    for (final w in ['Ulysse', 'voyage', 'celui là', 'Vivre', 'âge', 'village', 'pauvre', 'séjour', 'hélas', 'douceur']) {
      expect(all, contains(w), reason: w);
    }
    expect(all, isNot(contains('Vlysse')));
    expect(all, isNot(contains('uoyage')));
  });

  test('Ronsard : Quand vous serez bien vieille, Mignonne', () {
    final a = modernizeLines(load('ronsard_vieille').lines).join('\n');
    for (final w in ['auprès', 'dévidant', 'émerveillant', 'célébrait', 'j’étais', 'Déjà', 'demi', 'réveillant', 'Bénissant', 'votre', 'serai', 'prendrai', 'foyer', 'dédain', 'aujourd’hui']) {
      expect(a, contains(w), reason: w);
    }
    final b = modernizeLines(load('ronsard_mignonne2').lines).join('\n');
    for (final w in ['avait déclose', 'cette vesprée', 'votre pareil', 'vraiment marâtre', 'votre âge fleuronne']) {
      expect(b, contains(w), reason: w);
    }
  });

  test('La Fontaine (éd. Barbin, orthographe ancienne)', () {
    final a = modernizeLines(load('barbin_corbeau').lines).join('\n');
    for (final w in ['Maître Corbeau', 'Tenait', 'Maître Renard', 'alléché', 'Lui tint', 'vous êtes joli', 'votre ramage', 'Phénix', 'hôtes', 'joie', 'montrer', 'proie', 'flatteur', 'celui', 'prendrait']) {
      expect(a, contains(w), reason: w);
    }
    final b = modernizeLines(load('barbin_cigale').lines).join('\n');
    for (final w in ['Fourmi', 'prêter', 'foi', 'prêteuse', 'chantais', 'Été', 'dépourvue']) {
      expect(b, contains(w), reason: w);
    }
  });

  test('Lamartine 1820 (avant 1835) : imparfaits en -oit', () {
    final all = modernizeLines(load('lamartine_lac1820').lines).join('\n');
    expect(all, contains('devait revoir'));
    expect(all, contains('mugissais'));
    expect(all, contains('frappaient'));
    expect(all, contains('abîmes'));
  });

  test('XIXe/XXe siècle et éditions modernes : aucun changement', () {
    for (final n in ['hugo_demain', 'hugo_booz', 'baudelaire_balcon', 'rimbaud_dormeur', 'verlaine_chanson', 'apollinaire_pont', 'nerval_desdichado', 'fontaine_cigale']) {
      final p = load(n);
      expect(modernizeLines(p.lines), p.lines, reason: n);
    }
  });

  test('AppState : affichage moderne, poètes du XIXe exclus, réglage', () {
    final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
    final st = AppState(catalog: catalog, notifier: NotificationService());
    final p = load('marbeuf_mer');
    expect(st.displayLines(p.lines, 'Pierre de Marbeuf').join('\n'), contains('Celui'));
    expect(st.displayLines(p.lines, 'Pierre de Marbeuf', original: true).join('\n'), contains('Celuy'));
    expect(st.hasOriginalSpelling(p.lines, 'Pierre de Marbeuf'), isTrue);
    // poète du XIXe : jamais modernisé, même si le texte avait une forme ancienne
    expect(st.canModernize('Victor Hugo'), isTrue); // né en 1802 : autorisé, mais ses textes sont déjà modernes (aucun changement)
    expect(st.canModernize('Charles Baudelaire'), isFalse);
    expect(st.canModernize('Pierre de Ronsard'), isTrue);
    expect(st.canModernize('Jean de La Fontaine'), isTrue);
    expect(st.canModernize('Alphonse de Lamartine'), isTrue);
    expect(st.displayLines(p.lines, 'Charles Baudelaire').join('\n'), contains('Celuy'));
    // réglage désactivé
    st.settings.modernSpelling = false;
    expect(st.displayLines(p.lines, 'Pierre de Marbeuf').join('\n'), contains('Celuy'));
    // persistance du réglage
    final j = st.settings.toJson();
    expect(AppSettings.fromJson(j).modernSpelling, isFalse);
    expect(AppSettings.fromJson({}).modernSpelling, isTrue);
  });
}
