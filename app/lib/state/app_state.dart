import 'dart:async';

import 'package:flutter/material.dart';

import '../core/chunks.dart';
import '../core/dates.dart';
import '../core/scheduler.dart';
import '../core/grades.dart';
import '../core/scoring.dart';
import '../models/catalog.dart';
import '../models/poem.dart';
import '../services/notifications.dart';
import '../services/poem_parser.dart';
import '../services/social.dart';
import '../services/spelling.dart';
import '../services/store.dart';
import '../services/suggestions.dart';
import '../services/updater.dart';
import '../services/wikisource.dart';

/// Valeurs par défaut propres au groupe d'amis de Cédric (modifiables dans l'appli).
const kDefaultServerUrl = 'http://100.69.195.23:8000';
const kDefaultInviteCode = '123';

class AppSettings {
  int reminderHour = 7;
  int reminderMinute = 30;
  bool notifications = true;
  int newPoemEveryDays = 7;
  int perDay = 1;
  String themeMode = 'system'; // system | light | dark
  bool onboarded = false;
  String? serverUrl;
  String? token;
  String? pseudo;
  // Saisies du formulaire « serveur » conservées dès la frappe (même sans avoir rejoint).
  String? draftUrl;
  String? draftPseudo;
  String? draftCode;
  int maxGrade = -1;
  bool modernSpelling = true; // moderniser l'orthographe ancienne à l'affichage // plus haut grade déjà atteint (pour n'annoncer chaque grade qu'une fois)

  Map<String, dynamic> toJson() => {
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'notifications': notifications,
        'newPoemEveryDays': newPoemEveryDays,
        'perDay': perDay,
        'themeMode': themeMode,
        'onboarded': onboarded,
        'serverUrl': serverUrl,
        'token': token,
        'pseudo': pseudo,
        'draftUrl': draftUrl,
        'draftPseudo': draftPseudo,
        'draftCode': draftCode,
        'maxGrade': maxGrade,
        'modernSpelling': modernSpelling,
      };

  static AppSettings fromJson(Map<String, dynamic>? j) {
    final s = AppSettings();
    if (j == null) return s;
    s.reminderHour = j['reminderHour'] as int? ?? 7;
    s.reminderMinute = j['reminderMinute'] as int? ?? 30;
    s.notifications = j['notifications'] as bool? ?? true;
    s.newPoemEveryDays = j['newPoemEveryDays'] as int? ?? 7;
    s.perDay = j['perDay'] as int? ?? 1;
    s.themeMode = j['themeMode'] as String? ?? 'system';
    s.onboarded = j['onboarded'] as bool? ?? false;
    s.serverUrl = j['serverUrl'] as String?;
    s.token = j['token'] as String?;
    s.pseudo = j['pseudo'] as String?;
    s.draftUrl = j['draftUrl'] as String?;
    s.draftPseudo = j['draftPseudo'] as String?;
    s.draftCode = j['draftCode'] as String?;
    s.maxGrade = j['maxGrade'] as int? ?? -1;
    s.modernSpelling = j['modernSpelling'] as bool? ?? true;
    return s;
  }
}

class ImportItem {
  final ParsedPoem poem;
  final KnownLevel level;
  const ImportItem(this.poem, this.level);
}

class AppState extends ChangeNotifier {
  final Store? store;
  final WikisourceClient wiki;
  final NotificationService? notifier;
  final Updater? updater;
  final DateTime Function() clock;
  Catalog catalog;

  AppSettings settings = AppSettings();
  final Map<String, PoemEntry> poems = {};
  final List<Map<String, dynamic>> pendingEvents = [];
  final Set<String> suggestionsSeen = {};
  List<String> currentSuggestions = [];
  List<ParsedPoem> suggestionCards = [];
  bool suggestionsLoading = false;
  String? suggestionsError;

  SocialClient? social;
  bool syncing = false;
  String? syncError;
  DateTime? lastSync;
  UpdateInfo? availableUpdate;

  // ---- v0.3 : administration, poèmes des amis, suggestions de poèmes
  /// null = inconnu ou serveur trop ancien (pas de champ is_admin).
  bool? isAdmin;
  List<FriendPoemState> friendsPoems = [];
  List<PoemSuggestion> suggestionsReceived = [];
  List<PoemSuggestion> suggestionsSent = [];
  bool _socialExtrasLoading = false;
  late final SuggestionPicker _picker;

  /// Champs du formulaire serveur, UNIQUES et partagés par l'onboarding, Amis et Réglages.
  final TextEditingController connectUrl = TextEditingController(text: kDefaultServerUrl);
  final TextEditingController connectPseudo = TextEditingController();
  final TextEditingController connectCode = TextEditingController(text: kDefaultInviteCode);
  bool _syncingFields = false;
  Timer? _saveTimer;
  bool loaded = false;

  AppState({this.store, WikisourceClient? wiki, this.notifier, this.updater, DateTime Function()? clock, required this.catalog})
      : wiki = wiki ?? WikisourceClient(),
        clock = clock ?? DateTime.now {
    _picker = SuggestionPicker(catalog);
    for (final c in [connectUrl, connectPseudo, connectCode]) {
      c.addListener(_onConnectFieldChanged);
    }
  }

  bool _normalizeEntry(PoemEntry p) {
    var changed = false;
    final lines = [for (final l in p.lines) normalizeText(l)];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i] != p.lines[i]) changed = true;
    }
    if (changed) p.lines = lines;
    final title = normalizeText(p.title), poet = normalizeText(p.poet), coll = normalizeText(p.collection);
    if (title != p.title || poet != p.poet || coll != p.collection) {
      p.title = title;
      p.poet = poet;
      p.collection = coll;
      changed = true;
    }
    return changed;
  }

  /// Poètes nés à partir de 1820 (Baudelaire, Verlaine…) : textes du XIXe/XXe siècle, jamais modernisés.
  static const modernEraBirthYear = 1820;

  int? _birthYearOf(String poet) {
    final k = foldKey(poet);
    if (k.isEmpty) return null;
    for (final p in catalog.poets) {
      if (foldKey(p.name) == k) return p.birthYear;
    }
    // « Victor Hugo », « Hugo »…
    for (final p in catalog.poets) {
      final last = foldKey(p.name).split(' ').last;
      if (last.length > 3 && k.split(' ').contains(last)) return p.birthYear;
    }
    return null;
  }

  /// Le poème peut-il être modernisé ? (poète antérieur au XIXe siècle, ou inconnu du catalogue)
  bool canModernize(String poet) {
    final y = _birthYearOf(poet);
    return y == null || y < modernEraBirthYear;
  }

  /// Texte à afficher : orthographe moderne si activé et si le poème est ancien.
  List<String> displayLines(List<String> lines, String poet, {bool original = false}) {
    if (original || !settings.modernSpelling || !canModernize(poet)) return lines;
    return modernizeLines(lines);
  }

  /// Le texte a-t-il une orthographe d'origine différente de celle affichée ?
  bool hasOriginalSpelling(List<String> lines, String poet) =>
      canModernize(poet) && wouldModernize(lines);

  void _loadConnectFields() {
    _syncingFields = true;
    connectUrl.text = settings.draftUrl ?? settings.serverUrl ?? kDefaultServerUrl;
    connectPseudo.text = settings.draftPseudo ?? settings.pseudo ?? '';
    connectCode.text = settings.draftCode ?? kDefaultInviteCode;
    _syncingFields = false;
  }

  /// Enregistre les saisies dès la frappe (sans reconstruire l'interface).
  void _onConnectFieldChanged() {
    if (_syncingFields) return;
    settings
      ..draftUrl = connectUrl.text
      ..draftPseudo = connectPseudo.text
      ..draftCode = connectCode.text;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () => store?.write(toJson()));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    connectUrl.dispose();
    connectPseudo.dispose();
    connectCode.dispose();
    super.dispose();
  }

  DateTime get today => dateOnly(clock());

  /// Force un rafraîchissement de l'interface (ex. changement de jour).
  void refresh() => notifyListeners();

  // ------------------------------------------------------------ persistance

  Future<void> load() async {
    final j = await store?.read() ?? {};
    settings = AppSettings.fromJson((j['settings'] as Map?)?.cast<String, dynamic>());
    poems.clear();
    for (final p in (j['poems'] as List? ?? const [])) {
      final e = PoemEntry.fromJson((p as Map).cast<String, dynamic>());
      poems[e.id] = e;
    }
    // Migration : anciens glyphes (ſ, ligatures, & isolé, espaces insécables) des poèmes déjà enregistrés.
    var migrated = false;
    for (final p in poems.values) {
      migrated |= _normalizeEntry(p);
    }
    if (migrated) _saveTimer = Timer(const Duration(milliseconds: 100), () => store?.write(toJson()));
    pendingEvents
      ..clear()
      ..addAll((j['pendingEvents'] as List? ?? const []).map((e) => (e as Map).cast<String, dynamic>()));
    suggestionsSeen
      ..clear()
      ..addAll((j['suggestionsSeen'] as List? ?? const []).cast<String>());
    currentSuggestions = (j['currentSuggestions'] as List? ?? const []).cast<String>().toList(); // liste modifiable
    _loadConnectFields();
    if (settings.maxGrade < 0) settings.maxGrade = gradeProgress(gems).grade.index; // pas d'annonce rétroactive
    _initSocial();
    loaded = true;
    notifyListeners();
  }

  void _initSocial() {
    social?.dispose();
    social = (settings.serverUrl != null && settings.token != null)
        ? SocialClient(baseUrl: settings.serverUrl!, token: settings.token)
        : null;
  }

  Map<String, dynamic> toJson() => {
        'settings': settings.toJson(),
        'poems': poems.values.map((p) => p.toJson()).toList(),
        'pendingEvents': pendingEvents,
        'suggestionsSeen': suggestionsSeen.toList(),
        'currentSuggestions': currentSuggestions,
      };

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    await store?.write(toJson());
  }

  /// Gemmes = score arrondi (vers × solidité de mémorisation).
  int get gems => score.score.round();
  GradeProgress get gradeProg => gradeProgress(gems);

  /// Grade qui vient d'être débloqué et pas encore annoncé à l'utilisateur.
  Grade? pendingPromotion;

  Grade? takePromotion() {
    final g = pendingPromotion;
    pendingPromotion = null;
    return g;
  }

  void _checkPromotion() {
    final g = gradeProgress(gems).grade;
    if (g.index > settings.maxGrade) {
      if (loaded) pendingPromotion = g;
      settings.maxGrade = g.index;
    }
  }

  void _changed({bool reschedule = true}) {
    _checkPromotion();
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () => store?.write(toJson()));
    if (reschedule) unawaited(rescheduleNotifications());
  }

  // ------------------------------------------------------------ requêtes

  List<PoemEntry> get all => poems.values.toList();
  List<PoemEntry> get active => poems.values.where((p) => p.isActive).toList();
  List<PoemEntry> get queued => poems.values.where((p) => p.status == PoemStatus.queued).toList()
    ..sort((a, b) => a.addedAt.compareTo(b.addedAt));
  PoemEntry? poem(String id) => poems[id];
  bool has(String id) => poems.containsKey(id);

  /// Récitations de morceaux encore actives (poème en cours d'apprentissage par morceaux).
  Iterable<(PoemEntry, int)> get _activeChunks sync* {
    for (final p in poems.values) {
      if (!p.inChunks) continue;
      for (var i = 0; i < p.chunks.length; i++) {
        if (p.chunks[i].learned && p.chunks[i].nextDue != null) yield (p, i);
      }
    }
  }

  List<ReviewItem> get dueToday {
    final t = today;
    final l = <ReviewItem>[
      for (final p in active)
        if (p.isDue(t)) ReviewItem(p),
      for (final (p, i) in _activeChunks)
        if (p.chunks[i].isDue(t)) ReviewItem(p, i),
    ]..sort((a, b) => a.nextDue!.compareTo(b.nextDue!));
    return l;
  }

  /// Révisions à venir (hors celles dues aujourd'hui ou en retard), triées.
  List<ReviewItem> get upcoming {
    final t = today;
    final l = <ReviewItem>[
      for (final p in active)
        if (p.nextDue != null && dateOnly(p.nextDue!).isAfter(t)) ReviewItem(p),
      for (final (p, i) in _activeChunks)
        if (dateOnly(p.chunks[i].nextDue!).isAfter(t)) ReviewItem(p, i),
    ]..sort((a, b) => a.nextDue!.compareTo(b.nextDue!));
    return l;
  }

  /// Récitations prévues un jour donné (aujourd'hui : y compris les retards).
  List<ReviewItem> dueOn(DateTime day) {
    final d = dateOnly(day);
    final t = today;
    bool on(DateTime? nextDue) {
      if (nextDue == null) return false;
      final nd = dateOnly(nextDue);
      return d == t ? !nd.isAfter(t) : nd == d;
    }

    return [
      for (final p in active)
        if (on(p.nextDue)) ReviewItem(p),
      for (final (p, i) in _activeChunks)
        if (on(p.chunks[i].nextDue)) ReviewItem(p, i),
    ];
  }

  /// Charge par jour, sans le poème [ids] (et tous ses morceaux).
  Map<String, int> _loadExcluding(Set<String> ids) => Scheduler.buildLoad([
        for (final p in active)
          if (!ids.contains(p.id)) p.nextDue,
        for (final (p, i) in _activeChunks)
          if (!ids.contains(p.id)) p.chunks[i].nextDue,
      ], today);

  Map<String, int> _loadExcludingChunk(String id, int chunk) => Scheduler.buildLoad([
        for (final p in active) p.nextDue,
        for (final (p, i) in _activeChunks)
          if (!(p.id == id && i == chunk)) p.chunks[i].nextDue,
      ], today);

  DateTime? get lastLearnedOn {
    DateTime? d;
    for (final p in poems.values) {
      if (p.status == PoemStatus.learned && p.learnedOn != null && (d == null || p.learnedOn!.isAfter(d))) d = p.learnedOn;
    }
    return d;
  }

  /// Jours avant le prochain nouveau poème (≤ 0 : c'est le moment).
  int get daysUntilNewPoem {
    final l = lastLearnedOn;
    if (l == null) return 0;
    return daysBetween(today, addDays(l, settings.newPoemEveryDays));
  }

  bool get newPoemDue => daysUntilNewPoem <= 0;

  ScoreBreakdown get score {
    final t = today;
    var s = 0.0, ww = 0.0;
    var v = 0, w = 0, learned = 0, known = 0;
    for (final p in active) {
      final st = Scoring.strength(stage: p.stage, nextDue: p.nextDue, today: t, gapDays: p.lastGap);
      s += p.verses * st;
      ww += p.words * st;
      v += p.verses;
      w += p.words;
      if (p.status == PoemStatus.learned) {
        learned++;
      } else {
        known++;
      }
    }
    return ScoreBreakdown(score: s, poems: learned + known, learned: learned, known: known, verses: v, words: w, weightedWords: ww);
  }

  double strengthOf(PoemEntry p) => p.isActive ? Scoring.strength(stage: p.stage, nextDue: p.nextDue, today: today, gapDays: p.lastGap) : 0;

  /// Série de jours consécutifs avec au moins un apprentissage ou une récitation.
  int get streak {
    final days = <DateTime>{};
    for (final p in poems.values) {
      if (p.status == PoemStatus.learned && p.learnedOn != null) days.add(dateOnly(p.learnedOn!));
      for (final h in p.history) {
        days.add(dateOnly(h.day));
      }
      if (p.inChunks) {
        for (final c in p.chunks) {
          if (c.learned && c.learnedOn != null) days.add(dateOnly(c.learnedOn!));
          for (final h in c.history) {
            days.add(dateOnly(h.day));
          }
        }
      }
    }
    var d = today;
    if (!days.contains(d)) d = addDays(d, -1);
    var n = 0;
    while (days.contains(d)) {
      n++;
      d = addDays(d, -1);
    }
    return n;
  }

  // ------------------------------------------------------------ actions

  PoemEntry _fromParsed(ParsedPoem p, PoemStatus status) => PoemEntry(
        id: p.page,
        title: p.title,
        poet: p.poet,
        collection: p.collection,
        lines: p.lines,
        status: status,
        addedAt: clock(),
      );

  /// Ajoute un poème « à apprendre ». Sans effet s'il est déjà dans la liste.
  PoemEntry addQueued(ParsedPoem p) {
    final ex = poems[p.page];
    if (ex != null) return ex;
    final e = _fromParsed(p, PoemStatus.queued);
    poems[e.id] = e;
    suggestionsSeen.add(e.id);
    currentSuggestions.remove(e.id);
    _changed(reschedule: false);
    unawaited(fetchComment(e));
    return e;
  }

  /// Le poème vient d'être appris : première révision demain (ou décalée si jour chargé).
  void markLearned(String id) {
    final p = poems[id];
    if (p == null || p.status == PoemStatus.learned) return;
    final t = today;
    p.status = PoemStatus.learned;
    p.learnedOn = t;
    p.level = null;
    p.stage = 0;
    p.reviewCount = 0;
    p.history = [];
    p.chunks = [];
    final load = _loadExcluding({id});
    p.nextDue = Scheduler.firstReview(today: t, load: load, perDay: settings.perDay);
    p.lastGap = 1;
    suggestionCards = suggestionCards.where((c) => c.page != id).toList();
    currentSuggestions.remove(id);
    _enqueueEvent('learned', p);
    _changed();
    unawaited(syncNow());
  }

  /// Enregistre une récitation et planifie la suivante.
  ReviewResult review(String id, Rating rating) {
    final p = poems[id]!;
    final t = today;
    final load = _loadExcluding({id});
    final res = Scheduler.applyRating(stage: p.stage, rating: rating, today: t, load: load, perDay: settings.perDay);
    p.stage = res.stage;
    p.nextDue = res.nextDue;
    p.lastGap = res.gap;
    p.lastReview = t;
    p.reviewCount++;
    p.history.add(ReviewLog(t, rating));
    _enqueueEvent('review', p, rating: rating);
    _changed();
    unawaited(syncNow());
    return res;
  }

  /// Aperçu de l'intervalle prévu pour chaque note (sans rien modifier).
  Map<Rating, ReviewResult> previewRatings(String id) {
    final p = poems[id]!;
    final load = _loadExcluding({id});
    return {
      for (final r in Rating.values) r: Scheduler.applyRating(stage: p.stage, rating: r, today: today, load: load, perDay: settings.perDay)
    };
  }

  /// Import en lot de poèmes déjà connus : intervalle initial selon le niveau, dates étalées.
  int importKnown(List<ImportItem> items) {
    final fresh = items.where((i) => !poems.containsKey(i.poem.page)).toList();
    if (fresh.isEmpty) return 0;
    final load = _loadExcluding({});
    final plan = Scheduler.planImport(
      items: [for (final i in fresh) ImportRequest(i.poem.page, i.level)],
      today: today,
      load: load,
      perDay: settings.perDay,
    );
    for (var k = 0; k < fresh.length; k++) {
      final it = fresh[k];
      final e = _fromParsed(it.poem, PoemStatus.known)
        ..level = it.level
        ..stage = plan[k].stage
        ..nextDue = plan[k].nextDue
        ..lastGap = Scheduler.gapForStage(plan[k].stage);
      poems[e.id] = e;
      suggestionsSeen.add(e.id);
      _enqueueEvent('known', e);
      unawaited(fetchComment(e));
    }
    _changed();
    unawaited(syncNow());
    return fresh.length;
  }

  /// Change le niveau d'un poème « déjà connu » : le stade et la prochaine révision sont
  /// recalculés selon le nouveau niveau, en tenant compte des révisions déjà prévues (étalement).
  void changeKnownLevel(String id, KnownLevel level) {
    final p = poems[id];
    if (p == null || p.status != PoemStatus.known) return;
    final load = _loadExcluding({id});
    final plan = Scheduler.planImport(items: [ImportRequest(id, level)], today: today, load: load, perDay: settings.perDay).single;
    p.level = level;
    p.stage = plan.stage;
    p.nextDue = plan.nextDue;
    p.lastGap = Scheduler.gapForStage(plan.stage);
    _changed();
    unawaited(syncNow());
  }

  /// Convertit un poème « à apprendre » en poème « déjà connu ».
  void markKnown(String id, KnownLevel level) {
    final p = poems[id];
    if (p == null || p.status == PoemStatus.known) return;
    final load = _loadExcluding({id});
    final plan = Scheduler.planImport(items: [ImportRequest(id, level)], today: today, load: load, perDay: settings.perDay).single;
    p.status = PoemStatus.known;
    p.chunks = [];
    p.level = level;
    p.stage = plan.stage;
    p.nextDue = plan.nextDue;
    p.lastGap = Scheduler.gapForStage(plan.stage);
    p.learnedOn = null;
    _enqueueEvent('known', p);
    _changed();
    unawaited(syncNow());
  }

  void remove(String id) {
    poems.remove(id);
    suggestionCards = suggestionCards.toList();
    _changed();
    unawaited(syncNow());
  }

  void updateSettings(void Function(AppSettings s) f) {
    f(settings);
    _changed();
  }


  // ------------------------------------------------------------ morceaux

  /// Le poème peut-il être proposé en morceaux ? (assez long pour au moins deux morceaux)
  bool canLearnInChunks(PoemEntry p) => p.status == PoemStatus.queued && canSplitIntoChunks(p.lines);

  /// Aperçu du découpage (nombre de vers par morceau), sans rien modifier.
  List<int> chunkPreview(PoemEntry p) =>
      [for (final s in splitIntoChunks(p.lines)) chunkVerses(p.lines, s.start, s.end)];

  /// Active l'apprentissage par morceaux d'un poème « à apprendre ».
  bool enableChunks(String id) {
    final p = poems[id];
    if (p == null || p.status != PoemStatus.queued || p.chunks.isNotEmpty) return false;
    final spans = splitIntoChunks(p.lines);
    if (spans.length < 2) return false;
    p.chunks = [for (final s in spans) PoemChunk(start: s.start, end: s.end)];
    _changed(reschedule: false);
    return true;
  }

  /// Revient à l'apprentissage du poème entier (la progression des morceaux est abandonnée).
  void disableChunks(String id) {
    final p = poems[id];
    if (p == null || p.chunks.isEmpty) return;
    p.chunks = [];
    _changed();
  }

  /// Un morceau vient d'être appris : sa première révision est planifiée comme pour un poème.
  /// Si tous les morceaux sont appris, le poème entier devient « appris ».
  /// Renvoie vrai si le poème entier est désormais appris.
  bool markChunkLearned(String id, int index) {
    final p = poems[id];
    if (p == null || !p.inChunks || index < 0 || index >= p.chunks.length) return false;
    final c = p.chunks[index];
    if (!c.learned) {
      final t = today;
      c.learned = true;
      c.learnedOn = t;
      c.stage = 0;
      c.reviewCount = 0;
      c.history = [];
      c.lastGap = 1;
      c.nextDue = Scheduler.firstReview(today: t, load: _loadExcludingChunk(id, index), perDay: settings.perDay);
    }
    if (p.chunks.every((c) => c.learned)) {
      markLearned(id); // efface les morceaux et planifie la première révision du poème entier
      return true;
    }
    _changed();
    return false;
  }

  /// Enregistre la récitation d'un morceau et planifie la suivante.
  ReviewResult reviewChunk(String id, int index, Rating rating) {
    final p = poems[id]!;
    final c = p.chunks[index];
    final t = today;
    final res = Scheduler.applyRating(
        stage: c.stage, rating: rating, today: t, load: _loadExcludingChunk(id, index), perDay: settings.perDay);
    c.stage = res.stage;
    c.nextDue = res.nextDue;
    c.lastGap = res.gap;
    c.lastReview = t;
    c.reviewCount++;
    c.history.add(ReviewLog(t, rating));
    _changed();
    return res;
  }

  /// Aperçu de l'intervalle prévu pour chaque note d'un morceau.
  Map<Rating, ReviewResult> previewChunkRatings(String id, int index) {
    final c = poems[id]!.chunks[index];
    final load = _loadExcludingChunk(id, index);
    return {
      for (final r in Rating.values)
        r: Scheduler.applyRating(stage: c.stage, rating: r, today: today, load: load, perDay: settings.perDay)
    };
  }

  // ------------------------------------------------------------ suggestions

  Set<String> get _excluded => {...poems.keys, ...suggestionsSeen};

  /// Charge (ou recharge) 3 suggestions. [more] : les cartes affichées sont écartées.
  Future<void> loadSuggestions({bool more = false}) async {
    if (suggestionsLoading) return;
    suggestionsLoading = true;
    suggestionsError = null;
    if (more) {
      suggestionsSeen.addAll(suggestionCards.map((c) => c.page));
      suggestionsSeen.addAll(currentSuggestions);
      suggestionCards = [];
      currentSuggestions = [];
    }
    notifyListeners();
    try {
      if (suggestionCards.isEmpty && currentSuggestions.isNotEmpty) {
        final cards = <ParsedPoem>[];
        for (final id in currentSuggestions) {
          if (poems.containsKey(id)) continue;
          try {
            cards.add(await wiki.fetchPoem(id));
          } on WikisourceException catch (e) {
            if (e.offline) rethrow;
          }
        }
        suggestionCards = cards;
      }
      if (suggestionCards.length < 3) {
        if (social != null && friendsPoems.isEmpty) await refreshSocialExtras();
        final preferred = friendsPoems.map((f) => f.key).toSet();
        final extra = await _picker.pick3(wiki, excluded: {..._excluded, ...suggestionCards.map((c) => c.page)}, count: 3 - suggestionCards.length, preferred: preferred);
        suggestionCards = [...suggestionCards, ...extra];
      }
      currentSuggestions = suggestionCards.map((c) => c.page).toList();
      if (suggestionCards.isEmpty) suggestionsError = 'Plus de suggestions disponibles : utilise la recherche.';
    } on WikisourceException catch (e) {
      suggestionsError = e.message;
    } finally {
      suggestionsLoading = false;
      _changed(reschedule: false);
    }
  }

  // ------------------------------------------------------------ commentaires IA

  Future<void> fetchComment(PoemEntry p) async {
    final s = social;
    if (s == null || p.comment != null) return;
    try {
      final c = await s.comment(
        poemKey: p.id,
        title: p.title,
        poet: p.poet,
        collection: p.collection,
        excerpt: p.lines.take(24).join('\n'),
      );
      if (c != null) {
        p.comment = PoemComment(context: c.context, figures: c.figures);
        _changed(reschedule: false);
      }
    } on SocialException catch (_) {
      // pas de serveur ou pas d'IA : on réessaiera à la prochaine synchro
    }
  }

  // ------------------------------------------------------------ amis / synchro

  void _enqueueEvent(String type, PoemEntry p, {Rating? rating}) {
    if (social == null) return;
    final t = ymd(today);
    final id = type == 'review' ? 'review:${p.id}:$t:${p.reviewCount}' : '$type:${p.id}';
    if (pendingEvents.any((e) => e['client_id'] == id)) return;
    pendingEvents.add({
      'client_id': id.length > 64 ? id.substring(0, 64) : id,
      'type': type,
      'poem_key': p.id,
      'poem_title': p.title,
      'poet': p.poet,
      if (rating != null) 'rating': rating.code,
      'day': t,
    });
  }

  Map<String, dynamic> statsJson() {
    final s = score;
    return {
      'poems_count': s.poems,
      'known_count': s.known,
      'verses': s.verses,
      'words': s.words,
      'score': double.parse(s.score.toStringAsFixed(1)),
    };
  }

  /// Liste des poèmes de l'utilisateur avec leur statut, envoyée au serveur (v0.3).
  List<Map<String, dynamic>> poemsStateJson() => [
        for (final p in poems.values)
          {
            'poem_key': p.id,
            'title': p.title,
            'poet': p.poet,
            'collection': p.collection,
            'status': switch (p.status) { PoemStatus.queued => 'queued', PoemStatus.learned => 'learned', PoemStatus.known => 'known' },
          }
      ];

  /// Récupère le rôle admin, les poèmes des amis et les suggestions de poèmes. Silencieux si le serveur est ancien.
  Future<void> refreshSocialExtras() async {
    final s = social;
    if (s == null || _socialExtrasLoading) return;
    _socialExtrasLoading = true;
    try {
      try {
        final me = await s.me();
        isAdmin = me['is_admin'] is bool ? me['is_admin'] as bool : null;
      } on SocialException {
        // serveur injoignable : on garde l'état précédent
      }
      try {
        final fp = await s.friendsPoems();
        friendsPoems = fp ?? [];
      } on SocialException {
        // idem
      }
      try {
        final ps = await s.poemSuggestions();
        suggestionsReceived = ps?.$1 ?? [];
        suggestionsSent = ps?.$2 ?? [];
      } on SocialException {
        // idem
      }
    } finally {
      _socialExtrasLoading = false;
      notifyListeners();
    }
  }

  List<PoemSuggestion> get pendingSuggestions => suggestionsReceived.where((x) => x.pending).toList();

  /// Amis (autres que moi) qui apprennent ou ont appris ce poème.
  List<FriendPoemState> friendsForPoem(String poemKey) => friendsPoems.where((f) => f.key == poemKey).toList();

  /// Phrase du type « Pierre est en train d'apprendre ce poème ».
  static String friendsPoemSentence(List<FriendPoemState> list) {
    if (list.isEmpty) return '';
    String one(FriendPoemState f) => switch (f.status) {
          'queued' => "${f.pseudo} est en train d'apprendre ce poème",
          'known' => "${f.pseudo} connaît déjà ce poème",
          _ => "${f.pseudo} a appris ce poème",
        };
    if (list.length == 1) return one(list.first);
    final learning = list.where((f) => f.status == 'queued').map((f) => f.pseudo).toList();
    final learned = list.where((f) => f.status != 'queued').map((f) => f.pseudo).toList();
    String names(List<String> n) => n.length <= 1 ? n.join() : "${n.sublist(0, n.length - 1).join(', ')} et ${n.last}";
    final parts = <String>[];
    if (learning.isNotEmpty) {
      parts.add(learning.length == 1 ? "${learning.first} est en train d'apprendre ce poème" : "${names(learning)} sont en train d'apprendre ce poème");
    }
    if (learned.isNotEmpty) {
      parts.add(learned.length == 1 ? "${learned.first} l'a appris ou le connaît" : "${names(learned)} l'ont appris ou le connaissent");
    }
    return parts.join(' · ');
  }

  /// Propose un poème à un ami. Renvoie un message à afficher.
  Future<String> suggestPoemTo(String to, {required String poemKey, required String title, String poet = '', String collection = ''}) async {
    final s = social;
    if (s == null) return "Connecte-toi au serveur d'amis pour suggérer un poème.";
    try {
      final r = await s.suggestPoem(to: to, poemKey: poemKey, title: title, poet: poet, collection: collection);
      unawaited(refreshSocialExtras());
      return r.duplicate ? "$to a déjà reçu cette suggestion." : "Poème suggéré à $to.";
    } on SocialException catch (e) {
      if (e.status == 404 && e.message.startsWith('Erreur serveur')) return "Le serveur doit être mis à jour (version 0.3.0) pour suggérer un poème.";
      return e.message;
    }
  }

  /// Répond à une suggestion reçue. Si acceptée, le poème est ajouté à « à apprendre ».
  Future<String> answerSuggestion(PoemSuggestion sg, bool accept) async {
    final s = social;
    if (s == null) return 'Non connecté au serveur.';
    try {
      await s.answerPoemSuggestion(sg.id, accept);
    } on SocialException catch (e) {
      return e.message;
    }
    suggestionsReceived = [for (final x in suggestionsReceived) x];
    String msg = accept ? '' : 'Suggestion refusée.';
    if (accept) {
      if (poems.containsKey(sg.poemKey)) {
        msg = "« ${sg.poemTitle} » est déjà dans ta liste.";
      } else {
        try {
          final parsed = await wiki.fetchPoem(sg.poemKey);
          addQueued(parsed);
          msg = "« ${sg.poemTitle} » ajouté à tes poèmes à apprendre.";
        } on WikisourceException catch (e) {
          msg = "Suggestion acceptée, mais le poème n'a pas pu être téléchargé (${e.message}). Ajoute-le par la recherche.";
        }
      }
    }
    unawaited(refreshSocialExtras());
    unawaited(syncNow());
    return msg;
  }

  Future<bool> syncNow() async {
    final s = social;
    if (s == null || syncing) return false;
    syncing = true;
    syncError = null;
    final sent = List<Map<String, dynamic>>.from(pendingEvents);
    try {
      for (var i = 0; i < sent.length || i == 0; i += 400) {
        final chunk = sent.skip(i).take(400).toList();
        if (i == 0) {
          try {
            await s.sync(statsJson(), chunk, poems: poemsStateJson());
          } on SocialException catch (e) {
            // serveur ancien qui refuserait le champ : on renvoie sans
            if (e.status != 422) rethrow;
            await s.sync(statsJson(), chunk);
          }
        } else {
          await s.sync(statsJson(), chunk);
        }
        pendingEvents.removeWhere((e) => chunk.contains(e));
        if (sent.isEmpty) break;
      }
      lastSync = clock();
      unawaited(refreshSocialExtras());
      for (final p in poems.values.where((p) => p.comment == null).take(5)) {
        await fetchComment(p);
      }
      return true;
    } on SocialException catch (e) {
      syncError = e.message;
      if (e.unauthorized) syncError = 'Session expirée : reconnecte-toi dans les réglages.';
      return false;
    } finally {
      syncing = false;
      _changed(reschedule: false);
    }
  }

  /// Rejoint le serveur (pseudo + code d'invitation) et envoie l'historique existant.
  Future<void> connect(String url, String pseudo, String code) async {
    final client = SocialClient(baseUrl: normalizeServerUrl(url));
    await client.health();
    final token = await client.register(pseudo.trim(), code.trim());
    settings
      ..draftUrl = normalizeServerUrl(url)
      ..draftPseudo = pseudo.trim()
      ..draftCode = code.trim()
      ..serverUrl = normalizeServerUrl(url)
      ..token = token
      ..pseudo = pseudo.trim();
    social?.dispose();
    social = client;
    // historique existant -> événements (idempotents côté serveur)
    for (final p in poems.values) {
      if (p.status == PoemStatus.learned) _enqueueEvent('learned', p);
      if (p.status == PoemStatus.known) _enqueueEvent('known', p);
    }
    _changed(reschedule: false);
    await syncNow();
  }

  Future<void> disconnect() async {
    social?.dispose();
    social = null;
    isAdmin = null;
    friendsPoems = [];
    suggestionsReceived = [];
    suggestionsSent = [];
    settings
      ..serverUrl = null
      ..token = null
      ..pseudo = null;
    pendingEvents.clear();
    _changed(reschedule: false);
  }

  // ------------------------------------------------------------ rappels

  List<Reminder> buildReminders({int days = 21}) {
    final out = <Reminder>[];
    final now = clock();
    final act = active;
    for (var i = 0; i < days; i++) {
      final day = addDays(today, i);
      final when = DateTime(day.year, day.month, day.day, settings.reminderHour, settings.reminderMinute);
      if (!when.isAfter(now)) continue;
      final dueItems = <ReviewItem>[
        for (final p in act)
          if (p.nextDue != null && !dateOnly(p.nextDue!).isAfter(day)) ReviewItem(p),
        for (final (p, k) in _activeChunks)
          if (!dateOnly(p.chunks[k].nextDue!).isAfter(day)) ReviewItem(p, k),
      ]..sort((a, b) => a.nextDue!.compareTo(b.nextDue!));
      final due = dueItems;
      final l = lastLearnedOn;
      final newDue = l == null || !addDays(l, settings.newPoemEveryDays).isAfter(day);
      if (due.isEmpty && !(newDue && i == 0)) continue;
      final titles = due.map((r) => r.isChunk ? '${r.poem.title} (${r.chunkLabel.toLowerCase()})' : r.poem.title).toList();
      final shown = titles.take(3).join(', ');
      final rest = titles.length - 3;
      final parts = <String>[];
      if (due.isNotEmpty) parts.add('À réciter : $shown${rest > 0 ? ' et $rest autre${rest > 1 ? 's' : ''}' : ''}.');
      if (newDue && i == 0) parts.add("C'est le moment d'apprendre un nouveau poème.");
      out.add(Reminder(when, due.isEmpty ? 'Un nouveau poème ?' : 'Poème du jour', parts.join(' ')));
    }
    return out;
  }

  Future<int> rescheduleNotifications() async {
    final n = notifier;
    if (n == null) return 0;
    try {
      if (!settings.notifications) {
        await n.cancelAll();
        return 0;
      }
      return await n.scheduleAll(buildReminders());
    } catch (_) {
      return 0;
    }
  }

  // ------------------------------------------------------------ mises à jour

  Future<void> checkForUpdate() async {
    final u = updater;
    if (u == null) return;
    try {
      availableUpdate = await u.check();
      notifyListeners();
    } catch (_) {}
  }

}
