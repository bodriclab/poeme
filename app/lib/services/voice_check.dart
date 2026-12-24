import 'package:flutter/services.dart';

/// Accès à la vérification vocale native (Vosk hors ligne, même chaîne que Poème Voix 0.1.3).
class VoiceCheck {
  static const _ch = MethodChannel('poeme/voix');

  /// Charge le modèle en arrière-plan (première fois : copie depuis l'APK).
  static Future<void> prepare() async {
    try {
      await _ch.invokeMethod('prepare');
    } catch (_) {}
  }

  static Future<bool> requestPermission() async => (await _ch.invokeMethod<bool>('requestPermission')) ?? false;

  static Future<void> start() => _ch.invokeMethod('start');

  static Future<void> cancel() async {
    try {
      await _ch.invokeMethod('cancel');
    } catch (_) {}
  }

  /// Arrête l'enregistrement et analyse la récitation par rapport aux vers [lines].
  static Future<VoiceResult> stop(List<String> lines) async {
    final m = await _ch.invokeMapMethod<String, dynamic>('stop', {'lines': lines});
    return VoiceResult.fromMap(m ?? const {});
  }
}

class VoiceWord {
  final int line;
  final String before, core, after, state;
  final List<String> heard, extraBefore;
  VoiceWord.fromMap(Map m)
      : line = m['line'] as int,
        before = m['before'] as String,
        core = m['core'] as String,
        after = m['after'] as String,
        state = m['state'] as String,
        heard = (m['heard'] as List).cast<String>(),
        extraBefore = (m['extraBefore'] as List).cast<String>();
}

class VoiceResult {
  final bool empty;
  final String guided, free;
  final int correct, wrong, missing, extra, notRecited, evaluated, total, unchecked;
  final List<String> extraEnd;
  final List<VoiceWord> words;

  VoiceResult.fromMap(Map m)
      : empty = m['empty'] == true,
        guided = (m['guided'] as String?) ?? '',
        free = (m['free'] as String?) ?? '',
        correct = (m['correct'] as int?) ?? 0,
        wrong = (m['wrong'] as int?) ?? 0,
        missing = (m['missing'] as int?) ?? 0,
        extra = (m['extra'] as int?) ?? 0,
        notRecited = (m['notRecited'] as int?) ?? 0,
        evaluated = (m['evaluated'] as int?) ?? 0,
        total = (m['total'] as int?) ?? 0,
        unchecked = (m['unchecked'] as int?) ?? 0,
        extraEnd = ((m['extraEnd'] as List?) ?? const []).cast<String>(),
        words = ((m['words'] as List?) ?? const []).map((w) => VoiceWord.fromMap(w as Map)).toList();

  int get errors => wrong + missing + extra;
}
