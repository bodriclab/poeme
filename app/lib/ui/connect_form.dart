import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/social.dart';
import '../state/app_state.dart';

/// Formulaire pour rejoindre le serveur d'amis (URL + pseudo + code d'invitation).
class ConnectForm extends StatefulWidget {
  final VoidCallback? onConnected;
  const ConnectForm({super.key, this.onConnected});
  @override
  State<ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<ConnectForm> {
  final url = TextEditingController();
  final pseudo = TextEditingController();
  final code = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().settings;
    url.text = s.serverUrl ?? '';
  }

  @override
  void dispose() {
    url.dispose();
    pseudo.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (url.text.trim().isEmpty || pseudo.text.trim().length < 2 || code.text.trim().isEmpty) {
      setState(() => error = "Renseigne l'adresse du serveur, un pseudo (2 caractères minimum) et le code d'invitation.");
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await context.read<AppState>().connect(url.text, pseudo.text, code.text);
      widget.onConnected?.call();
    } on SocialException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Adresse du serveur', hintText: 'http://100.x.y.z:8000 ou http://mon-serveur:8000')),
      const SizedBox(height: 12),
      TextField(controller: pseudo, decoration: const InputDecoration(labelText: 'Ton pseudo')),
      const SizedBox(height: 12),
      TextField(controller: code, decoration: const InputDecoration(labelText: "Code d'invitation")),
      const SizedBox(height: 14),
      if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      FilledButton(onPressed: busy ? null : _go, child: busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Rejoindre')),
    ]);
  }
}
