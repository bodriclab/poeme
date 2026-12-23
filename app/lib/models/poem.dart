import '../core/dates.dart';
import '../core/scheduler.dart';

enum PoemStatus { queued, learned, known }

class ReviewLog {
  final DateTime day;
  final Rating rating;
  const ReviewLog(this.day, this.rating);
  Map<String, dynamic> toJson() => {'d': ymd(day), 'r': rating.code};
  factory ReviewLog.fromJson(Map<String, dynamic> j) => ReviewLog(parseYmd(j['d'] as String), RatingX.fromCode(j['r'] as String));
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
  }) : history = history ?? [];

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
      );
}
