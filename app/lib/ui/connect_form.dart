import 'dart:async';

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
  // Champs partagés (AppState) : même contenu dans l'onboarding, Amis et Réglages, enregistré dès la frappe.
  TextEditingController get url => context.read<AppState>().connectUrl;
  TextEditingController get pseudo => context.read<AppState>().connectPseudo;
  TextEditingController get code => context.read<AppState>().connectCode;
  bool busy = false;
  bool testing = false;
  String? error;
  String? info;

  /// Vérifie seulement que le serveur répond (sans créer de compte).
  Future<void> _test() async {
    if (url.text.trim().isEmpty) {
      setState(() {
        error = "Saisis d'abord l'adresse du serveur (ex. http://100.64.0.1:8000).";
        info = null;
      });
      return;
    }
    setState(() {
      testing = true;
      error = null;
      info = null;
    });
    try {
      final h = await SocialClient(baseUrl: normalizeServerUrl(url.text)).health();
      final st = mounted ? context.read<AppState>() : null;
      if (st != null) {
        st.settings.draftUrl = url.text;
        unawaited(st.saveNow()); // adresse conservée dès qu'un test réussit
      }
      if (mounted) setState(() => info = 'Serveur joignable ✓ (version ${h['version'] ?? '?'}, commentaires IA : ${h['ai'] == true ? 'oui' : 'non'})');
    } on SocialException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = "Adresse invalide ou serveur injoignable.");
    } finally {
      if (mounted) setState(() => testing = false);
    }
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
      if (mounted) setState(() => error = e.message.contains('déjà pris') ? 'Ce pseudo est déjà pris sur ce serveur : choisis-en un autre.' : e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Connexion impossible : $e');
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
      if (info != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(info!, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700))),
      OutlinedButton.icon(
        onPressed: testing || busy ? null : _test,
        icon: testing ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wifi_tethering),
        label: const Text('Tester la connexion'),
      ),
      const SizedBox(height: 8),
      FilledButton(onPressed: busy ? null : _go, child: busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Rejoindre')),
    ]);
  }
}
