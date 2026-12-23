import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:poeme/main.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/services/social.dart';
import 'package:poeme/services/store.dart';
import 'package:poeme/services/notifications.dart';
import 'package:poeme/services/wikisource.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/spelling.dart';
import 'package:poeme/ui/widgets.dart';
import 'package:poeme/ui/poem_screen.dart';
import 'package:poeme/ui/settings_screen.dart';
import 'package:poeme/models/poem.dart';
import 'package:poeme/state/app_state.dart';
import 'package:provider/provider.dart';

class FakeNotifier extends NotificationService {
  int permissionCalls = 0;
  int scheduleCalls = 0;
  int lastCount = 0;
  @override
  Future<bool> requestPermission() async {
    permissionCalls++;
    return true;
  }

  @override
  Future<bool> enabled() async => true;
  @override
  Future<void> cancelAll() async {}
  @override
  Future<int> scheduleAll(List<Reminder> reminders) async {
    scheduleCalls++;
    lastCount = reminders.length;
    return reminders.length;
  }
  @override
  Future<void> showNow(String title, String body) async {}
}

/// Faux Wikisource : sert les vraies pages enregistrées dans test/fixtures.
http.Client fakeWikisource({bool fail = false}) {
  final names = (jsonDecode(File('test/fixtures/_pages.json').readAsStringSync()) as Map<String, dynamic>).cast<String, String>();
  final byPage = {for (final e in names.entries) e.value: e.key};
  return MockClient((req) async {
    if (fail) throw const SocketException('hors ligne');
    final q = req.url.queryParameters;
    Map<String, dynamic> body;
    if (q['list'] == 'search') {
      final term = q['srsearch']!.toLowerCase();
      body = {
        'query': {
          'search': [
            for (final p in byPage.keys)
              if (p.toLowerCase().contains(term) || byPage[p]!.contains(term)) {'title': p, 'snippet': 'extrait'}
          ]
        }
      };
    } else if (q['action'] == 'parse') {
      final n = byPage[q['page']];
      if (n == null) {
        body = {'error': {'code': 'missingtitle'}};
      } else {
        body = {'parse': {'title': q['page'], 'text': File('test/fixtures/$n.html').readAsStringSync()}};
      }
    } else {
      body = {};
    }
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
  });
}

Future<(AppState, FakeNotifier)> pumpApp(WidgetTester tester, {bool onboarded = true, bool offline = false}) async {
  tester.view.physicalSize = const Size(1080, 2280);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  final notifier = FakeNotifier();
  final st = AppState(catalog: catalog, notifier: notifier, wiki: WikisourceClient(client: fakeWikisource(fail: offline)), clock: () => DateTime(2026, 12, 23, 9));
  st.settings.onboarded = onboarded;
  st.settings.maxGrade = 0; // comme après load() d'un nouvel utilisateur
  st.loaded = true;
  await tester.pumpWidget(ChangeNotifierProvider.value(value: st, child: const PoemeApp()));
  await tester.pumpAndSettle();
  return (st, notifier);
}

Future<void> settle(WidgetTester tester, [int ms = 700]) async {
  await tester.pump(Duration(milliseconds: ms));
  await tester.pumpAndSettle();
}

Future<void> loadFonts() async {
  final loader = FontLoader('CrimsonText');
  for (final n in ['Regular', 'Italic', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/CrimsonText-$n.ttf').readAsBytesSync())));
  }
  await loader.load();
}


/// Capture l'écran dans test/goldens/nom.png (vérification visuelle, sans comparaison stricte :
/// les suggestions du bas de l'accueil sont tirées au hasard).
Future<void> saveShot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('test/goldens').createSync(recursive: true);
    File('test/goldens/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// Ouvre l'écran d'import depuis les Réglages (indépendant des suggestions et du défilement de l'onglet Ajouter).
Future<void> openImport(WidgetTester tester) async {
  await tester.tap(find.text('Réglages').last);
  await tester.pumpAndSettle();
  final btn = find.text('Ajouter des poèmes que je connais déjà');
  final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
  for (var i = 0; i < 12 && btn.evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

void uiTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pump(const Duration(seconds: 1)); // laisse passer la sauvegarde différée
  });
}

void main() {
  setUpAll(loadFonts);
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'),
        (call) async => <String, dynamic>{'appName': 'Poème', 'packageName': 'fr.bodriclab.poeme', 'version': '0.2.1', 'buildNumber': '6'});
  });
  uiTest('accueil : barre de navigation visible avec les 5 onglets, aucune erreur', (tester) async {
    await pumpApp(tester);
    for (final l in ["Aujourd'hui", 'Poèmes', 'Ajouter', 'Amis', 'Réglages']) {
      expect(find.text(l), findsWidgets, reason: l);
    }
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('gemmes'), findsOneWidget);
    expect(find.text('Apprenti'), findsWidgets);
    expect(find.textContaining('Erreur d'), findsNothing);
  });

  uiTest('accueil : icône réglages ouvre les réglages avec le champ serveur', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Réglages et serveur'));
    await tester.pumpAndSettle();
    expect(find.text('Adresse du serveur'), findsOneWidget);
    expect(find.text('Tester la connexion'), findsOneWidget);
  });

  uiTest('onboarding : 4 étapes, sélecteur d\'heure, notifications, import, serveur', (tester) async {
    final (st, notifier) = await pumpApp(tester, onboarded: false);
    expect(find.text('Poème'), findsWidgets);
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(find.text('Ton rythme'), findsOneWidget);

    // sélecteur d'heure
    await tester.tap(find.text('Rappel du matin'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('07:30'), findsOneWidget);

    // notifications
    await tester.tap(find.text('Autoriser les notifications'));
    await tester.pumpAndSettle();
    expect(notifier.permissionCalls, 1);
    expect(find.text('Notifications activées ✓'), findsOneWidget);

    // curseur
    await tester.drag(find.byType(Slider), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(st.settings.newPoemEveryDays, isNot(7));

    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(find.text('Tes poèmes déjà connus'), findsOneWidget);
    expect(find.text('Passer'), findsOneWidget);
    await tester.tap(find.text('Passer'));
    await tester.pumpAndSettle();

    // serveur (facultatif)
    expect(find.text('Entre amis (facultatif)'), findsOneWidget);
    expect(find.text('Adresse du serveur'), findsOneWidget);
    expect(find.text('Tester la connexion'), findsOneWidget);
    await tester.tap(find.text('Plus tard, commencer'));
    await tester.pumpAndSettle();
    expect(st.settings.onboarded, isTrue);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  uiTest('import des poèmes connus : recherche, sélection multiple, niveaux, validation', (tester) async {
    final (st, _) = await pumpApp(tester);
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await openImport(tester);
    expect(find.text('Coche des poèmes pour continuer'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Dormeur');
    await settle(tester);
    expect(find.text('Le Dormeur du val'), findsWidgets);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Balcon');
    await settle(tester);
    expect(find.text('Le Balcon'), findsWidgets);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Continuer avec 2 poèmes'), findsOneWidget);
    await tester.tap(find.text('Continuer avec 2 poèmes'));
    await tester.pumpAndSettle();

    expect(find.text('À quel point les connais-tu ?'), findsOneWidget);
    await tester.tap(find.text('Fragile').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importer 2 poèmes'));
    await tester.pumpAndSettle();
    expect(st.all.length, 2);
    expect(find.textContaining('poèmes ajoutés'), findsOneWidget);
  });

  uiTest('recherche hors ligne : message lisible, pas de zone grise', (tester) async {
    await pumpApp(tester, offline: true);
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzzxqv');
    await settle(tester, 700);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.textContaining('injoignable'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
  });

  uiTest('ajout rapide d\'un poème depuis la recherche', (tester) async {
    final (st, _) = await pumpApp(tester);
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dormeur');
    await settle(tester);
    await tester.tap(find.byTooltip('Ajouter à apprendre').first);
    await tester.pumpAndSettle();
    expect(st.all.length, 1);
  });

  uiTest('amis et réglages : formulaire serveur, test sans serveur = message d\'erreur', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    expect(find.text('Apprends avec tes amis'), findsOneWidget);
    expect(find.text('http://100.69.195.23:8000'), findsOneWidget);
    expect(find.text('123'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Adresse du serveur'), '');
    await tester.tap(find.text('Tester la connexion'));
    await tester.pumpAndSettle();
    expect(find.textContaining('adresse du serveur'), findsOneWidget);
    await tester.tap(find.text('Rejoindre'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Renseigne l'adresse"), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Adresse du serveur'), 'http://192.168.1.9:8000');
    await tester.enterText(find.widgetWithText(TextField, 'Ton pseudo'), 'Cédric');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Réglages'));
    await tester.pumpAndSettle();
    // la saisie faite dans Amis se retrouve dans Réglages (champs partagés)
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('http://192.168.1.9:8000'), findsWidgets);
    expect(find.text('Cédric'), findsWidgets);
    await tester.drag(find.byType(ListView).last, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.text('Rappel quotidien'), findsOneWidget);
    await tester.tap(find.text('Heure du rappel'));
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sombre'));
    await tester.pumpAndSettle();
    expect(find.text('Rappel quotidien'), findsOneWidget);
  });

  uiTest('poèmes, calendrier : écrans vides sans erreur', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Aujourd'hui"));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Calendrier'));
    await tester.pumpAndSettle();
    expect(find.text('Calendrier des révisions'), findsOneWidget);
  });

  uiTest('adresse du serveur : défauts partout, saisie partagée et conservée après redémarrage', (tester) async {
    final (st, _) = await pumpApp(tester, onboarded: false);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text(i == 2 ? 'Passer' : 'Suivant'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Entre amis (facultatif)'), findsOneWidget);
    expect(find.text('http://100.69.195.23:8000'), findsOneWidget);
    expect(find.text('123'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Adresse du serveur'), 'http://10.0.0.5:9000');
    await tester.enterText(find.widgetWithText(TextField, 'Ton pseudo'), 'Léa');
    await tester.pump(const Duration(seconds: 1));
    expect(st.settings.draftUrl, 'http://10.0.0.5:9000');
    expect(st.settings.draftPseudo, 'Léa');

    // persistance : on écrit, puis un nouvel AppState relit le fichier (E/S réelles => runAsync)
    final dir = Directory.systemTemp.createTempSync('poeme_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = Store(File('${dir.path}/d.json'));
    await tester.runAsync(() async {
      final a = AppState(catalog: st.catalog, store: store);
      a.connectUrl.text = 'http://10.0.0.5:9000';
      a.connectPseudo.text = 'Léa';
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final b = AppState(catalog: st.catalog, store: store);
      await b.load();
      expect(b.connectUrl.text, 'http://10.0.0.5:9000');
      expect(b.connectPseudo.text, 'Léa');
      expect(b.connectCode.text, '123');
      final fresh = AppState(catalog: st.catalog, store: Store(File('${dir.path}/none.json')));
      await fresh.load();
      expect(fresh.connectUrl.text, kDefaultServerUrl);
      expect(fresh.connectCode.text, kDefaultInviteCode);
      a.dispose();
      b.dispose();
      fresh.dispose();
    });
  });

  uiTest('poème « à apprendre » : bouton visible, puis révisions aussitôt partout', (tester) async {
    final (st, notifier) = await pumpApp(tester);
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dormeur');
    await settle(tester);
    await tester.tap(find.byTooltip('Ajouter à apprendre').first);
    await tester.pumpAndSettle();
    expect(st.queued.length, 1);

    await tester.tap(find.text("Aujourd'hui"));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text("J'ai appris ce poème"), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text("J'ai appris ce poème"), findsOneWidget);
    expect(find.textContaining('à apprendre (comptés'), findsOneWidget);

    await tester.scrollUntilVisible(find.byTooltip('Calendrier'), -300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Calendrier'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Marque le poème comme appris'), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    final before = notifier.scheduleCalls;
    await tester.scrollUntilVisible(find.text("J'ai appris ce poème"), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text("J'ai appris ce poème"));
    await tester.pumpAndSettle();
    expect(st.queued, isEmpty);
    expect(st.upcoming.length, 1);
    expect(notifier.scheduleCalls, greaterThan(before));
    expect(find.textContaining('Première révision demain'), findsOneWidget);

    await tester.tap(find.text('Poèmes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rimbaud'), findsWidgets);

    await tester.tap(find.text("Aujourd'hui"));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byTooltip('Calendrier'), -400, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Calendrier'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('24'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dormeur'), findsOneWidget);
  });

  uiTest('import de poèmes connus : Aujourd\'hui et rappels mis à jour tout de suite', (tester) async {
    final (st, notifier) = await pumpApp(tester);
    final before = notifier.scheduleCalls;
    final p = await st.wiki.fetchPoem('Œuvres (Rimbaud)/Poésies/Le Dormeur du Val');
    st.importKnown([ImportItem(p, KnownLevel.fragile)]);
    await tester.pumpAndSettle();
    expect(st.all.length, 1);
    expect(notifier.scheduleCalls, greaterThan(before));
    expect(find.text('1 poème'), findsOneWidget);
    expect(st.upcoming.length, 1);
  });

  uiTest('gemmes et grades : carte d\'accueil, annonce au passage de grade, écran Mes grades', (tester) async {
    final (st, _) = await pumpApp(tester);
    expect(find.text('gemmes'), findsOneWidget);
    expect(find.text('10 gemmes avant « Récitant »'), findsOneWidget);
    final dormeur = await st.wiki.fetchPoem('Œuvres (Rimbaud)/Poésies/Le Dormeur du Val');
    st.addQueued(dormeur);
    st.markLearned(dormeur.page); // 14 vers x 0,30 = 4 gemmes
    await tester.pumpAndSettle();
    expect(st.gems, 4);
    expect(find.text('Nouveau grade'), findsNothing);
    st.importKnown([ImportItem(await st.wiki.fetchPoem('Les Fleurs du mal (1868)/Le Balcon'), KnownLevel.bien)]); // + 30 x 0,84
    await tester.pumpAndSettle();
    expect(st.gems, 29);
    expect(find.text('Nouveau grade'), findsOneWidget);
    expect(find.text('Tu deviens Récitant'), findsOneWidget);
    await tester.tap(find.text('Merci'));
    await tester.pumpAndSettle();
    expect(find.text('Nouveau grade'), findsNothing);
    await tester.tap(find.text('gemmes'));
    await tester.pumpAndSettle();
    expect(find.text('Mes grades'), findsOneWidget);
    expect(find.text('11 gemmes avant « Lettré »'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Légende'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Légende'), findsOneWidget);
  });

  uiTest('amis : classement avec gemmes et grades, fiche détaillée, ancien serveur sans détails', (tester) async {
    final (st, _) = await pumpApp(tester);
    final leaderboard = [
      {'pseudo': 'Alice', 'rank': 1, 'poems_count': 4, 'known_count': 1, 'verses': 120, 'words': 900, 'score': 120.4, 'gems': 120,
       'grade': 'Rhapsode', 'streak': 5, 'reviews_week': 6, 'recent': [{'type': 'learned', 'poem_key': 'k', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'day': '2026-12-20'}]},
      {'pseudo': 'Moi', 'rank': 2, 'poems_count': 1, 'score': 42.0, 'streak': 1, 'reviews_week': 0}, // sans gemmes : serveur 0.1.x
    ];
    var detailCalls = 0;
    final client = MockClient((req) async {
      Object body;
      switch (req.url.path) {
        case '/api/leaderboard':
          body = leaderboard;
        case '/api/feed' || '/api/challenges':
          body = [];
        case '/api/me':
          body = {'pseudo': 'Moi', 'invite_code': '123'};
        case '/api/friends/Alice':
          detailCalls++;
          body = {...leaderboard[0], 'joined': '2026-12-01T10:00:00Z', 'days_active': 12,
            'recent': [{'type': 'learned', 'poem_key': 'k', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'day': '2026-12-20'}, {'type': 'known', 'poem_key': 'j', 'poem_title': 'Le Cor', 'poet': 'Vigny', 'day': '2026-12-18'}],
            'activity': [{'type': 'review', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'rating': 'bien', 'day': '2026-12-21'}]};
        default:
          return http.Response(jsonEncode({'detail': 'Introuvable'}), 404, headers: {'content-type': 'application/json'});
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
    });
    st.settings
      ..serverUrl = 'http://x'
      ..token = 't'
      ..pseudo = 'Moi';
    st.social = SocialClient(baseUrl: 'http://x', token: 't', client: client);
    st.refresh();
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    expect(find.text('Rhapsode'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('Lettré'), findsOneWidget); // 42 gemmes calculées depuis le score (serveur ancien)
    expect(find.textContaining('Dernier : « Le Lac »'), findsOneWidget);

    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    expect(detailCalls, 1);
    expect(find.text('Rhapsode'), findsWidgets);
    expect(find.text('Derniers poèmes appris'), findsOneWidget);
    expect(find.text('Le Cor'), findsOneWidget);
    expect(find.textContaining('12 jours d'), findsOneWidget);
    expect(find.text('Activité récente'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // ancien serveur : pas de fiche détaillée (404) => la fiche reste affichée avec les infos du classement
    await tester.tap(find.text('Moi (toi)'));
    await tester.pumpAndSettle();
    expect(find.text('Lettré'), findsWidgets);
    expect(find.textContaining('serveur trop ancien'), findsOneWidget);
  });

  uiTest('erreur d\'affichage lisible', (tester) async {
    final w = readableError(FlutterErrorDetails(exception: 'boum'));
    await tester.pumpWidget(MaterialApp(home: w));
    expect(find.textContaining('boum'), findsOneWidget);
  });

  uiTest('accueil : bouton « J’ai appris ce poème » dans la carte du poème, capture', (tester) async {
    final (st, _) = await pumpApp(tester);
    ParsedPoem mk(String page, String title, String poet, String coll, int verses) =>
        ParsedPoem(page: page, title: title, poet: poet, collection: coll, lines: [for (var i = 0; i < verses; i++) 'vers $i']);
    st.addQueued(mk('p1', 'Les Djinns', 'Victor Hugo', 'Les Orientales', 126));
    st.addQueued(mk('p2', 'Le Héron', 'Jean de La Fontaine', 'Fables', 34));
    st.addQueued(mk('p3', 'Un amas confus de maisons', 'Charles Asselineau', 'Le Livre des sonnets', 14));
    await tester.pumpAndSettle();
    final cards = find.byType(QueuedPoemCard, skipOffstage: false);
    expect(cards, findsNWidgets(3));
    // chaque bouton est à l'intérieur de la carte de SON poème
    for (var i = 0; i < 3; i++) {
      final card = tester.getRect(cards.at(i));
      final btn = tester.getRect(find.descendant(of: cards.at(i), matching: find.byType(LearnedButton, skipOffstage: false)));
      expect(btn.top >= card.top && btn.bottom <= card.bottom, isTrue, reason: 'bouton $i dans sa carte');
      expect(btn.left >= card.left && btn.right <= card.right, isTrue);
      // le titre du poème est au-dessus du bouton, dans la même carte
      final title = tester.getRect(find.descendant(of: cards.at(i), matching: find.byType(Text, skipOffstage: false)).first);
      expect(title.bottom <= btn.top, isTrue);
      if (i < 2) {
        final next = tester.getRect(cards.at(i + 1));
        // espace net entre le bas de la carte et la carte suivante
        expect(next.top - card.bottom >= 10, isTrue, reason: 'espace entre cartes');
      }
    }
    await saveShot(tester, 'accueil_a_apprendre');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -420));
    await tester.pumpAndSettle();
    await saveShot(tester, 'accueil_a_apprendre_suite');
  });

  uiTest('calendrier : bouton « J’ai appris » dans la carte du poème', (tester) async {
    final (st, _) = await pumpApp(tester);
    ParsedPoem mk(String page, String title) => ParsedPoem(page: page, title: title, poet: 'Victor Hugo', collection: 'X', lines: ['a', 'b']);
    st.addQueued(mk('p1', 'Les Djinns'));
    st.addQueued(mk('p2', 'Le Héron'));
    await tester.pumpAndSettle();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'), (call) async => <String, dynamic>{'appName': 'Poème', 'packageName': 'fr.bodriclab.poeme', 'version': '0.2.1', 'buildNumber': '6'});
    await tester.tap(find.byTooltip('Calendrier'));
    await tester.pumpAndSettle();
    final cards = find.byType(QueuedPoemCard);
    await tester.scrollUntilVisible(cards.last, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(cards, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final card = tester.getRect(cards.at(i));
      final btn = tester.getRect(find.descendant(of: cards.at(i), matching: find.byType(LearnedButton, skipOffstage: false)));
      expect(btn.bottom <= card.bottom && btn.top >= card.top, isTrue);
    }
    await saveShot(tester, 'calendrier_a_apprendre');
    // le bouton marque bien le bon poème
    await tester.tap(find.descendant(of: cards.at(1), matching: find.byType(LearnedButton, skipOffstage: false)));
    await tester.pumpAndSettle();
    expect(st.poem('p2')!.status, PoemStatus.learned);
    expect(st.poem('p1')!.status, PoemStatus.queued);
  });

  uiTest('fiche poème : orthographe moderne, voir l’orthographe d’origine, réglage', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'), (call) async => <String, dynamic>{'appName': 'Poème', 'packageName': 'fr.bodriclab.poeme', 'version': '0.2.1', 'buildNumber': '6'});
    final (st, _) = await pumpApp(tester);
    await tester.runAsync(() async {
      final gz = File('assets/lexicon/fr_words.txt.gz').readAsBytesSync();
      setLexicon(utf8.decode(gzip.decode(gz)).split('\n'));
    });
    final p = parsePoemHtml(File('test/fixtures/marbeuf_mer.html').readAsStringSync(),
        'Recueil des vers de Pierre de Marbeuf (A. Héron)/« Et la mer et l’amour ont l’amer pour partage »');
    st.addQueued(p);
    await tester.pumpAndSettle();
    final nav = Navigator.of(tester.element(find.byType(NavigationBar)));
    nav.push(MaterialPageRoute(builder: (_) => PoemScreen(id: p.page)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Celui qui craint les eaux'), findsOneWidget);
    expect(find.textContaining('Celuy'), findsNothing);
    await tester.scrollUntilVisible(find.text('Voir l’orthographe d’origine'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await saveShot(tester, 'fiche_marbeuf_moderne');
    await tester.tap(find.text('Voir l’orthographe d’origine'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Celuy qui craint les eaux'), findsOneWidget);
    expect(find.text('Voir l’orthographe moderne'), findsOneWidget);
    await tester.tap(find.text('Voir l’orthographe moderne'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Celui qui craint les eaux'), findsOneWidget);
    // réglage désactivé : original
    st.updateSettings((x) => x.modernSpelling = false);
    await tester.pumpAndSettle();
    expect(find.textContaining('Celuy qui craint les eaux'), findsOneWidget);
    expect(find.text('Voir l’orthographe d’origine'), findsNothing);
  });
}
