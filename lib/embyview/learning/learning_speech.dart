import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

typedef SpeechProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
);

/// Offline system text-to-speech (macOS say / Android TextToSpeech).
/// Cancels any ongoing utterance before speaking a new word or sentence.
final class LearningSpeech {
  LearningSpeech({SpeechProcessStarter? startProcess, bool? android})
    : _startProcess = startProcess ?? Process.start,
      _android = android ?? Platform.isAndroid;

  static const _channel = MethodChannel('embyview/learning_speech');
  final bool _android;

  final SpeechProcessStarter _startProcess;
  Process? _active;
  int _token = 0;

  static String? preferredVoiceForLanguage(String? language) {
    if (language == null || language.trim().isEmpty) return null;
    final norm = language.trim().toLowerCase();
    if (norm.startsWith('en')) return 'Samantha';
    if (norm.startsWith('ja') || norm == 'jpn') return 'Kyoko';
    if (norm.startsWith('ko') || norm == 'kor') return 'Yuna';
    if (norm.startsWith('fr') || norm == 'fra' || norm == 'fre')
      return 'Thomas';
    if (norm.startsWith('de') || norm == 'deu' || norm == 'ger') return 'Anna';
    if (norm.startsWith('es') || norm == 'spa') return 'Monica';
    return null;
  }

  Future<void> speak(String text, {String? language}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_android) {
      try {
        await _channel.invokeMethod<void>('speak', {
          'text': trimmed,
          'language': language,
        });
      } catch (_) {}
      return;
    }
    if (!Platform.isMacOS) return;

    await stop();
    final token = ++_token;
    final voice = preferredVoiceForLanguage(language);

    Future<int> run(List<String> args) async {
      final proc = await _startProcess('/usr/bin/say', args);
      if (token != _token) {
        proc.kill();
        return 0;
      }
      _active = proc;
      final code = await proc.exitCode;
      if (identical(_active, proc)) _active = null;
      return code;
    }

    try {
      if (voice != null) {
        final code = await run(['-v', voice, trimmed]);
        if (code == 0 || token != _token) return;
      }
      await run([trimmed]);
    } catch (_) {
      // Offline speech is best-effort.
    }
  }

  Future<void> stop() async {
    _token++;
    if (_android) {
      try {
        await _channel.invokeMethod<void>('stop');
      } catch (_) {}
      return;
    }
    final proc = _active;
    _active = null;
    if (proc != null) {
      try {
        proc.kill();
      } catch (_) {}
    }
  }
}
