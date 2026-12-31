import '../core/dates.dart';
import '../core/chunks.dart';
import '../core/scheduler.dart';

enum PoemStatus { queued, learned, known }

class ReviewLog {
  final DateTime day;
  final Rating rating;
  const ReviewLog(this.day, this.rating);
  Map<String, dynamic> toJson() => {'d': ymd(day), 'r': rating.code};
  factory ReviewLog.fromJson(Map<String, dynamic> j) => ReviewLog(parseYmd(j['d'] as String), RatingX.fromCode(j['r'] as String));
}

/// Morceau d'un poème appris en plusieurs fois. Suit la même répétition espacée
/// qu'un poème, tant que le poème entier n'est pas appris.
class PoemChunk {
  final int start; // première ligne (incluse) dans PoemEntry.lines
  final int end; // dernière ligne (exclue)
  bool learned;
  DateTime? learnedOn;
  int stage;
  DateTime? nextDue;
  int lastGap;
  DateTime? lastReview;
  int reviewCount;
  List<ReviewLog> history;

  PoemChunk({
    required this.start,
    required this.end,
    this.learned = false,
    this.learnedOn,
    this.stage = 0,
    this.nextDue,
    this.lastGap = 1,
    this.lastReview,
    this.reviewCount = 0,
    List<ReviewLog>? history,
  }) : history = history ?? [];

  bool isDue(DateTime today) => learned && nextDue != null && !dateOnly(nextDue!).isAfter(dateOnly(today));

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'learned': learned,
        'learnedOn': learnedOn == null ? null : ymd(learnedOn!),
        'stage': stage,
        'nextDue': nextDue == null ? null : ymd(nextDue!),
        'lastGap': lastGap,
        'lastReview': lastReview == null ? null : ymd(lastReview!),
        'reviewCount': reviewCount,
        'history': history.map((h) => h.toJson()).toList(),
      };

  factory PoemChunk.fromJson(Map<String, dynamic> j) => PoemChunk(
        start: j['start'] as int,
        end: j['end'] as int,
        learned: j['learned'] as bool? ?? false,
        learnedOn: j['learnedOn'] == null ? null : parseYmd(j['learnedOn'] as String),
        stage: j['stage'] as int? ?? 0,
        nextDue: j['nextDue'] == null ? null : parseYmd(j['nextDue'] as String),
        lastGap: j['lastGap'] as int? ?? 1,
        lastReview: j['lastReview'] == null ? null : parseYmd(j['lastReview'] as String),
        reviewCount: j['reviewCount'] as int? ?? 0,
        history: ((j['history'] as List?) ?? const []).map((e) => ReviewLog.fromJson((e as Map).cast<String, dynamic>())).toList(),
      );
}

class PoemComment {
  final String context;
  final List<String> figures;
  final bool ai;
  const PoemComment({required this.context, required this.figures, this.ai = true});
  Map<String, dynamic> toJson() => {'context': context, 'figures': figures, 'ai': ai};
  factory PoemComment.fromJson(Map<String, dynamic> j) => PoemComment(
        context: j['context'] as String,
        figures: (j['figures'] as List).cast<String>(),
        ai: j['ai'] as bool? ?? true,
      );
}

final _wordRe = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);

/// Un poème de la liste de l'utilisateur. `id` = titre de la page Wikisource.
class PoemEntry {
  final String id;
  String title;
  String poet;
  String collection;
  List<String> lines; // '' = séparation de strophes
  PoemStatus status;
  final DateTime addedAt;
  DateTime? learnedOn;
  KnownLevel? level;
  int stage;
  DateTime? nextDue;
  int lastGap;
  DateTime? lastReview;
  int reviewCount;
  List<ReviewLog> history;
  PoemComment? comment;

  /// Apprentissage par morceaux (vide : poème appris en entier).
  List<PoemChunk> chunks;

  PoemEntry({
    required this.id,
    required this.title,
    required this.poet,
    required this.collection,
    required this.lines,
    required this.status,
    required this.addedAt,
    this.learnedOn,
    this.level,
    this.stage = 0,
    this.nextDue,
    this.lastGap = 1,
    this.lastReview,
    this.reviewCount = 0,
    List<ReviewLog>? history,
    this.comment,
    List<PoemChunk>? chunks,
  })  : history = history ?? [],
        chunks = chunks ?? [];

  int get verses => lines.where((l) => l.trim().isNotEmpty).length;
  int get words => lines.fold(0, (n, l) => n + _wordRe.allMatches(l).length);
  List<List<String>> get stanzas {
    final out = <List<String>>[];
    var cur = <String>[];
    for (final l in lines) {
      if (l.trim().isEmpty) {
        if (cur.isNotEmpty) out.add(cur);
        cur = [];
      } else {
        cur.add(l);
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  /// Le poème est en cours d'apprentissage par morceaux.
  bool get inChunks => status == PoemStatus.queued && chunks.isNotEmpty;
  int get chunksLearned => chunks.where((c) => c.learned).length;

  /// Lignes du morceau [i] (sans séparateurs au début ni à la fin).
  List<String> chunkLinesAt(int i) => chunkLines(lines, chunks[i].start, chunks[i].end);
  int chunkVerseCount(int i) => chunkVerses(lines, chunks[i].start, chunks[i].end);

  String get firstLine => lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  bool get isActive => status != PoemStatus.queued;
  String get sourceUrl => 'https://fr.wikisource.org/wiki/${Uri.encodeFull(id.replaceAll(' ', '_'))}';

  bool isDue(DateTime today) => isActive && nextDue != null && !dateOnly(nextDue!).isAfter(dateOnly(today));

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poet': poet,
        'collection': collection,
        'lines': lines,
        'status': status.name,
        'addedAt': addedAt.toIso8601String(),
        'learnedOn': learnedOn == null ? null : ymd(learnedOn!),
        'level': level?.name,
        'stage': stage,
        'nextDue': nextDue == null ? null : ymd(nextDue!),
        'lastGap': lastGap,
        'lastReview': lastReview == null ? null : ymd(lastReview!),
        'reviewCount': reviewCount,
        'history': history.map((h) => h.toJson()).toList(),
        'comment': comment?.toJson(),
        if (chunks.isNotEmpty) 'chunks': chunks.map((c) => c.toJson()).toList(),
      };

  factory PoemEntry.fromJson(Map<String, dynamic> j) => PoemEntry(
        id: j['id'] as String,
        title: j['title'] as String,
        poet: j['poet'] as String? ?? '',
        collection: j['collection'] as String? ?? '',
        lines: (j['lines'] as List).cast<String>(),
        status: PoemStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => PoemStatus.queued),
        addedAt: DateTime.parse(j['addedAt'] as String),
        learnedOn: j['learnedOn'] == null ? null : parseYmd(j['learnedOn'] as String),
        level: j['level'] == null ? null : KnownLevelX.fromCode(j['level'] as String),
        stage: j['stage'] as int? ?? 0,
        nextDue: j['nextDue'] == null ? null : parseYmd(j['nextDue'] as String),
        lastGap: j['lastGap'] as int? ?? 1,
        lastReview: j['lastReview'] == null ? null : parseYmd(j['lastReview'] as String),
        reviewCount: j['reviewCount'] as int? ?? 0,
        history: ((j['history'] as List?) ?? const []).map((e) => ReviewLog.fromJson((e as Map).cast<String, dynamic>())).toList(),
        comment: j['comment'] == null ? null : PoemComment.fromJson((j['comment'] as Map).cast<String, dynamic>()),
        chunks: _chunksFromJson(j),
      );

  /// Morceaux enregistrés ; ignorés s'ils ne correspondent plus au texte (données abîmées).
  static List<PoemChunk> _chunksFromJson(Map<String, dynamic> j) {
    final raw = j['chunks'];
    if (raw is! List) return [];
    final lines = (j['lines'] as List).length;
    final out = <PoemChunk>[];
    try {
      for (final e in raw) {
        out.add(PoemChunk.fromJson((e as Map).cast<String, dynamic>()));
      }
    } catch (_) {
      return [];
    }
    var prev = 0;
    for (final c in out) {
      if (c.start < prev || c.end <= c.start || c.end > lines) return [];
      prev = c.end;
    }
    return out.length >= 2 ? out : [];
  }
}

/// Une récitation à faire : le poème entier, ou un morceau d'un poème appris par morceaux.
class ReviewItem {
  final PoemEntry poem;
  final int? chunk;
  const ReviewItem(this.poem, [this.chunk]);

  bool get isChunk => chunk != null;
  DateTime? get nextDue => isChunk ? poem.chunks[chunk!].nextDue : poem.nextDue;
  String get key => isChunk ? '${poem.id}#$chunk' : poem.id;

  /// « Morceau 2/4 »
  String get chunkLabel => 'Morceau ${chunk! + 1}/${poem.chunks.length}';

  @override
  bool operator ==(Object other) => other is ReviewItem && other.poem.id == poem.id && other.chunk == chunk;
  @override
  int get hashCode => Object.hash(poem.id, chunk);
}
