import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/social.dart';
import 'package:poeme/state/app_state.dart';
import 'package:poeme/ui/settings_screen.dart';

import 'ui_test.dart' show pumpApp, saveShot, loadFonts;

http.Response jr(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// Faux serveur d'amis v0.3.
class FakeServer {
  bool admin = true;
  bool oldServer = false; // pas de champ is_admin, pas d'endpoints admin
  bool offline = false;
  bool forbid = false;
  final deleted = <String>[];
  final suggested = <Map<String, dynamic>>[];
  final answered = <String>[];
  List<Map<String, dynamic>> users = [
    {'pseudo': 'Cédric', 'created_at': '2026-12-01T10:00:00Z', 'last_activity': '2026-12-23T07:00:00Z', 'poems_count': 5, 'score': 80.0, 'is_admin': true},
    {'pseudo': 'Pierre', 'created_at': '2026-12-05T18:30:00Z', 'last_activity': '2026-12-10T12:00:00Z', 'poems_count': 2, 'score': 12.0, 'is_admin': false},
    {'pseudo': 'Pierre2', 'created_at': '2026-12-12T18:30:00Z', 'last_activity': null, 'poems_count': 0, 'score': 0.0, 'is_admin': false},
  ];
  List<Map<String, dynamic>> received = [];
  List<Map<String, dynamic>> friendsPoems = [];
  Map<String, dynamic>? friendDetail;

  http.Client get client => MockClient((req) async {
        if (offline) throw const SocketException('hors ligne');
        final p = req.url.path;
        if (oldServer && (p.startsWith('/api/admin') || p == '/api/poems/friends' || p.startsWith('/api/poem-suggestions'))) {
          return jr({'detail': 'Not Found'}, 404);
        }
        if (p == '/api/me') return jr({'pseudo': 'Cédric', 'invite_code': 'x', if (!oldServer) 'is_admin': admin});
        if (p == '/api/sync') return jr({'ok': true});
        if (p == '/api/admin/users' && req.method == 'GET') {
          if (forbid) return jr({'detail': "Réservé à l'administrateur"}, 403);
          return jr(users);
        }
        if (p.startsWith('/api/admin/users/') && req.method == 'DELETE') {
          final name = Uri.decodeComponent(p.substring('/api/admin/users/'.length));
          deleted.add(name);
          users = users.where((u) => u['pseudo'] != name).toList();
          return jr({'ok': true});
        }
        if (p == '/api/leaderboard') {
          return jr([
            {'pseudo': 'Cédric', 'rank': 1, 'poems_count': 5, 'score': 80.0},
            {'pseudo': 'Pierre', 'rank': 2, 'poems_count': 2, 'score': 12.0},
          ]);
        }
        if (p == '/api/feed' || p == '/api/challenges') return jr([]);
        if (p == '/api/poems/friends') return jr(friendsPoems);
        if (p == '/api/poem-suggestions' && req.method == 'GET') return jr({'received': received, 'sent': []});
        if (p == '/api/poem-suggestions' && req.method == 'POST') {
          suggested.add(jsonDecode(req.body) as Map<String, dynamic>);
          return jr({'id': 1, 'from': 'Cédric', 'to': 'Pierre', 'poem_key': 'k', 'poem_title': 't', 'status': 'pending', 'duplicate': false});
        }
        if (p.startsWith('/api/poem-suggestions/')) {
          answered.add(p);
          return jr({'id': 1, 'status': 'accepted'});
        }
        if (p.startsWith('/api/friends/')) {
          if (friendDetail == null) return jr({'detail': 'Introuvable'}, 404);
          return jr(friendDetail!);
        }
        return jr({'detail': 'Introuvable'}, 404);
      });
}

Future<(AppState, FakeServer)> connect(WidgetTester tester, FakeServer srv, {String pseudo = 'Cédric'}) async {
  final (st, _) = await pumpApp(tester);
  st.settings
    ..serverUrl = 'http://x'
    ..token = 't'
    ..pseudo = pseudo;
  st.social = SocialClient(baseUrl: 'http://x', token: 't', client: srv.client);
  st.refresh();
  await tester.pumpAndSettle();
  return (st, srv);
}

Future<void> scrollToAdmin(WidgetTester tester) async {
  final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
  for (var i = 0; i < 12 && find.text('Administration').evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  if (find.text('Administration').evaluate().isNotEmpty) await tester.ensureVisible(find.text('Administration').last);
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Réglages et serveur'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'),
        (call) async => <String, dynamic>{'appName': 'Poème', 'packageName': 'fr.bodriclab.poeme', 'version': '0.3.0', 'buildNumber': '7'});
  });
  testWidgets('réglages : entrée Administration visible seulement pour un admin', (tester) async {
    final srv = FakeServer();
    final (st, _) = await connect(tester, srv);
    await st.refreshSocialExtras();
    await openSettings(tester);
    await scrollToAdmin(tester);
    expect(find.text('Administration'), findsWidgets);
  });

  testWidgets('réglages : pas d\'entrée Administration pour un non-admin', (tester) async {
    final srv = FakeServer()..admin = false;
    final (st, _) = await connect(tester, srv, pseudo: 'Pierre');
    await st.refreshSocialExtras();
    expect(st.isAdmin, false);
    await openSettings(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Administration'), findsNothing);
  });

  testWidgets('réglages : serveur ancien sans is_admin => rien', (tester) async {
    final srv = FakeServer()..oldServer = true;
    final (st, _) = await connect(tester, srv);
    await st.refreshSocialExtras();
    expect(st.isAdmin, isNull);
    await openSettings(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Administration'), findsNothing);
  });

  testWidgets('administration : liste, confirmation, suppression, pas de suppression de l\'admin, capture', (tester) async {
    final srv = FakeServer();
    final (st, _) = await connect(tester, srv);
    await st.refreshSocialExtras();
    await openSettings(tester);
    await scrollToAdmin(tester);
    await tester.tap(find.text('Administration').last);
    await tester.pumpAndSettle();
    expect(find.text('Pierre'), findsOneWidget);
    expect(find.text('Pierre2'), findsOneWidget);
    expect(find.textContaining('Créé le'), findsNWidgets(3));
    expect(find.textContaining('Dernière activité : aucune'), findsOneWidget);
    expect(find.byTooltip('Supprimer Cédric'), findsNothing);
    expect(find.byTooltip('Supprimer Pierre'), findsOneWidget);
    await saveShot(tester, 'admin');
    // copie de confort vers le dossier de captures local (absent en CI)
    if (Directory('/workspace/poeme-captures').existsSync()) {
      File('test/goldens/admin.png').copySync('/workspace/poeme-captures/admin.png');
    }

    // annuler
    await tester.tap(find.byTooltip('Supprimer Pierre'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer le compte Pierre ?'), findsOneWidget);
    expect(find.text('Ses données sur le serveur seront effacées.'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(srv.deleted, isEmpty);

    // confirmer
    await tester.tap(find.byTooltip('Supprimer Pierre'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(srv.deleted, ['Pierre']);
    expect(find.text('Pierre'), findsNothing);
  });

  testWidgets('administration : serveur injoignable et 403', (tester) async {
    final srv = FakeServer()..offline = true;
    final (st, _) = await connect(tester, srv);
    st.isAdmin = true;
    await tester.pumpAndSettle();
    await openSettings(tester);
    await scrollToAdmin(tester);
    await tester.tap(find.text('Administration').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('injoignable'), findsOneWidget);
    srv.offline = false;
    srv.forbid = true;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Accès refusé'), findsOneWidget);
  });

  testWidgets('fiche ami : liste des poèmes avec statut', (tester) async {
    final srv = FakeServer();
    srv.friendDetail = {
      'pseudo': 'Pierre', 'rank': 2, 'poems_count': 2, 'score': 12.0, 'joined': '2026-12-05T18:30:00Z', 'days_active': 3,
      'recent': [], 'activity': [],
      'poems_shared': true,
      'poems': [
        {'poem_key': 'a', 'poem_title': 'Les Djinns', 'poet': 'Hugo', 'status': 'queued'},
        {'poem_key': 'b', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'status': 'learned'},
        {'poem_key': 'c', 'poem_title': 'Le Cor', 'poet': 'Vigny', 'status': 'known'},
      ],
    };
    await connect(tester, srv);
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pierre'));
    await tester.pumpAndSettle();
    expect(find.text('Ses poèmes'), findsOneWidget);
    expect(find.text('Les Djinns'), findsOneWidget);
    expect(find.textContaining('à apprendre'), findsOneWidget);
    expect(find.textContaining('· appris'), findsOneWidget);
    expect(find.textContaining('déjà connu'), findsOneWidget);
    expect(find.text('Suggérer un poème à Pierre'), findsOneWidget);
  });

  testWidgets('fiche ami : ami avec ancienne appli => message clair', (tester) async {
    final srv = FakeServer();
    srv.friendDetail = {
      'pseudo': 'Pierre', 'rank': 2, 'poems_count': 2, 'score': 12.0, 'joined': '2026-12-05T18:30:00Z', 'days_active': 3,
      'recent': [], 'activity': [], 'poems_shared': false,
      'poems': [
        {'poem_key': 'b', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'status': 'learned'},
      ],
    };
    await connect(tester, srv);
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pierre'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ancienne version'), findsOneWidget);
    expect(find.text('Le Lac'), findsWidgets);
  });

  testWidgets('suggestions de poèmes reçues : accepter / refuser dans Activité', (tester) async {
    final srv = FakeServer();
    srv.received = [
      {'id': 7, 'from': 'Pierre', 'to': 'Cédric', 'poem_key': 'Les Djinns', 'poem_title': 'Les Djinns', 'poet': 'Hugo', 'status': 'pending'},
    ];
    final (st, _) = await connect(tester, srv);
    await st.refreshSocialExtras();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activité'));
    await tester.pumpAndSettle();
    expect(find.textContaining('te suggère « Les Djinns »'), findsOneWidget);
    expect(find.text('Accepter'), findsOneWidget);
    await tester.tap(find.text('Refuser'));
    await tester.pumpAndSettle();
    expect(srv.answered, ['/api/poem-suggestions/7/decline']);
  });

  testWidgets('fiche poème : suggérer à un ami', (tester) async {
    final srv = FakeServer();
    final (st, _) = await connect(tester, srv);
    st.addQueued(ParsedPoem(page: 'Les Djinns', title: 'Les Djinns', poet: 'Victor Hugo', collection: 'Les Orientales', lines: ['a', 'b']));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Les Djinns').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suggérer à un ami'));
    await tester.pumpAndSettle();
    expect(find.text('Suggérer « Les Djinns » à…'), findsOneWidget);
    await tester.tap(find.text('Pierre'));
    await tester.pumpAndSettle();
    expect(srv.suggested.single['to'], 'Pierre');
    expect(srv.suggested.single['poem_key'], 'Les Djinns');
  });

  testWidgets('suggestions : la carte indique qu’un ami apprend le poème', (tester) async {
    final srv = FakeServer();
    srv.friendsPoems = [
      {'pseudo': 'Pierre', 'poem_key': 'Les Djinns', 'poem_title': 'Les Djinns', 'status': 'queued'},
      {'pseudo': 'Marie', 'poem_key': 'Le Lac', 'poem_title': 'Le Lac', 'status': 'learned'},
    ];
    final (st, _) = await connect(tester, srv);
    await st.refreshSocialExtras();
    st.suggestionCards = [
      ParsedPoem(page: 'Les Djinns', title: 'Les Djinns', poet: 'Victor Hugo', collection: '', lines: ['a']),
      ParsedPoem(page: 'Le Lac', title: 'Le Lac', poet: 'Lamartine', collection: '', lines: ['b']),
      ParsedPoem(page: 'Le Cor', title: 'Le Cor', poet: 'Vigny', collection: '', lines: ['c']),
    ];
    st.refresh();
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    final sc = find.byType(Scrollable).first;
    for (var i = 0; i < 10 && find.text('Autres suggestions').evaluate().isEmpty; i++) {
      await tester.drag(sc, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(find.text("Pierre est en train d'apprendre ce poème"), findsOneWidget);
    expect(find.text('Marie a appris ce poème'), findsOneWidget);
    expect(find.text('Autres suggestions'), findsOneWidget);
    expect(find.text('Apprendre celui-ci'), findsNWidgets(3));
  });

  test('phrase « un ami apprend ce poème »', () {
    FriendPoemState f(String p, String s) => FriendPoemState.fromJson({'pseudo': p, 'status': s});
    expect(AppState.friendsPoemSentence([f('Pierre', 'queued')]), "Pierre est en train d'apprendre ce poème");
    expect(AppState.friendsPoemSentence([f('Pierre', 'learned')]), 'Pierre a appris ce poème');
    expect(AppState.friendsPoemSentence([f('A', 'queued'), f('B', 'queued')]), "A et B sont en train d'apprendre ce poème");
  });
}

