import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/poem_parser.dart';
import '../services/social.dart';
import '../state/app_state.dart';

/// Choisit un ami à qui suggérer le poème [poemKey].
Future<void> suggestPoemToFriend(BuildContext context, {required String poemKey, required String title, String poet = '', String collection = ''}) async {
  final st = context.read<AppState>();
  final s = st.social;
  if (s == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Connecte-toi au serveur d'amis pour suggérer un poème.")));
    return;
  }
  List<FriendRow> friends;
  try {
    friends = (await s.leaderboard()).where((f) => f.pseudo.toLowerCase() != (st.settings.pseudo ?? '').toLowerCase()).toList();
  } on SocialException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    return;
  }
  if (!context.mounted) return;
  final to = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Suggérer « $title » à…', style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (friends.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text("Aucun ami sur le serveur pour l'instant.")),
        for (final f in friends)
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(f.pseudo),
            onTap: () => Navigator.pop(c, f.pseudo),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (to == null || !context.mounted) return;
  final msg = await st.suggestPoemTo(to, poemKey: poemKey, title: title, poet: poet, collection: collection);
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Depuis la fiche d'un ami : choisir un poème à lui suggérer (parmi mes poèmes, sinon parmi les suggestions du moment).
Future<void> suggestPoemFromFriend(BuildContext context, String friend) async {
  final st = context.read<AppState>();
  final mine = st.poems.values.toList()..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  final cards = st.suggestionCards;
  final choice = await showModalBottomSheet<(String, String, String, String)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Suggérer un poème à $friend', style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (mine.isEmpty && cards.isEmpty)
            const Padding(padding: EdgeInsets.all(20), child: Text("Ajoute d'abord un poème, ou ouvre la fiche d'un poème et utilise « Suggérer à un ami ».")),
          if (mine.isNotEmpty) const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 4), child: Text('Mes poèmes')),
          for (final p in mine)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(p.title),
              subtitle: Text(p.poet),
              onTap: () => Navigator.pop(c, (p.id, p.title, p.poet, p.collection)),
            ),
          if (cards.isNotEmpty) const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 4), child: Text('Suggestions du moment')),
          for (final ParsedPoem p in cards)
            if (!st.poems.containsKey(p.page))
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: Text(p.title),
                subtitle: Text(p.poet),
                onTap: () => Navigator.pop(c, (p.page, p.title, p.poet, p.collection)),
              ),
          const SizedBox(height: 8),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final msg = await st.suggestPoemTo(friend, poemKey: choice.$1, title: choice.$2, poet: choice.$3, collection: choice.$4);
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}
