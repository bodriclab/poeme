import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../services/social.dart';
import '../state/app_state.dart';
import 'friends_screen.dart' show RatingLabel;
import 'suggest_poem.dart';
import 'gems.dart';

/// Fiche d'un ami : gemmes, grade, progression, poèmes, série, derniers poèmes appris.
class FriendDetailScreen extends StatefulWidget {
  final FriendRow row;
  const FriendDetailScreen({super.key, required this.row});
  @override
  State<FriendDetailScreen> createState() => _FriendDetailScreenState();
}

class _FriendDetailScreenState extends State<FriendDetailScreen> {
  FriendDetail? detail;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final d = await context.read<AppState>().social?.friend(widget.row.pseudo);
      if (mounted) setState(() => detail = d);
    } on SocialException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _day(String d) {
    try {
      return dateLongue(parseYmd(d));
    } catch (_) {
      return d;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = detail?.row ?? widget.row;
    final p = r.progress;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final me = context.read<AppState>().settings.pseudo == r.pseudo;
    final recent = r.recent;
    Widget stat(IconData i, String v, String l) => Expanded(
          child: Column(children: [
            Icon(i, color: cs.primary),
            const SizedBox(height: 4),
            Text(v, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Text(l, style: t.bodySmall?.copyWith(color: cs.secondary), textAlign: TextAlign.center),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(r.pseudo + (me ? ' (toi)' : ''))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Card(
          color: cs.primary.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const GemIcon(size: 34),
                const SizedBox(width: 8),
                Text('${r.gems}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, color: cs.primary, height: 1)),
                const SizedBox(width: 8),
                Text('gemmes', style: t.titleMedium),
              ]),
              const SizedBox(height: 8),
              Text(p.grade.name, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text(p.grade.blurb, style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
              const SizedBox(height: 12),
              GradeBar(p),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          stat(Icons.menu_book_outlined, '${r.poems}', 'poème${r.poems > 1 ? 's' : ''}'),
          stat(Icons.local_fire_department_outlined, '${r.streak}', 'jour${r.streak > 1 ? 's' : ''} de suite'),
          stat(Icons.record_voice_over_outlined, '${r.reviewsWeek}', 'récitations / 7 j'),
          stat(Icons.format_align_left, '${r.verses}', 'vers'),
        ]),
        if (detail != null && detail!.daysActive > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('${detail!.daysActive} jour${detail!.daysActive > 1 ? 's' : ''} d\'activité sur le serveur.', style: t.bodyMedium?.copyWith(color: cs.secondary)),
          ),
        if (loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Expanded(child: Text(error!, style: TextStyle(color: cs.error))),
              TextButton(onPressed: _load, child: const Text('Réessayer')),
            ]),
          ),
        if (context.watch<AppState>().social != null && !me)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.send_outlined),
              label: Text('Suggérer un poème à ${r.pseudo}'),
              onPressed: () => suggestPoemFromFriend(context, r.pseudo),
            ),
          ),
        if (detail != null && detail!.poems != null) ...[
          const SectionHeader('Ses poèmes'),
          if (!detail!.poemsShared)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                detail!.poems!.isEmpty
                    ? "${r.pseudo} utilise une ancienne version de l'appli : la liste de ses poèmes (dont ceux « à apprendre ») n'est pas encore partagée."
                    : "${r.pseudo} utilise une ancienne version de l'appli : seuls les poèmes appris ou déjà connus sont connus du serveur, pas ceux « à apprendre ».",
                style: t.bodyLarge?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic),
              ),
            )
          else if (detail!.poems!.isEmpty)
            Text("Aucun poème dans sa liste pour l'instant.", style: t.bodyLarge),
          for (final x in detail!.poems!)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                    x.status == 'queued' ? Icons.hourglass_top : x.status == 'known' ? Icons.bookmark_added_outlined : Icons.auto_stories,
                    color: cs.primary,
                  ),
                  title: Text(x.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text([if (x.poet.isNotEmpty) x.poet, poemStatusLabel(x.status)].join(' · ')),
                ),
              ),
            ),
        ],
        const SectionHeader('Derniers poèmes appris'),
        if (recent.isEmpty && !loading) Text("Aucun poème pour l'instant (ou serveur trop ancien pour les détails).", style: t.bodyLarge),
        for (final x in recent)
          Card(
            child: ListTile(
              leading: Icon(x.type == 'known' ? Icons.bookmark_added_outlined : Icons.auto_stories, color: cs.primary),
              title: Text(x.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([if (x.poet.isNotEmpty) x.poet, if (x.type == 'known') 'déjà su', _day(x.day)].join(' · ')),
            ),
          ),
        if (detail != null && detail!.activity.isNotEmpty) ...[
          const SectionHeader('Activité récente'),
          for (final x in detail!.activity)
            ListTile(
              dense: true,
              leading: Icon(x.type == 'review' ? Icons.record_voice_over_outlined : Icons.auto_stories, color: cs.secondary),
              title: Text(x.type == 'review' ? 'Récité « ${x.title} »${x.rating == null ? '' : ' (${RatingLabel.of(x.rating!)})'}' : x.type == 'known' ? 'Ajouté (déjà su) « ${x.title} »' : 'Appris « ${x.title} »'),
              subtitle: Text(_day(x.day)),
            ),
        ],
      ]),
    );
  }
}
