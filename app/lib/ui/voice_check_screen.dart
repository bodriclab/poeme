import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/scheduler.dart';
import '../services/voice_check.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// D'où vient la vérification : récitation du jour, ou entraînement sur un poème.
enum VoiceCheckOrigin { recitation, training }

/// Vérification vocale facultative : on récite à voix haute, puis le poème est annoté.
/// L'analyse elle-même n'intervient jamais dans l'auto-évaluation ni dans la planification.
/// Pendant une récitation du jour ([poemId] fourni), l'écran de résultat propose toutefois
/// les mêmes notes qu'après « Voir le texte » : la note choisie est renvoyée à l'écran de récitation.
class VoiceCheckScreen extends StatefulWidget {
  final String title;
  final String poet;
  final List<String> lines;
  final VoiceCheckOrigin origin;

  /// Poème de la récitation du jour, pour proposer la note sur l'écran de résultat.
  final String? poemId;

  /// Morceau récité, le cas échéant (apprentissage par morceaux).
  final int? chunk;
  const VoiceCheckScreen(
      {super.key, required this.title, required this.poet, required this.lines, required this.origin, this.poemId, this.chunk});

  @override
  State<VoiceCheckScreen> createState() => _VoiceCheckScreenState();
}

enum _Phase { idle, recording, analyzing, done, error }

class _VoiceCheckScreenState extends State<VoiceCheckScreen> {
  _Phase phase = _Phase.idle;
  VoiceResult? result;
  String error = '';
  int seconds = 0;
  Timer? timer;

  static const _red = Color(0xFFB3261E);

  @override
  void initState() {
    super.initState();
    VoiceCheck.prepare();
  }

  @override
  void dispose() {
    timer?.cancel();
    if (phase == _Phase.recording) VoiceCheck.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final ok = await VoiceCheck.requestPermission();
      if (!ok) {
        setState(() {
          phase = _Phase.error;
          error = "Il faut autoriser le micro pour écouter ta récitation. Tu peux continuer sans vérification.";
        });
        return;
      }
      await VoiceCheck.start();
      seconds = 0;
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => seconds++));
      setState(() {
        phase = _Phase.recording;
        result = null;
      });
    } on PlatformException catch (e) {
      setState(() {
        phase = _Phase.error;
        error = "Le micro n'a pas pu démarrer (${e.message ?? e.code}).";
      });
    } on MissingPluginException {
      setState(() {
        phase = _Phase.error;
        error = "La vérification vocale n'est disponible que sur Android.";
      });
    }
  }

  Future<void> _stop() async {
    timer?.cancel();
    setState(() => phase = _Phase.analyzing);
    try {
      final r = await VoiceCheck.stop(widget.lines);
      if (!mounted) return;
      setState(() {
        result = r;
        phase = _Phase.done;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        phase = _Phase.error;
        error = "L'analyse a échoué (${e.message ?? e.code}).";
      });
    }
  }

  String get _duration {
    final m = seconds ~/ 60, s = seconds % 60;
    return '$m min ${s.toString().padLeft(2, '0')} s';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final training = widget.origin == VoiceCheckOrigin.training;
    return Scaffold(
      appBar: AppBar(title: Text(training ? 'Me tester' : 'Vérification vocale')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
        Text(widget.title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
        if (widget.poet.isNotEmpty) Text(widget.poet, style: t.titleMedium?.copyWith(color: cs.secondary)),
        const SizedBox(height: 18),
        if (phase != _Phase.done) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  training
                      ? "Récite le poème à voix haute, de mémoire. À la fin, tes éventuelles erreurs seront signalées sur le texte."
                      : "Si tu le souhaites, récite à voix haute : à la fin, tes éventuelles erreurs seront signalées sur le texte.",
                  style: t.titleMedium,
                ),
                const SizedBox(height: 8),
                Text("La reconnaissance se fait sur ton téléphone, sans connexion. Cette vérification est facultative et ne change pas tes révisions.",
                    style: t.bodyMedium?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic)),
                if (phase == _Phase.recording) ...[
                  const SizedBox(height: 16),
                  Row(children: [
                    Icon(Icons.mic, color: cs.primary),
                    const SizedBox(width: 8),
                    Text("J'écoute… $_duration", style: t.titleMedium?.copyWith(color: cs.primary)),
                  ]),
                ],
                if (phase == _Phase.analyzing) ...[
                  const SizedBox(height: 16),
                  Row(children: [
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 12),
                    Expanded(child: Text("Analyse de l'enregistrement…", style: t.titleMedium)),
                  ]),
                ],
                if (phase == _Phase.error) ...[
                  const SizedBox(height: 16),
                  Text(error, style: t.bodyLarge?.copyWith(color: _red)),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 16),
          if (phase == _Phase.idle || phase == _Phase.error)
            FilledButton.icon(icon: const Icon(Icons.mic_none), label: const Text('Commencer la récitation'), onPressed: _start),
          if (phase == _Phase.recording)
            FilledButton.icon(icon: const Icon(Icons.stop), label: const Text('Terminer et vérifier'), onPressed: _stop),
        ] else
          ..._resultView(context),
        if (phase == _Phase.done && !training && widget.poemId != null) ..._ratingSection(context),
        const SizedBox(height: 10),
        if (phase != _Phase.recording && phase != _Phase.analyzing)
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(training ? 'Retour au poème' : 'Revenir à la récitation'),
          ),
      ]),
    );
  }

  /// Mêmes notes, mêmes libellés et même effet que sur l'écran de récitation après « Voir le texte ».
  List<Widget> _ratingSection(BuildContext context) {
    final st = context.watch<AppState>();
    final id = widget.poemId!;
    if (st.poem(id) == null) return const [];
    final t = Theme.of(context).textTheme;
    final ci = widget.chunk;
    final preview = ci == null ? st.previewRatings(id) : st.previewChunkRatings(id, ci);
    return [
      const SizedBox(height: 18),
      const Divider(),
      const SizedBox(height: 14),
      Text('Comment était ta récitation ?', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      for (final r in Rating.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RatingButton(
            rating: r,
            caption: 'Prochaine révision ${relatif(preview[r]!.nextDue, st.today)}',
            onTap: () => Navigator.of(context).pop<Rating>(r),
          ),
        ),
    ];
  }

  List<Widget> _resultView(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final r = result!;
    if (r.empty) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text("Aucun mot n'a été reconnu : le poème n'est pas noté.", style: t.titleMedium?.copyWith(color: _red)),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(icon: const Icon(Icons.refresh), label: const Text('Recommencer'), onPressed: _start),
      ];
    }
    final pct = r.evaluated > 0 ? (100.0 * r.correct / r.evaluated).round() : 0;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              r.errors == 0 ? "Aucune erreur relevée." : "${r.errors} erreur${r.errors > 1 ? 's' : ''} relevée${r.errors > 1 ? 's' : ''}.",
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: r.errors == 0 ? const Color(0xFF4F7A3A) : _red),
            ),
            const SizedBox(height: 6),
            Text("Justes : ${r.correct} / ${r.evaluated} ($pct %)", style: t.bodyLarge),
            Text("Faux : ${r.wrong}   ·   Oubliés : ${r.missing}   ·   En trop : ${r.extra}", style: t.bodyLarge),
            if (r.notRecited > 0)
              Text("Arrêt avant la fin : ${r.notRecited} mots non récités, non comptés.", style: t.bodyMedium?.copyWith(color: cs.secondary)),
            if (r.unchecked > 0)
              Text("${r.unchecked} mot${r.unchecked > 1 ? 's' : ''} non vérifiable${r.unchecked > 1 ? 's' : ''} (absent${r.unchecked > 1 ? 's' : ''} du vocabulaire du modèle).",
                  style: t.bodyMedium?.copyWith(color: cs.secondary)),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      _AnnotatedPoem(lines: widget.lines, result: r),
      const SizedBox(height: 8),
      Text(
        "En rouge : mot faux (souligné), oublié (barré) ou en trop (entre crochets). En gris : pas encore récité, ou mot non vérifiable.",
        style: t.bodySmall?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic),
      ),
      const SizedBox(height: 12),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('Ce qui a été entendu', style: t.titleMedium),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Texte reconnu (guidé par le poème) :', style: t.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: cs.secondary)),
                Text(r.guided.isEmpty ? '(rien)' : r.guided, style: t.bodyLarge),
                const SizedBox(height: 6),
                Text('Transcription libre :', style: t.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: cs.secondary)),
                Text(r.free.isEmpty ? '(rien)' : r.free, style: t.bodyLarge),
              ]),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(icon: const Icon(Icons.refresh), label: const Text('Recommencer'), onPressed: _start),
    ];
  }
}

/// Le poème vers par vers, les mots colorés selon le résultat (même convention que Poème Voix).
class _AnnotatedPoem extends StatelessWidget {
  final List<String> lines;
  final VoiceResult result;
  const _AnnotatedPoem({required this.lines, required this.result});

  static const _red = Color(0xFFB3261E);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final grey = dark ? const Color(0xFF8C7F68) : const Color(0xFF9A8C74);
    final base = Theme.of(context).textTheme.bodyLarge!.copyWith(fontSize: 20, height: 1.45);
    final words = result.words;

    TextSpan extra(List<String> xs) => TextSpan(
          text: ' [${xs.join(' ')}] ',
          style: base.copyWith(color: _red, fontStyle: FontStyle.italic, fontSize: 17),
        );

    final children = <Widget>[];
    var wi = 0;
    for (var li = 0; li < lines.length; li++) {
      if (lines[li].trim().isEmpty) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 18));
        continue;
      }
      final spans = <InlineSpan>[];
      while (wi < words.length && words[wi].line == li) {
        final w = words[wi];
        if (w.extraBefore.isNotEmpty) spans.add(extra(w.extraBefore));
        spans.add(TextSpan(text: w.before));
        TextStyle st;
        switch (w.state) {
          case 'WRONG':
            st = base.copyWith(color: _red, decoration: TextDecoration.underline, decorationColor: _red, decorationThickness: 2);
          case 'MISSING':
            st = base.copyWith(color: _red, decoration: TextDecoration.lineThrough, decorationColor: _red, decorationThickness: 2);
          case 'PENDING':
          case 'NOT_RECITED':
          case 'UNCHECKED':
            st = base.copyWith(color: grey);
          default:
            st = base.copyWith(color: cs.onSurface);
        }
        spans.add(TextSpan(text: w.core, style: st));
        spans.add(TextSpan(text: w.after));
        wi++;
      }
      children.add(Text.rich(TextSpan(style: base, children: spans)));
    }
    if (result.extraEnd.isNotEmpty) {
      children.add(Text.rich(TextSpan(style: base, children: [extra(result.extraEnd)])));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}
