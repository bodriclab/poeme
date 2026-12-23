import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/state/app_state.dart';

import 'ui_test.dart' show pumpApp, loadFonts;

void main() {
  setUpAll(loadFonts);

  testWidgets('import : texte d\'introduction clair', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importer des poèmes que je connais déjà'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sur l\'écran suivant, tu indiqueras à quel point tu connais chacun.'), findsOneWidget);
    expect(find.textContaining('Tu pourras aussi changer ce niveau plus tard depuis la fiche du poème.'), findsOneWidget);
    expect(find.textContaining('Tu diras ensuite'), findsNothing);
  });

  testWidgets('fiche d\'un poème déjà connu : changer le niveau recalcule la révision', (tester) async {
    final (st, _) = await pumpApp(tester);
    final p = await st.wiki.fetchPoem('Œuvres (Rimbaud)/Poésies/Le Dormeur du Val');
    st.importKnown([ImportItem(p, KnownLevel.fragile)]);
    await tester.pumpAndSettle();
    final e = st.poems[p.page]!;
    final before = e.nextDue!;
    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(e.title).first);
    await tester.pumpAndSettle();
    expect(find.text('Niveau : fragile'), findsOneWidget);
    expect(find.text('Changer le niveau'), findsOneWidget);
    await tester.tap(find.text('Changer le niveau'));
    await tester.pumpAndSettle();
    expect(find.text('À quel point le connais-tu maintenant ?'), findsOneWidget);
    await tester.tap(find.text('Bien su'));
    await tester.pumpAndSettle();
    expect(e.level, KnownLevel.bien);
    expect(e.stage, Scheduler.stageForLevel(KnownLevel.bien));
    expect(e.nextDue!.isAfter(before), isTrue);
    expect(find.text('Niveau : bien su'), findsOneWidget);
    expect(find.textContaining('Niveau : bien su · prochaine révision'), findsOneWidget);
  });

  testWidgets('fiche d\'un poème appris : pas de « Changer le niveau »', (tester) async {
    final (st, _) = await pumpApp(tester);
    final p = await st.wiki.fetchPoem('Œuvres (Rimbaud)/Poésies/Le Dormeur du Val');
    final e = st.addQueued(p);
    st.markLearned(e.id);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(e.title).first);
    await tester.pumpAndSettle();
    expect(find.text('Changer le niveau'), findsNothing);
  });

}
