import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

Future<void> showUpdateDialog(BuildContext context) {
  return showDialog(context: context, barrierDismissible: false, builder: (_) => const _UpdateDialog());
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog();
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? progress;
  String? error;
  String? path;
  bool needPermission = false;

  Future<void> _go(AppState st) async {
    final u = st.availableUpdate!;
    final up = st.updater!;
    setState(() {
      error = null;
      needPermission = false;
    });
    try {
      if (path == null) {
        setState(() => progress = 0);
        path = await up.download(u, (p) {
          if (mounted) setState(() => progress = p);
        });
      }
      final r = await up.install(path!);
      if (r == 'permission') {
        setState(() {
          needPermission = true;
          progress = null;
        });
      } else if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      setState(() {
        error = 'Échec : $e';
        progress = null;
        path = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final u = st.availableUpdate;
    if (u == null) return const SizedBox.shrink();
    return AlertDialog(
      title: Text('Version ${u.version}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (u.notes.trim().isNotEmpty) Text(u.notes.trim(), maxLines: 10, overflow: TextOverflow.ellipsis),
          if (u.size > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Taille : ${(u.size / 1048576).toStringAsFixed(1)} Mo')),
          if (progress != null) ...[const SizedBox(height: 14), LinearProgressIndicator(value: progress), const SizedBox(height: 6), Text('Téléchargement… ${((progress ?? 0) * 100).round()} %')],
          if (needPermission) ...[
            const SizedBox(height: 14),
            const Text("Android demande d'autoriser Poème à installer des applications. Active l'option dans la page qui s'ouvre, reviens ici, puis appuie à nouveau sur « Installer »."),
            TextButton(onPressed: () => st.updater!.openInstallSettings(), child: const Text("Ouvrir l'autorisation")),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]),
      ),
      actions: [
        TextButton(onPressed: progress != null ? null : () => Navigator.pop(context), child: const Text('Plus tard')),
        FilledButton(
          onPressed: progress != null ? null : () => _go(st),
          child: Text(needPermission ? 'Installer' : path != null ? 'Installer' : 'Mettre à jour'),
        ),
      ],
    );
  }
}
