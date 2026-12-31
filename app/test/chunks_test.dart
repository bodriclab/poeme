import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/chunks.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/models/poem.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/store.dart';
import 'package:poeme/state/app_state.dart';
import 'package:poeme/ui/chunk_screen.dart';
import 'package:poeme/ui/poem_screen.dart';
import 'package:poeme/ui/recite_screen.dart';

import 'ui_test.dart' show pumpApp, loadFonts;

ParsedPoem fixture(String name) {
  final pages = jsonDecode(File('test/fixtures/_pages.json').readAsStringSync()) as Map<String, dynamic>;
  return parsePoemHtml(File('test/fixtures/$name.html').readAsStringSync(), pages[name] as String);
}

List<int> sizes(ParsedPoem p) => [for (final s in splitIntoChunks(p.lines)) chunkVerses(p.lines, s.start, s.end)];

/// Poème synthétique : [stanzas] strophes de [per] vers de [syll] syllabes (mot « la » = 1 syllabe).
List<String> synthetic({required int stanzas, int per = 4, required int syll, int? longWords}) {
  final out = <String>[];
  for (var s = 0; s < stanzas; s++) {
    for (var v = 0; v < per; v++) {
      out.add(longWords != null ? List.filled(longWords, 'liberté').join(' ') : List.filled(syll, 'la').join(' '));
    }
    out.add('');
  }
  return out;
}

Future<void> shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(Platform.environment['POEME_SHOTS'] ?? '${Directory.systemTemp.path}/poeme-chunks-check')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  group('découpage', () {
    test('poèmes courts : un seul morceau, pas de proposition', () {
      for (final n in ['hugo_demain', 'rimbaud_dormeur', 'verlaine_chanson', 'fontaine_cigale', 'ronsard_mignonne2', 'apollinaire_pont']) {
        final p = fixture(n);
        expect(splitIntoChunks(p.lines).length, 1, reason: n);
        expect(canSplitIntoChunks(p.lines), isFalse, reason: n);
      }
    });

    test('alexandrins : morceaux d’environ 15 vers, aux limites de strophes', () {
      expect(sizes(fixture('baudelaire_balcon')), [15, 15]);
      expect(sizes(fixture('hugo_veni')), [16, 16]);
      expect(sizes(fixture('lamartine_lac1820')), [16, 16, 16, 16]);
      final booz = fixture('hugo_booz');
      final s = sizes(booz);
      expect(s.length, 6);
      expect(s.reduce((a, b) => a + b), booz.lines.where(isVerseLine).length);
      for (final n in s) {
        expect(n, inInclusiveRange(11, 19));
      }
      // Aucune coupure au milieu d'une strophe : la ligne précédant chaque début de morceau est vide ou décorative.
      for (final span in splitIntoChunks(booz.lines).skip(1)) {
        final before = booz.lines[span.start - 1];
        expect(before.trim().isEmpty || isDecorativeLine(before), isTrue, reason: 'coupure avant « ${booz.lines[span.start]} »');
      }
    });

    test('vers courts : un peu plus de vers par morceau ; vers très longs : un peu moins', () {
      final octo = synthetic(stanzas: 12, syll: 8);
      final court = synthetic(stanzas: 12, syll: 5);
      final longs = synthetic(stanzas: 12, syll: 0, longWords: 6); // « liberté » ×6 ≈ 18 syllabes
      List<int> sz(List<String> l) => [for (final s in splitIntoChunks(l)) chunkVerses(l, s.start, s.end)];
      expect(estimateSyllables(octo.first), 8);
      expect(verseWeight(octo.first), 1);
      expect(verseWeight(synthetic(stanzas: 1, syll: 12).first), 1);
      final o = sz(octo), c = sz(court), l = sz(longs);
      expect(o, [16, 16, 16]);
      expect(c.first, greaterThan(o.first));
      expect(l.first, lessThan(o.first));
    });

    test('strophe trop longue : coupée en parts équilibrées ; pas de dernier morceau minuscule', () {
      final lines = [for (var i = 0; i < 40; i++) 'la la la la la la la la la la la la', '', 'la la la la la la la la la la la la'];
      final s = [for (final sp in splitIntoChunks(lines)) chunkVerses(lines, sp.start, sp.end)];
      expect(s.length, greaterThanOrEqualTo(2));
      expect(s.reduce((a, b) => a + b), 41);
      expect(s.last, greaterThanOrEqualTo(8));
    });

    test('lignes du morceau sans séparateurs aux bords', () {
      final l = ['a b', '', '*', '', 'c d', ''];
      expect(chunkLines(l, 0, l.length), ['a b', '', '*', '', 'c d']);
      expect(chunkLines(['', '*', 'x y', ''], 0, 4), ['x y']);
    });
  });

  group('AppState', () {
    final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
    late AppState st;
    late DateTime now;
    setUp(() {
      now = DateTime(2026, 12, 23, 9);
      st = AppState(catalog: catalog, clock: () => now);
    });

    test('parcours : morceaux, révisions de morceaux, puis poème entier appris', () {
      final lac = fixture('lamartine_lac1820');
      st.addQueued(lac);
      final p = st.poem(lac.page)!;
      expect(st.canLearnInChunks(p), isTrue);
      expect(st.enableChunks(p.id), isTrue);
      expect(p.inChunks, isTrue);
      expect(p.chunks.length, 4);

      expect(st.markChunkLearned(p.id, 0), isFalse);
      expect(p.status, PoemStatus.queued);
      expect(p.chunks[0].learned, isTrue);
      expect(p.chunks[0].nextDue, DateTime(2026, 12, 24));
      expect(st.score.score, 0); // pas encore appris : le score ne compte que les poèmes
      expect(st.streak, 1);

      now = DateTime(2026, 12, 24, 9);
      expect(st.dueToday.map((e) => e.key), ['${p.id}#0']);
      st.reviewChunk(p.id, 0, Rating.bien);
      expect(p.chunks[0].stage, 1);
      expect(p.chunks[0].nextDue, DateTime(2026, 12, 26));
      expect(p.reviewCount, 0);

      for (var i = 1; i < 3; i++) {
        expect(st.markChunkLearned(p.id, i), isFalse);
      }
      expect(st.markChunkLearned(p.id, 3), isTrue);
      expect(p.status, PoemStatus.learned);
      expect(p.chunks, isEmpty);
      expect(p.learnedOn, DateTime(2026, 12, 24));
      expect(p.nextDue, isNotNull);
      expect(st.score.score, closeTo(p.verses * 0.30, 1e-9));
      expect(st.dueToday.where((e) => e.isChunk), isEmpty);
    });

    test('« J’ai appris le poème entier » pendant les morceaux : morceaux abandonnés', () {
      final lac = fixture('lamartine_lac1820');
      st.addQueued(lac);
      st.enableChunks(lac.page);
      st.markChunkLearned(lac.page, 0);
      st.markLearned(lac.page);
      final p = st.poem(lac.page)!;
      expect(p.status, PoemStatus.learned);
      expect(p.chunks, isEmpty);
    });

    test('revenir au poème entier, retirer, déjà connu', () {
      final lac = fixture('lamartine_lac1820');
      st.addQueued(lac);
      st.enableChunks(lac.page);
      st.disableChunks(lac.page);
      expect(st.poem(lac.page)!.chunks, isEmpty);
      expect(st.poem(lac.page)!.status, PoemStatus.queued);
      st.enableChunks(lac.page);
      st.markKnown(lac.page, KnownLevel.moyen);
      expect(st.poem(lac.page)!.chunks, isEmpty);
    });

    test('poème court : découpage refusé', () {
      final d = fixture('hugo_demain');
      st.addQueued(d);
      expect(st.enableChunks(d.page), isFalse);
    });

    test('persistance et migration : aller-retour JSON, anciennes données sans morceaux', () async {
      final dir = Directory.systemTemp.createTempSync('poeme_chunks');
      final store = Store(File('${dir.path}/d.json'));
      final lac = fixture('lamartine_lac1820');
      st.store == null;
      final st2 = AppState(catalog: catalog, clock: () => now, store: store);
      st2.addQueued(lac);
      st2.enableChunks(lac.page);
      st2.markChunkLearned(lac.page, 1);
      await st2.saveNow();
      final st3 = AppState(catalog: catalog, clock: () => now, store: store);
      await st3.load();
      final p = st3.poem(lac.page)!;
      expect(p.chunks.length, 4);
      expect(p.chunks[1].learned, isTrue);
      expect(p.chunks[0].learned, isFalse);

      // Données d'avant la 0.6.0 : aucun champ « chunks ».
      final old = p.toJson()..remove('chunks');
      final e = PoemEntry.fromJson(old);
      expect(e.chunks, isEmpty);
      expect(e.inChunks, isFalse);
      // Morceaux incohérents avec le texte : ignorés.
      final bad = p.toJson()..['chunks'] = [{'start': 0, 'end': 99999}, {'start': 0, 'end': 2}];
      expect(PoemEntry.fromJson(bad).chunks, isEmpty);
      dir.deleteSync(recursive: true);
    });

    test('rappels : les morceaux à réciter sont annoncés', () {
      final lac = fixture('lamartine_lac1820');
      st.addQueued(lac);
      st.enableChunks(lac.page);
      st.markChunkLearned(lac.page, 0);
      st.updateSettings((s) => s..reminderHour = 7..reminderMinute = 30);
      final r = st.buildReminders();
      expect(r.any((x) => x.body.contains('morceau 1/4')), isTrue, reason: r.map((x) => x.body).join(' | '));
    });
  });

  group('écrans', () {
    setUpAll(loadFonts);
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'),
        (call) async => <String, dynamic>{'appName': 'Poème', 'packageName': 'fr.bodriclab.poeme', 'version': '0.5.0', 'buildNumber': '13'},
      );
    });

    testWidgets('fiche : proposer les morceaux, les activer, apprendre chaque morceau', (tester) async {
      final (st, _) = await pumpApp(tester);
      final booz = fixture('hugo_booz');
      st.addQueued(booz);
      await tester.pumpAndSettle();
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute(builder: (_) => PoemScreen(id: booz.page)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Apprendre par morceaux'), 200);
      await tester.pumpAndSettle();
      expect(find.text('Apprendre en 6 morceaux'), findsOneWidget);
      await shot(tester, 'widget_fiche_proposition');
      await tester.tap(find.text('Apprendre en 6 morceaux'));
      await tester.pumpAndSettle();
      expect(st.poem(booz.page)!.chunks.length, 6);
      expect(find.text('Apprentissage par morceaux'), findsOneWidget);
      expect(find.text('Apprentissage par morceaux'), findsOneWidget);
      expect(find.text('0/6'), findsOneWidget);
      expect(find.text("J'ai appris le poème entier"), findsOneWidget);
      await shot(tester, 'widget_fiche_morceaux');

      await tester.tap(find.textContaining('Morceau 1 ·').first);
      await tester.pumpAndSettle();
      expect(find.byType(ChunkScreen), findsOneWidget);
      expect(find.text('Me tester'), findsOneWidget);
      await shot(tester, 'widget_morceau');
      await tester.tap(find.text("J'ai appris ce morceau"));
      await tester.pumpAndSettle();
      expect(st.poem(booz.page)!.chunks[0].learned, isTrue);
      expect(find.text('Réciter ce morceau'), findsOneWidget);

      await tester.tap(find.text('Réciter ce morceau'));
      await tester.pumpAndSettle();
      expect(find.byType(ReciteScreen), findsOneWidget);
      expect(find.text('Récitation · morceau 1/6'), findsOneWidget);
      await shot(tester, 'widget_recitation_morceau');
      await tester.tap(find.text('Voir le texte'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Bien'), 200);
      await tester.tap(find.text('Bien'));
      await tester.pumpAndSettle();
      expect(st.poem(booz.page)!.chunks[0].reviewCount, 1);

      for (var i = 1; i < 6; i++) {
        st.markChunkLearned(booz.page, i);
      }
      await tester.pumpAndSettle();
      expect(st.poem(booz.page)!.status, PoemStatus.learned);
      expect(find.text('Réciter maintenant'), findsOneWidget);
    });

    testWidgets('poème court : pas de proposition de morceaux', (tester) async {
      final (st, _) = await pumpApp(tester);
      final d = fixture('hugo_demain');
      st.addQueued(d);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute(builder: (_) => PoemScreen(id: d.page)));
      await tester.pumpAndSettle();
      expect(find.text('Apprendre par morceaux'), findsNothing);
    });

    testWidgets('accueil : un morceau à réciter apparaît dans « À réciter aujourd’hui »', (tester) async {
      final (st, _) = await pumpApp(tester);
      final lac = fixture('lamartine_lac1820');
      st.addQueued(lac);
      st.enableChunks(lac.page);
      st.markChunkLearned(lac.page, 0);
      // avance d'un jour : la révision du morceau est due
      await tester.pumpAndSettle();
      expect(find.textContaining('par morceaux : 1/4 appris'), findsOneWidget);
      expect(find.text('Continuer les morceaux'), findsOneWidget);
      await shot(tester, 'widget_accueil_morceaux');
      await tester.tap(find.text('Continuer les morceaux'));
      await tester.pumpAndSettle();
      expect(find.byType(PoemScreen), findsOneWidget);
      expect(st.poem(lac.page)!.status, PoemStatus.queued);
    });
  });
}
