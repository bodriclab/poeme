import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/social.dart';
import '../state/app_state.dart';

String _fmtDate(String? iso) {
  if (iso == null || iso.isEmpty) return '—';
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} à ${two(d.hour)}:${two(d.minute)}';
}

/// Administration : liste des comptes du serveur et suppression des comptes abandonnés.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  List<AdminUser>? users;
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
    final s = context.read<AppState>().social;
    try {
      if (s == null) throw SocialException("Non connecté au serveur d'amis.");
      final list = await s.adminUsers();
      if (mounted) setState(() => users = list);
    } on SocialException catch (e) {
      if (!mounted) return;
      setState(() {
        users = null;
        error = e.status == 403
            ? "Accès refusé : ce compte n'est pas administrateur."
            : e.status == 404
                ? "Le serveur doit être mis à jour (version 0.3.0) pour l'administration."
                : e.message;
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _delete(AdminUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Supprimer le compte ${u.pseudo} ?'),
        content: const Text('Ses données sur le serveur seront effacées.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final s = context.read<AppState>().social;
    String msg;
    try {
      await s!.adminDeleteUser(u.pseudo);
      msg = 'Compte ${u.pseudo} supprimé.';
    } on SocialException catch (e) {
      msg = e.status == 403 ? "Accès refusé : ce compte n'est pas administrateur." : e.message;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final list = users;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Administration'),
        actions: [IconButton(tooltip: 'Actualiser', icon: const Icon(Icons.refresh), onPressed: loading ? null : _load)],
      ),
      body: loading && list == null && error == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                if (error != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(error!, style: t.bodyLarge?.copyWith(color: cs.error)),
                        const SizedBox(height: 8),
                        OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                      ]),
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${list?.length ?? 0} compte${(list?.length ?? 0) > 1 ? 's' : ''} sur le serveur. Supprimer un compte libère son pseudo et efface ses événements et ses défis.',
                      style: t.bodyLarge?.copyWith(color: cs.secondary),
                    ),
                  ),
                  for (final u in list ?? <AdminUser>[])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Flexible(child: Text(u.pseudo, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                                  if (u.isAdmin) ...[
                                    const SizedBox(width: 8),
                                    Chip(label: const Text('administrateur'), visualDensity: VisualDensity.compact),
                                  ],
                                ]),
                                const SizedBox(height: 4),
                                Text('Créé le ${_fmtDate(u.createdAt)}', style: t.bodyMedium),
                                Text('Dernière activité : ${u.lastActivity == null ? 'aucune' : _fmtDate(u.lastActivity)}', style: t.bodyMedium),
                                Text('${u.poems} poème${u.poems > 1 ? 's' : ''} · ${u.score.round()} points', style: t.bodyMedium?.copyWith(color: cs.secondary)),
                              ]),
                            ),
                            if (!u.isAdmin)
                              IconButton(
                                tooltip: 'Supprimer ${u.pseudo}',
                                icon: Icon(Icons.delete_outline, color: cs.error),
                                onPressed: () => _delete(u),
                              ),
                          ]),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
    );
  }
}
