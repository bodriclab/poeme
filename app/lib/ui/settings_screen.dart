import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'admin_screen.dart';
import 'connect_form.dart';
import 'import_screen.dart';
import 'update_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String version = '';
  String? updateMsg;
  bool checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().refreshSocialExtras();
    });
    PackageInfo.fromPlatform().then((p) => mounted ? setState(() => version = p.version) : null);
  }

  String two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final s = st.settings;
    final t = Theme.of(context).textTheme;
    Widget header(String x) => Padding(padding: const EdgeInsets.fromLTRB(16, 22, 16, 4), child: Text(x, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary)));

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(children: [
        header('Rappel quotidien'),
        SwitchListTile(
          title: const Text('Notification du matin'),
          subtitle: const Text('Liste des poèmes à réciter aujourd\'hui'),
          value: s.notifications,
          onChanged: (v) async {
            if (v) {
              try {
                await st.notifier?.requestPermission();
              } catch (_) {}
            }
            st.updateSettings((x) => x.notifications = v);
          },
        ),
        ListTile(
          title: const Text('Heure du rappel'),
          trailing: Text('${two(s.reminderHour)}:${two(s.reminderMinute)}', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          onTap: () async {
            final r = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute), helpText: 'Heure du rappel');
            if (r != null) {
              try {
                await st.notifier?.requestPermission();
              } catch (_) {}
              st.updateSettings((x) {
                x.reminderHour = r.hour;
                x.reminderMinute = r.minute;
              });
            }
          },
        ),
        ListTile(
          title: const Text('Envoyer une notification de test'),
          leading: const Icon(Icons.notifications_active_outlined),
          onTap: () async {
            final ok = await st.notifier?.requestPermission() ?? false;
            if (ok) {
              await st.notifier?.showNow('Poème', 'Voici à quoi ressemblera ton rappel du matin.');
            } else if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Les notifications sont désactivées pour Poème dans les réglages Android.')));
            }
          },
        ),
        header('Apprentissage'),
        ListTile(
          title: const Text('Un nouveau poème tous les…'),
          subtitle: Slider(value: s.newPoemEveryDays.toDouble(), min: 1, max: 30, divisions: 29, label: '${s.newPoemEveryDays} j', onChanged: (v) => st.updateSettings((x) => x.newPoemEveryDays = v.round())),
          trailing: Text('${s.newPoemEveryDays} j', style: t.titleMedium),
        ),
        ListTile(
          title: const Text('Récitations visées par jour'),
          subtitle: const Text("Sert à étaler les révisions pour qu'elles ne tombent pas toutes en même temps"),
          trailing: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2')), ButtonSegment(value: 3, label: Text('3'))],
            selected: {s.perDay},
            onSelectionChanged: (v) => st.updateSettings((x) => x.perDay = v.first),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.playlist_add_check),
          title: const Text('Ajouter des poèmes que je connais déjà'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
        ),
        header('Apparence'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'system', label: Text('Auto')), ButtonSegment(value: 'light', label: Text('Clair')), ButtonSegment(value: 'dark', label: Text('Sombre'))],
            selected: {s.themeMode},
            onSelectionChanged: (v) => st.updateSettings((x) => x.themeMode = v.first),
          ),
        ),
        header("Serveur d'amis"),
        if (st.social == null)
          const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 8), child: ConnectForm())
        else ...[
          ListTile(title: Text('Connecté : ${s.pseudo}'), subtitle: Text(s.serverUrl ?? '')),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('Synchroniser maintenant'),
            subtitle: Text(st.syncError ?? (st.lastSync != null ? 'Dernière synchro : ${two(st.lastSync!.hour)}:${two(st.lastSync!.minute)}' : 'Pas encore synchronisé')),
            onTap: () => st.syncNow(),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Se déconnecter du serveur'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Se déconnecter ?'),
                  content: const Text('Tes poèmes restent sur ton téléphone. Tu pourras rejoindre à nouveau le serveur avec un code.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Se déconnecter'))],
                ),
              );
              if (ok == true) await st.disconnect();
            },
          ),
        ],
        if (st.social != null && st.isAdmin == true) ...[
          header('Administration'),
          ListTile(
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Administration'),
            subtitle: const Text('Voir les comptes du serveur et supprimer un compte abandonné'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminScreen())),
          ),
        ],
        header('Texte des poèmes'),
        SwitchListTile(
          title: const Text('Orthographe moderne'),
          subtitle: const Text("Modernise l'orthographe ancienne des poèmes d'avant 1835 (celuy → celui, estoit → était…). L'original reste disponible dans la fiche du poème."),
          value: s.modernSpelling,
          onChanged: (v) => st.updateSettings((x) => x.modernSpelling = v),
        ),
        header('Application'),
        ListTile(
          leading: const Icon(Icons.system_update_alt),
          title: Text('Version $version'),
          subtitle: Text(updateMsg ?? (st.availableUpdate != null ? 'Version ${st.availableUpdate!.version} disponible' : 'Appuie pour chercher une mise à jour')),
          trailing: checking ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : null,
          onTap: checking
              ? null
              : () async {
                  setState(() {
                    checking = true;
                    updateMsg = null;
                  });
                  await st.checkForUpdate();
                  if (!mounted) return;
                  setState(() {
                    checking = false;
                    updateMsg = st.availableUpdate == null ? 'Tu as la dernière version.' : null;
                  });
                  if (st.availableUpdate != null && context.mounted) showUpdateDialog(context);
                },
        ),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Textes : Wikisource (CC BY-SA)'),
          subtitle: Text("Les poèmes viennent de fr.wikisource.org. Les commentaires sont générés par IA et peuvent contenir des erreurs."),
        ),
        const SizedBox(height: 30),
      ]),
    );
  }
}
