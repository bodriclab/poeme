import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/grades.dart';

class SocialException implements Exception {
  final String message;
  final bool offline;
  final bool unauthorized;
  final int? status;
  SocialException(this.message, {this.offline = false, this.unauthorized = false, this.status});
  @override
  String toString() => message;
}

String normalizeServerUrl(String raw) {
  var u = raw.trim();
  if (u.isEmpty) return u;
  if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'http://$u';
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  return u;
}

class RecentPoem {
  final String type, title, poet, day;

  /// Page Wikisource du poème (vide si le serveur ne l'envoie pas).
  final String key;
  final String? rating;
  RecentPoem.fromJson(Map<String, dynamic> j)
      : type = j['type'] as String? ?? 'learned',
        key = j['poem_key'] as String? ?? '',
        title = j['poem_title'] as String? ?? '',
        poet = j['poet'] as String? ?? '',
        rating = j['rating'] as String?,
        day = j['day'] as String? ?? '';
}

class FriendRow {
  final String pseudo;
  final int rank, poems, known, verses, words, streak, reviewsWeek;
  final double score;

  /// Gemmes et dernier poèmes : absents des serveurs 0.1.x (alors calculés depuis le score).
  final int gems;
  final List<RecentPoem> recent;
  Grade get grade => gradeProgress(gems).grade;
  GradeProgress get progress => gradeProgress(gems);
  FriendRow.fromJson(Map<String, dynamic> j)
      : pseudo = j['pseudo'] as String,
        rank = j['rank'] as int? ?? 0,
        poems = j['poems_count'] as int? ?? 0,
        known = j['known_count'] as int? ?? 0,
        verses = j['verses'] as int? ?? 0,
        words = j['words'] as int? ?? 0,
        streak = j['streak'] as int? ?? 0,
        reviewsWeek = j['reviews_week'] as int? ?? 0,
        score = (j['score'] as num?)?.toDouble() ?? 0,
        gems = (j['gems'] as num?)?.toInt() ?? ((j['score'] as num?)?.round() ?? 0),
        recent = [for (final e in (j['recent'] as List? ?? const [])) RecentPoem.fromJson((e as Map).cast<String, dynamic>())];
}

/// Fiche détaillée d'un ami (serveur >= 0.2.0).
/// Statut d'un poème chez un ami : queued (à apprendre), learned (appris), known (déjà connu).
String poemStatusLabel(String status) => switch (status) {
      'queued' => 'à apprendre',
      'known' => 'déjà connu',
      _ => 'appris',
    };

class FriendPoem {
  final String key, title, poet, status;
  FriendPoem.fromJson(Map<String, dynamic> j)
      : key = j['poem_key'] as String? ?? '',
        title = j['poem_title'] as String? ?? j['title'] as String? ?? '',
        poet = j['poet'] as String? ?? '',
        status = j['status'] as String? ?? 'learned';
}

class FriendDetail {
  final FriendRow row;
  final String? joined;
  final int daysActive;
  final List<RecentPoem> activity;

  /// Poèmes de l'ami (serveur >= 0.3.0) ; null si le serveur est plus ancien.
  final List<FriendPoem>? poems;

  /// true si l'ami a une appli >= 0.3.0 qui envoie sa liste complète (y compris « à apprendre »).
  final bool poemsShared;
  FriendDetail.fromJson(Map<String, dynamic> j)
      : row = FriendRow.fromJson(j),
        joined = j['joined'] as String?,
        daysActive = (j['days_active'] as num?)?.toInt() ?? 0,
        poems = j['poems'] == null ? null : [for (final e in (j['poems'] as List)) FriendPoem.fromJson((e as Map).cast<String, dynamic>())],
        poemsShared = j['poems_shared'] as bool? ?? false,
        activity = [for (final e in (j['activity'] as List? ?? const [])) RecentPoem.fromJson((e as Map).cast<String, dynamic>())];
}

class FeedItem {
  final String pseudo, type, poemTitle, poet, day;
  final String? rating;
  FeedItem.fromJson(Map<String, dynamic> j)
      : pseudo = j['pseudo'] as String,
        type = j['type'] as String,
        poemTitle = j['poem_title'] as String,
        poet = j['poet'] as String? ?? '',
        rating = j['rating'] as String?,
        day = j['day'] as String;
}

class ChallengeItem {
  final int id;
  final String kind, from, to, status;
  final String? poemKey, poemTitle, poet, winner, startDay, endDay;
  final int days;
  final int? daysLeft;
  final Map<String, int> progress;
  final bool canAnswer;
  ChallengeItem.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        kind = j['kind'] as String,
        from = j['from'] as String,
        to = j['to'] as String,
        status = j['status'] as String,
        poemKey = j['poem_key'] as String?,
        poemTitle = j['poem_title'] as String?,
        poet = j['poet'] as String?,
        winner = j['winner'] as String?,
        startDay = j['start_day'] as String?,
        endDay = j['end_day'] as String?,
        days = j['days'] as int,
        daysLeft = j['days_left'] as int?,
        canAnswer = j['can_answer'] as bool? ?? false,
        progress = {
          for (final e in ((j['progress'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt(),
        };
}

/// Poème d'un autre utilisateur (GET /api/poems/friends).
class FriendPoemState {
  final String pseudo, key, title, poet, status;
  FriendPoemState.fromJson(Map<String, dynamic> j)
      : pseudo = j['pseudo'] as String? ?? '',
        key = j['poem_key'] as String? ?? '',
        title = j['poem_title'] as String? ?? '',
        poet = j['poet'] as String? ?? '',
        status = j['status'] as String? ?? 'learned';
}

/// Suggestion de poème entre amis.
class PoemSuggestion {
  final int id;
  final String from, to, poemKey, poemTitle, poet, collection, status;
  final String? createdAt;
  final bool duplicate;
  PoemSuggestion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        from = j['from'] as String? ?? '',
        to = j['to'] as String? ?? '',
        poemKey = j['poem_key'] as String? ?? '',
        poemTitle = j['poem_title'] as String? ?? '',
        poet = j['poet'] as String? ?? '',
        collection = j['collection'] as String? ?? '',
        status = j['status'] as String? ?? 'pending',
        duplicate = j['duplicate'] as bool? ?? false,
        createdAt = j['created_at'] as String?;
  bool get pending => status == 'pending';
}

/// Compte vu par l'administrateur.
class AdminUser {
  final String pseudo;
  final String? createdAt, lastActivity;
  final int poems, known, events;
  final double score;
  final bool isAdmin;
  AdminUser.fromJson(Map<String, dynamic> j)
      : pseudo = j['pseudo'] as String,
        createdAt = j['created_at'] as String?,
        lastActivity = j['last_activity'] as String?,
        poems = (j['poems_count'] as num?)?.toInt() ?? 0,
        known = (j['known_count'] as num?)?.toInt() ?? 0,
        events = (j['events_count'] as num?)?.toInt() ?? 0,
        score = (j['score'] as num?)?.toDouble() ?? 0,
        isAdmin = j['is_admin'] as bool? ?? false;
}

class RemoteComment {
  final String context;
  final List<String> figures;
  RemoteComment(this.context, this.figures);
}

/// Client du petit serveur d'amis (optionnel).
class SocialClient {
  String baseUrl;
  String? token;
  final http.Client _http;
  SocialClient({required this.baseUrl, this.token, http.Client? client}) : _http = client ?? http.Client();

  Future<dynamic> _req(String method, String path, {Object? body, Map<String, String>? query, Duration? timeout}) async {
    final uri = Uri.parse(normalizeServerUrl(baseUrl) + path).replace(queryParameters: query);
    final headers = {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};
    try {
      final fut = switch (method) {
        'GET' => _http.get(uri, headers: headers),
        'DELETE' => _http.delete(uri, headers: headers),
        _ => _http.post(uri, headers: headers, body: body == null ? null : jsonEncode(body)),
      };
      final r = await fut.timeout(timeout ?? const Duration(seconds: 12));
      final text = utf8.decode(r.bodyBytes);
      if (r.statusCode >= 200 && r.statusCode < 300) return text.isEmpty ? null : jsonDecode(text);
      String detail = 'Erreur serveur (${r.statusCode})';
      try {
        final d = (jsonDecode(text) as Map)['detail'];
        if (d is String) detail = d;
        if (d is List && d.isNotEmpty) detail = 'Données invalides';
      } catch (_) {}
      throw SocialException(detail, unauthorized: r.statusCode == 401, status: r.statusCode);
    } on SocialException {
      rethrow;
    } on TimeoutException {
      throw SocialException('Le serveur ne répond pas.', offline: true);
    } on FormatException {
      throw SocialException('Réponse inattendue : est-ce bien un serveur Poème ?');
    } catch (_) {
      throw SocialException('Serveur injoignable (Tailscale activé ? adresse correcte ?).', offline: true);
    }
  }

  Future<Map<String, dynamic>> health() async => (await _req('GET', '/api/health', timeout: const Duration(seconds: 8))) as Map<String, dynamic>;

  Future<String> register(String pseudo, String code) async {
    final j = await _req('POST', '/api/register', body: {'pseudo': pseudo, 'invite_code': code}) as Map<String, dynamic>;
    token = j['token'] as String;
    return token!;
  }

  Future<Map<String, dynamic>> me() async => (await _req('GET', '/api/me')) as Map<String, dynamic>;

  Future<void> sync(Map<String, dynamic> stats, List<Map<String, dynamic>> events, {List<Map<String, dynamic>>? poems}) async {
    await _req('POST', '/api/sync', body: {'stats': stats, 'events': events, 'poems': ?poems}, timeout: const Duration(seconds: 25));
  }

  Future<List<FriendRow>> leaderboard() async =>
      ((await _req('GET', '/api/leaderboard')) as List).map((e) => FriendRow.fromJson(e as Map<String, dynamic>)).toList();

  /// null si le serveur est trop ancien (pas de fiche détaillée).
  Future<FriendDetail?> friend(String pseudo) async {
    try {
      return FriendDetail.fromJson(await _req('GET', '/api/friends/${Uri.encodeComponent(pseudo)}') as Map<String, dynamic>);
    } on SocialException catch (e) {
      if (e.offline || e.unauthorized) rethrow;
      return null;
    }
  }

  Future<List<FeedItem>> feed() async =>
      ((await _req('GET', '/api/feed', query: {'limit': '60'})) as List).map((e) => FeedItem.fromJson(e as Map<String, dynamic>)).toList();

  Future<List<ChallengeItem>> challenges() async =>
      ((await _req('GET', '/api/challenges')) as List).map((e) => ChallengeItem.fromJson(e as Map<String, dynamic>)).toList();

  Future<void> createChallenge({required String to, required String kind, required int days, String? poemKey, String? poemTitle, String? poet}) =>
      _req('POST', '/api/challenges', body: {
        'to': to,
        'kind': kind,
        'days': days,
        'poem_key': ?poemKey,
        'poem_title': ?poemTitle,
        'poet': ?poet,
      });

  Future<void> answerChallenge(int id, bool accept) => _req('POST', '/api/challenges/$id/${accept ? 'accept' : 'decline'}');

  /// Commentaire IA mis en cache côté serveur ; null si indisponible.
  Future<RemoteComment?> comment({required String poemKey, required String title, required String poet, required String collection, required String excerpt}) async {
    final j = await _req('POST', '/api/comment',
        body: {'poem_key': poemKey, 'title': title, 'poet': poet, 'collection': collection, 'excerpt': excerpt},
        timeout: const Duration(seconds: 60)) as Map<String, dynamic>;
    if (j['available'] != true) return null;
    return RemoteComment(j['context'] as String, (j['figures'] as List).cast<String>());
  }

  // ------------------------------------------------------------ v0.3

  /// Poèmes des autres utilisateurs. null si le serveur est trop ancien.
  Future<List<FriendPoemState>?> friendsPoems() async {
    try {
      return ((await _req('GET', '/api/poems/friends')) as List).map((e) => FriendPoemState.fromJson((e as Map).cast<String, dynamic>())).toList();
    } on SocialException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<PoemSuggestion> suggestPoem({required String to, required String poemKey, required String title, String poet = '', String collection = ''}) async =>
      PoemSuggestion.fromJson(await _req('POST', '/api/poem-suggestions',
          body: {'to': to, 'poem_key': poemKey, 'poem_title': title, 'poet': poet, 'collection': collection}) as Map<String, dynamic>);

  /// (reçues, envoyées). null si le serveur est trop ancien.
  Future<(List<PoemSuggestion>, List<PoemSuggestion>)?> poemSuggestions() async {
    try {
      final j = (await _req('GET', '/api/poem-suggestions')) as Map<String, dynamic>;
      List<PoemSuggestion> parse(String k) => [for (final e in (j[k] as List? ?? const [])) PoemSuggestion.fromJson((e as Map).cast<String, dynamic>())];
      return (parse('received'), parse('sent'));
    } on SocialException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<void> answerPoemSuggestion(int id, bool accept) => _req('POST', '/api/poem-suggestions/$id/${accept ? 'accept' : 'decline'}');

  Future<List<AdminUser>> adminUsers() async =>
      ((await _req('GET', '/api/admin/users')) as List).map((e) => AdminUser.fromJson((e as Map).cast<String, dynamic>())).toList();

  Future<void> adminDeleteUser(String pseudo) => _req('DELETE', '/api/admin/users/${Uri.encodeComponent(pseudo)}');

  void dispose() => _http.close();
}
