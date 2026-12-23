import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../services/social.dart';
import '../state/app_state.dart';
import 'connect_form.dart';
import 'friend_detail.dart';
import 'gems.dart';
import 'widgets.dart';

class FriendsScreen extends StatelessWidget {
  const FriendsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    if (st.social == null) {
      final t = Theme.of(context).textTheme;
      return Scaffold(
        appBar: AppBar(title: const Text('Amis')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text('Apprends avec tes amis', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text("Rejoins le serveur d'un ami (via Tailscale) pour voir qui a appris quoi, la série de jours, le classement et lancer des défis. L'appli marche très bien sans : c'est facultatif.", style: t.bodyLarge),
          const SizedBox(height: 18),
          const ConnectForm(),
        ]),
      );
    }
    return const _Connected();
  }
}

class _Connected extends StatefulWidget {
  const _Connected();
  @override
  State<_Connected> createState() => _ConnectedState();
}

class _ConnectedState extends State<_Connected> {
  String tab = 'board';
  bool byPoems = false;
  List<FriendRow>? board;
  List<FeedItem>? feed;
  List<ChallengeItem>? challenges;
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final st = context.read<AppState>();
    final s = st.social;
    if (s == null) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await st.syncNow();
      final r = await Future.wait([s.leaderboard(), s.feed(), s.challenges()]);
      if (!mounted) return;
      setState(() {
        board = r[0] as List<FriendRow>;
        feed = r[1] as List<FeedItem>;
        challenges = r[2] as List<ChallengeItem>;
      });
    } on SocialException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Amis'), actions: [IconButton(tooltip: 'Actualiser', icon: const Icon(Icons.refresh), onPressed: loading ? null : _load)]),
      floatingActionButton: tab == 'challenges' && (board?.length ?? 0) > 1
          ? FloatingActionButton.extended(onPressed: () => _newChallenge(context), icon: const Icon(Icons.sports_score), label: const Text('Défier un ami'))
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 90), children: [
          Text('Connecté en tant que ${st.settings.pseudo}', style: t.titleMedium),
          if (st.syncError != null || error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Icon(Icons.cloud_off, size: 18, color: cs.error),
                const SizedBox(width: 6),
                Expanded(child: Text(error ?? st.syncError!, style: TextStyle(color: cs.error))),
              ]),
            ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'board', label: Text('Classement')), ButtonSegment(value: 'feed', label: Text('Activité')), ButtonSegment(value: 'challenges', label: Text('Défis'))],
            selected: {tab},
            onSelectionChanged: (s) => setState(() => tab = s.first),
          ),
          if (loading && board == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          if (tab == 'board') ..._board(context, st),
          if (tab == 'feed') ..._suggestions(context),
          if (tab == 'feed') ..._feed(context),
          if (tab == 'challenges') ..._challenges(context),
        ]),
      ),
    );
  }

  List<Widget> _board(BuildContext context, AppState st) {
    final b = board;
    if (b == null) return [];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final rows = [...b]..sort((x, y) => byPoems ? (y.poems != x.poems ? y.poems.compareTo(x.poems) : y.gems.compareTo(x.gems)) : y.gems.compareTo(x.gems));
    return [
      const SizedBox(height: 8),
      Row(children: [
        const Text('Trier par :'),
        const SizedBox(width: 8),
        ChoiceChip(label: const Text('Gemmes'), selected: !byPoems, onSelected: (_) => setState(() => byPoems = false)),
        const SizedBox(width: 8),
        ChoiceChip(label: const Text('Poèmes'), selected: byPoems, onSelected: (_) => setState(() => byPoems = true)),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            color: rows[i].pseudo == st.settings.pseudo ? cs.primary.withValues(alpha: 0.10) : null,
            child: InkWell(
             borderRadius: BorderRadius.circular(14),
             onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FriendDetailScreen(row: rows[i]))),
             child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                SizedBox(width: 34, child: Text('${i + 1}', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: i == 0 ? cs.primary : cs.secondary))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(rows[i].pseudo + (rows[i].pseudo == st.settings.pseudo ? ' (toi)' : ''), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text(rows[i].grade.name, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700, color: cs.primary)),
                    Text('${rows[i].poems} poème${rows[i].poems > 1 ? 's' : ''} · ${rows[i].streak} j de suite · ${rows[i].reviewsWeek} récitations / 7 j', style: t.bodyMedium?.copyWith(color: cs.secondary)),
                    if (rows[i].recent.isNotEmpty) Text('Dernier : « ${rows[i].recent.first.title} »', style: t.bodySmall?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
                GemCount(rows[i].gems, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.primary), iconSize: 22),
                const Icon(Icons.chevron_right),
              ]),
             ),
            ),
          ),
        ),
      if (rows.length == 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text("Tu es seul pour l'instant. Donne le code d'invitation à tes amis : voir ci-dessous.", style: t.bodyLarge),
        ),
      const SectionTitle('Inviter un ami'),
      FutureBuilder<Map<String, dynamic>>(
        future: st.social!.me(),
        builder: (c, snap) {
          final code = snap.data?['invite_code'] as String?;
          return Card(
            child: ListTile(
              title: Text(code == null ? (snap.hasError ? 'Indisponible hors ligne' : '…') : "Code : $code", style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
              subtitle: Text("Adresse : ${st.settings.serverUrl}"),
              trailing: code == null ? null : IconButton(icon: const Icon(Icons.copy), onPressed: () { Clipboard.setData(ClipboardData(text: code)); ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text("Code copié"))); }),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _suggestions(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final received = st.suggestionsReceived;
    final sent = st.suggestionsSent;
    if (received.isEmpty && sent.isEmpty) return [];
    String statusFr(String x) => switch (x) { 'accepted' => 'acceptée', 'declined' => 'refusée', _ => 'en attente' };
    return [
      const SizedBox(height: 8),
      const SectionHeader('Suggestions de poèmes'),
      for (final sg in received)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(text: sg.from, style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: " te suggère « ${sg.poemTitle} »"),
                ])),
                if (sg.poet.isNotEmpty) Text(sg.poet, style: t.bodyMedium?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic)),
                if (sg.pending)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      FilledButton(
                        onPressed: () async {
                          final msg = await st.answerSuggestion(sg, true);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                        },
                        child: const Text('Accepter'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () async {
                          final msg = await st.answerSuggestion(sg, false);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                        },
                        child: const Text('Refuser'),
                      ),
                    ]),
                  )
                else
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text('Suggestion ${statusFr(sg.status)}', style: t.bodyMedium?.copyWith(color: cs.secondary))),
              ]),
            ),
          ),
        ),
      for (final sg in sent)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: ListTile(
            dense: true,
            leading: Icon(Icons.send_outlined, color: cs.secondary),
            title: Text("Tu as suggéré « ${sg.poemTitle} » à ${sg.to}"),
            subtitle: Text('Suggestion ${statusFr(sg.status)}'),
          ),
        ),
    ];
  }

  List<Widget> _feed(BuildContext context) {
    final f = feed;
    if (f == null) return [];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (f.isEmpty) return [const Padding(padding: EdgeInsets.all(24), child: Text("Rien pour l'instant."))];
    return [
      const SizedBox(height: 8),
      for (final i in f)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: ListTile(
              leading: Icon(i.type == 'learned' ? Icons.auto_stories : Icons.record_voice_over_outlined, color: cs.primary),
              title: Text.rich(TextSpan(children: [
                TextSpan(text: i.pseudo, style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: i.type == 'learned' ? ' a appris « ${i.poemTitle} »' : ' a récité « ${i.poemTitle} »${i.rating == null ? '' : ' (${RatingLabel.of(i.rating!)})'}'),
              ])),
              subtitle: Text([if (i.poet.isNotEmpty) i.poet, dateLongue(parseYmd(i.day))].join(' · '), style: t.bodyMedium),
            ),
          ),
        ),
    ];
  }

  List<Widget> _challenges(BuildContext context) {
    final c = challenges;
    if (c == null) return [];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final me = context.read<AppState>().settings.pseudo;
    if (c.isEmpty) return [const Padding(padding: EdgeInsets.all(24), child: Text("Aucun défi. Lance-en un avec le bouton « Défier un ami ».", style: TextStyle(fontSize: 18)))];
    return [
      const SizedBox(height: 8),
      for (final ch in c)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  ch.kind == 'learn_poem'
                      ? '${ch.from == me ? 'Tu défies ${ch.to}' : '${ch.from} te défie'} : apprendre « ${ch.poemTitle} » en ${ch.days} jour${ch.days > 1 ? 's' : ''}'
                      : '${ch.from == me ? 'Tu défies ${ch.to}' : '${ch.from} te défie'} : le plus de récitations en ${ch.days} jour${ch.days > 1 ? 's' : ''}',
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(_statusText(ch, me), style: t.bodyLarge?.copyWith(color: cs.secondary)),
                if (ch.progress.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(ch.progress.entries.map((e) => ch.kind == 'learn_poem' ? '${e.key} : ${e.value == 1 ? 'appris' : 'pas encore'}' : '${e.key} : ${e.value}').join('   ·   '), style: t.bodyLarge),
                ],
                if (ch.canAnswer)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      Expanded(child: FilledButton(onPressed: () => _answer(ch, true), child: const Text('Relever'))),
                      const SizedBox(width: 10),
                      Expanded(child: OutlinedButton(onPressed: () => _answer(ch, false), child: const Text('Refuser'))),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
    ];
  }

  String _statusText(ChallengeItem ch, String? me) {
    switch (ch.status) {
      case 'pending':
        return ch.canAnswer ? 'En attente de ta réponse' : 'En attente de réponse de ${ch.to}';
      case 'declined':
        return 'Refusé';
      case 'expired':
        return 'Expiré';
      case 'active':
        return 'En cours · encore ${ch.daysLeft} jour${(ch.daysLeft ?? 0) > 1 ? 's' : ''}';
      case 'finished':
        if (ch.winner == null) return 'Terminé · personne ne l\'a relevé';
        if (ch.winner == 'draw') return 'Terminé · égalité';
        return ch.winner == me ? 'Terminé · tu as gagné !' : 'Terminé · ${ch.winner} a gagné';
    }
    return ch.status;
  }

  Future<void> _answer(ChallengeItem ch, bool accept) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<AppState>().social!.answerChallenge(ch.id, accept);
      await _load();
    } on SocialException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _newChallenge(BuildContext context) async {
    final st = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final friends = board!.where((b) => b.pseudo != st.settings.pseudo).map((b) => b.pseudo).toList();
    var to = friends.first;
    var kind = 'learn_poem';
    var days = 7;
    final mine = st.all.toList();
    String? poemId = mine.isNotEmpty ? mine.first.id : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Défier un ami'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DropdownButtonFormField<String>(
                initialValue: to,
                decoration: const InputDecoration(labelText: 'Ami'),
                items: [for (final f in friends) DropdownMenuItem(value: f, child: Text(f))],
                onChanged: (v) => setS(() => to = v!),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: 'learn_poem', label: Text('Apprendre')), ButtonSegment(value: 'most_reviews', label: Text('Plus de révisions'))],
                selected: {kind},
                onSelectionChanged: (s) => setS(() => kind = s.first),
              ),
              if (kind == 'learn_poem') ...[
                const SizedBox(height: 12),
                if (mine.isEmpty)
                  const Text("Ajoute d'abord un poème à ta liste pour pouvoir le proposer.")
                else
                  DropdownButtonFormField<String>(
                    initialValue: poemId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Poème à apprendre'),
                    items: [for (final p in mine) DropdownMenuItem(value: p.id, child: Text(p.title, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => setS(() => poemId = v),
                  ),
              ],
              const SizedBox(height: 12),
              Text('Durée : $days jours'),
              Slider(value: days.toDouble(), min: 1, max: 30, divisions: 29, label: '$days', onChanged: (v) => setS(() => days = v.round())),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: kind == 'learn_poem' && poemId == null ? null : () => Navigator.pop(ctx, true), child: const Text('Lancer le défi')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final p = poemId == null ? null : st.poem(poemId!);
      await st.social!.createChallenge(
        to: to,
        kind: kind,
        days: days,
        poemKey: kind == 'learn_poem' ? p?.id : null,
        poemTitle: kind == 'learn_poem' ? p?.title : null,
        poet: kind == 'learn_poem' ? p?.poet : null,
      );
      await _load();
      messenger.showSnackBar(SnackBar(content: Text('Défi envoyé à $to')));
    } on SocialException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class RatingLabel {
  static String of(String code) => switch (code) { 'rate' => 'raté', 'difficile' => 'difficile', 'bien' => 'bien', 'parfait' => 'parfait', _ => code };
}
