import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/ui/add_screen.dart';
import 'package:poeme/ui/poem_screen.dart';
import 'package:poeme/ui/voice_check_screen.dart';
import 'package:poeme/ui/widgets.dart';

import 'admin_social_test.dart' show FakeServer, connect;
import 'ui_test.dart' show pumpApp, loadFonts;

const lac = 'Méditations poétiques (éd. originale 1820)/Le Lac';
const dormeur = 'Œuvres (Rimbaud)/Poésies/Le Dormeur du Val';

void main() {
  setUpAll(loadFonts);

  testWidgets('vérification vocale d\'une récitation : noter directement depuis le résultat', (tester) async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('poeme/voix'),
      (call) async {
        calls.add(call.method);
        if (call.method == 'requestPermission') return true;
        if (call.method == 'stop') {
          return <String, dynamic>{'empty': false, 'correct': 10, 'evaluated': 10, 'guided': 'x', 'free': 'x', 'words': <Object>[], 'extraEnd': <String>[]};
        }
        return null;
      },
    );
    final (st, _) = await pumpApp(tester);
    final p = await st.wiki.fetchPoem(dormeur);
    st.addQueued(p);
    st.markLearned(p.page);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(p.title).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réciter maintenant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vérifier ma récitation à voix haute'));
    await tester.pumpAndSettle();
    expect(find.text('Comment était ta récitation ?'), findsNothing);
    await tester.tap(find.text('Commencer la récitation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminer et vérifier'));
    await tester.pumpAndSettle();
    expect(find.text('Aucune erreur relevée.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Comment était ta récitation ?'), 300, scrollable: find.descendant(of: find.byType(VoiceCheckScreen), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    expect(find.text('Comment était ta récitation ?'), findsOneWidget);
    for (final r in Rating.values) {
      expect(find.text(r.label), findsOneWidget);
    }
    final bien = find.text('Bien');
    await tester.ensureVisible(bien);
    await tester.pumpAndSettle();
    await tester.tap(bien);
    await tester.pumpAndSettle();
    expect(find.byType(VoiceCheckScreen), findsNothing);
    expect(st.poem(p.page)!.reviewCount, 1);
    expect(st.poem(p.page)!.history.last.rating, Rating.bien);
    expect(find.textContaining('Bien — prochaine révision'), findsOneWidget);
  });

  testWidgets('« Me tester » (entraînement) : pas de note sur le résultat', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('poeme/voix'),
      (call) async {
        if (call.method == 'requestPermission') return true;
        if (call.method == 'stop') return <String, dynamic>{'empty': true};
        return null;
      },
    );
    final (st, _) = await pumpApp(tester);
    final p = await st.wiki.fetchPoem(dormeur);
    st.addQueued(p);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(p.title).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Me tester'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commencer la récitation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminer et vérifier'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucun mot'), findsOneWidget);
    expect(find.text('Comment était ta récitation ?'), findsNothing);
  });

  testWidgets('fiche ami : ouvrir un poème, le lire, l\'ajouter à apprendre', (tester) async {
    final srv = FakeServer();
    srv.friendDetail = {
      'pseudo': 'Pierre', 'rank': 2, 'poems_count': 2, 'score': 12.0, 'joined': '2026-12-05T18:30:00Z', 'days_active': 3,
      'recent': [
        {'type': 'learned', 'poem_key': dormeur, 'poem_title': 'Le Dormeur du val', 'poet': 'Rimbaud', 'day': '2026-12-20'},
      ],
      'activity': [],
      'poems_shared': true,
      'poems': [
        {'poem_key': lac, 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'status': 'learned'},
        {'poem_key': dormeur, 'poem_title': 'Le Dormeur du val', 'poet': 'Rimbaud', 'status': 'queued'},
      ],
    };
    final (st, _) = await connect(tester, srv);
    final d = await st.wiki.fetchPoem(dormeur);
    st.addQueued(d);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pierre'));
    await tester.pumpAndSettle();
    expect(find.textContaining('dans ta liste'), findsWidgets);

    await tester.tap(find.text('Le Lac').first);
    await tester.pumpAndSettle();
    expect(find.byType(PoemScreen), findsOneWidget);
    expect(find.text('À apprendre'), findsOneWidget);
    await tester.tap(find.text('À apprendre'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'À apprendre'), findsNothing);
    expect(st.has(lac), isTrue);
    expect(find.widgetWithText(FilledButton, 'À apprendre'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Ses poèmes'), findsOneWidget);

    // Déjà dans la liste : la fiche du poème, sans proposition d'ajout.
    await tester.tap(find.text('Le Dormeur du val').first);
    await tester.pumpAndSettle();
    expect(find.byType(PoemScreen), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'À apprendre'), findsNothing);
    expect(find.text("J'ai appris ce poème"), findsOneWidget);
    expect(st.all.where((e) => e.id == dormeur).length, 1);
  });

  testWidgets('recherche pour ajouter un poème visible sur Mes poèmes et Aujourd\'hui', (tester) async {
    await pumpApp(tester);
    await tester.scrollUntilVisible(find.byType(AddPoemSearchBar), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byType(AddPoemSearchBar), findsOneWidget);
    expect(find.text('Chercher ou choisir un poème'), findsNothing);
    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    expect(find.byType(AddPoemSearchBar), findsOneWidget);
    await tester.tap(find.byType(AddPoemSearchBar));
    await tester.pumpAndSettle();
    expect(find.byType(AddScreen), findsOneWidget);
    expect(find.text('Titre, poète ou recueil…'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Balcon');
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.text('Le Balcon'), findsWidgets);
  });
}
