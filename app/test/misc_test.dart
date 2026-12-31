import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/dates.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/models/poem.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/store.dart';
import 'package:poeme/services/social.dart';
import 'package:poeme/services/suggestions.dart';
import 'package:poeme/services/updater.dart';
import 'package:poeme/state/app_state.dart';
import 'dart:math';

ParsedPoem fake(String id, {int verses = 10, String poet = 'Victor Hugo'}) => ParsedPoem(
    page: id, title: id, poet: poet, collection: 'Recueil', lines: [for (var i = 0; i < verses; i++) 'Vers numéro $i de $id']);

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());

  test('versions : comparaison sémantique', () {
    expect(compareVersions('0.1.1', '0.1.0'), 1);
    expect(compareVersions('v0.2.0', '0.10.0'), -1);
    expect(compareVersions('1.0.0+3', '1.0.0'), 0);
    expect(compareVersions('0.1', '0.1.0'), 0);
  });

  test('release GitHub : APK détecté, brouillons ignorés', () {
    final j = {
      'tag_name': 'v0.2.0',
      'body': 'Notes',
      'assets': [
        {'name': 'poeme-0.2.0.apk', 'browser_download_url': 'https://x/poeme-0.2.0.apk', 'size': 1234},
      ],
    };
    final u = parseRelease(j)!;
    expect(u.version, '0.2.0');
    expect(u.apkUrl, endsWith('.apk'));
    expect(parseRelease({...j, 'draft': true}), isNull);
    expect(parseRelease({'tag_name': 'v1', 'assets': []}), isNull);
  });

  test('URL serveur normalisée', () {
    expect(normalizeServerUrl('100.64.0.1:8000/'), 'http://100.64.0.1:8000');
    expect(normalizeServerUrl('https://x.ts.net'), 'https://x.ts.net');
  });

  test('catalogue : poètes, recueils, poèmes populaires', () {
    expect(catalog.poets.length, greaterThan(20));
    expect(catalog.allPopular.length, greaterThan(120));
    final r = catalog.search('hugo contemplations');
    expect(r.poets.map((p) => p.name), contains('Victor Hugo'));
    expect(r.collections.map((c) => c.title), contains('Les Contemplations'));
    expect(catalog.search('Éléphants').poems, isNotEmpty); // insensible aux accents/casse
    expect(catalog.search('elephants').poems, isNotEmpty);
  });

  test('suggestions : 3 poèmes, classiques d\'abord, époques variées, sans doublon ni exclus', () {
    final picker = SuggestionPicker(catalog, rng: Random(1));
    final excluded = <String>{};
    final seenAll = <String>{};
    for (var round = 0; round < 6; round++) {
      final s = picker.pick(excluded: excluded);
      expect(s.length, 3);
      expect(s.map((e) => e.page).toSet().length, 3);
      for (final c in s) {
        expect(seenAll.contains(c.page), false);
        seenAll.add(c.page);
        excluded.add(c.page);
      }
      if (round < 3) {
        expect(s.every((c) => catalog.isTop(c.poet)), true, reason: 'round $round: grands classiques d\'abord');
      }
      expect(s.map((c) => c.poet.name).toSet().length, 3, reason: 'poètes différents');
    }
    // au premier tirage au moins 2 siècles différents
    final first = SuggestionPicker(catalog, rng: Random(5)).pick(excluded: {});
    expect(first.map((c) => c.poet.century).toSet().length, greaterThanOrEqualTo(2));
  });

  group('AppState', () {
    late DateTime now;
    late AppState st;
    setUp(() {
      now = DateTime(2026, 12, 23, 9);
      st = AppState(catalog: catalog, clock: () => now);
    });

    test('apprendre, réciter, score, série', () {
      st.addQueued(fake('P1', verses: 20));
      expect(st.queued.length, 1);
      expect(st.score.score, 0);
      st.markLearned('P1');
      final p = st.poem('P1')!;
      expect(p.status, PoemStatus.learned);
      expect(p.nextDue, DateTime(2026, 12, 24));
      expect(st.score.score, closeTo(20 * 0.30, 1e-9));
      expect(st.dueToday, isEmpty);
      expect(st.streak, 1);
      now = DateTime(2026, 12, 24, 8);
      expect(st.dueToday.map((e) => e.poem.id), ['P1']);
      st.review('P1', Rating.bien);
      expect(p.stage, 1);
      expect(p.nextDue, DateTime(2026, 12, 26)); // J+3
      expect(st.streak, 2);
      expect(st.score.score, closeTo(20 * 0.45, 1e-9));
    });

    test('nouveau poème : toutes les 7 jours par défaut', () {
      expect(st.newPoemDue, true);
      st.addQueued(fake('P1'));
      st.markLearned('P1');
      expect(st.newPoemDue, false);
      expect(st.daysUntilNewPoem, 7);
      now = DateTime(2026, 12, 30);
      expect(st.newPoemDue, true);
      st.updateSettings((s) => s.newPoemEveryDays = 14);
      expect(st.newPoemDue, false);
    });

    test('import de poèmes connus : étalé, stades selon niveau, score selon solidité', () {
      final n = st.importKnown([
        for (var i = 0; i < 6; i++) ImportItem(fake('F$i', verses: 14), KnownLevel.fragile),
        for (var i = 0; i < 6; i++) ImportItem(fake('M$i', verses: 14), KnownLevel.moyen),
        for (var i = 0; i < 6; i++) ImportItem(fake('B$i', verses: 14), KnownLevel.bien),
      ]);
      expect(n, 18);
      expect(st.poem('F0')!.status, PoemStatus.known);
      expect(st.poem('F0')!.stage, 0);
      expect(st.poem('B0')!.stage, 4);
      final dues = st.active.map((p) => ymd(p.nextDue!)).toList();
      expect(dues.toSet().length, 18); // un poème par jour
      expect(st.dueToday, isEmpty);
      final s = st.score;
      expect(s.known, 18);
      expect(s.verses, 18 * 14);
      expect(s.score, closeTo(6 * 14 * 0.30 + 6 * 14 * 0.60 + 6 * 14 * 0.84, 1e-9));
      // ré-import : sans effet
      expect(st.importKnown([ImportItem(fake('F0'), KnownLevel.bien)]), 0);
    });

    test('les récitations ne se superposent pas : étalement entre poèmes appris le même jour', () {
      for (var i = 0; i < 4; i++) {
        st.addQueued(fake('P$i'));
        st.markLearned('P$i');
      }
      final dues = st.active.map((p) => ymd(p.nextDue!)).toSet();
      expect(dues.length, greaterThanOrEqualTo(2)); // J+1 et J+2 (tolérance)
    });

    test('rappels : liste des poèmes dus, un par jour concerné, à l\'heure réglée', () {
      st.addQueued(fake('Le Lac'));
      st.markLearned('Le Lac');
      final r = st.buildReminders(days: 5);
      expect(r, isNotEmpty);
      expect(r.first.when.hour, 7);
      expect(r.first.when.minute, 30);
      expect(r.first.when.day, 24);
      expect(r.first.body, contains('Le Lac'));
    });

    test('migration au lancement : poèmes enregistrés avec des ſ et & sont nettoyés', () async {
      final dir = Directory.systemTemp.createTempSync('poeme_mig');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = Store(File('${dir.path}/d.json'));
      final old = AppState(catalog: catalog, clock: () => now);
      old.addQueued(ParsedPoem(page: 'M', title: 'Stances', poet: 'Marbeuf', collection: 'Recueil', lines: ['L\u2019amour eſt auſſi grand', 'Pierre & Paul', '', 'Dieu\u00A0!']));
      await store.write(old.toJson());
      final fresh = AppState(catalog: catalog, store: store, clock: () => now);
      await fresh.load();
      final p = fresh.poem('M')!;
      expect(p.lines, ['L\u2019amour est aussi grand', 'Pierre et Paul', '', 'Dieu !']);
      expect(p.title, 'Stances');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final saved = await store.read();
      expect(jsonEncode(saved), isNot(contains('\u017F')));
      fresh.dispose();
    });

    test('sérialisation JSON aller-retour', () {
      st.addQueued(fake('P1'));
      st.markLearned('P1');
      final copy = AppState(catalog: catalog, clock: () => now);
      for (final p in (jsonDecode(jsonEncode(st.toJson()))['poems'] as List)) {
        final e = PoemEntry.fromJson((p as Map).cast<String, dynamic>());
        copy.poems[e.id] = e;
      }
      expect(copy.poem('P1')!.nextDue, st.poem('P1')!.nextDue);
      expect(copy.poem('P1')!.lines, st.poem('P1')!.lines);
    });
  });
}
