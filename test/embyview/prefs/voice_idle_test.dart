import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/prefs/account_idle.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/prefs/speech_voice_input.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _Speech extends Fake implements SpeechToText {
  bool permitted = true, available = true;
  int cancels = 0, stops = 0;
  SpeechResultListener? result;
  SpeechSoundLevelChange? level;
  @override
  SpeechErrorListener? errorListener;
  @override
  SpeechStatusListener? statusListener;
  String? locale;
  Future<List<LocaleName>>? localeResponse;
  @override
  Future<bool> get hasPermission async => permitted;
  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    expect(finalTimeout, lessThanOrEqualTo(const Duration(milliseconds: 50)));
    errorListener = onError;
    statusListener = onStatus;
    return permitted && available;
  }

  @override
  Future<List<LocaleName>> locales() async {
    if (localeResponse != null) return await localeResponse!;
    return [LocaleName('zh-CN', '中文'), LocaleName('en-US', 'English')];
  }

  @override
  Future<void> listen({
    SpeechResultListener? onResult,
    Duration? listenFor,
    Duration? pauseFor,
    String? localeId,
    SpeechSoundLevelChange? onSoundLevelChange,
    dynamic cancelOnError = false,
    dynamic partialResults = true,
    dynamic onDevice = false,
    ListenMode listenMode = ListenMode.confirmation,
    dynamic sampleRate = 0,
    SpeechListenOptions? listenOptions,
  }) async {
    locale = listenOptions?.localeId ?? localeId;
    result = onResult;
    level = onSoundLevelChange;
    statusListener?.call(SpeechToText.listeningStatus);
  }

  @override
  Future<void> cancel() async {
    ++cancels;
  }

  @override
  Future<void> stop() async {
    ++stops;
  }
}

SpeechRecognitionResult _result(String text, bool finalResult) =>
    SpeechRecognitionResult.init([
      SpeechRecognitionWords(text, null, 1),
    ], finalResult ? ResultType.finalResult : ResultType.partial);

class _Prefs extends Fake implements EmbyViewPreferences {
  _Prefs(this.current);
  @override
  LocalPreferences current;
  final events = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  Stream<LocalPreferences> get changes => events.stream;
  @override
  Future<void> update(LocalPreferences value) async {
    current = value;
    events.add(value);
  }
}

class _Theme extends Fake implements ImmersionPlayback {
  int stops = 0;
  @override
  Future<void> stop() async {
    ++stops;
  }
}

class _Session extends Fake implements PlaybackSession {
  final events = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  @override
  Stream<PlaybackSnapshot> get changes => events.stream;
  void phase(PlaybackPhase value) => events.add(
    PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'film'),
      phase: value,
    ),
  );
  @override
  Future<void> close() => events.close();
}

class _Accounts extends Fake implements EmbyViewAccounts {
  @override
  AccountSnapshot snapshot = const AccountSnapshot(
    phase: AccountPhase.signedOut,
  );
  final events = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override
  Stream<AccountSnapshot> get changes => events.stream;
  void emit(AccountSnapshot value) {
    snapshot = value;
    events.add(value);
  }

  void signInAs(String id) => emit(
    AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: AccountProfile(id: id, displayName: id),
      sessionId: id,
    ),
  );
}

class _Data extends Fake implements EmbyViewData {}

class _Playback extends Fake implements EmbyViewPlayback {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('C1.24 actual plugin adapter selects locales, preserves revision and ignores stale callbacks', () async {
    final speech = _Speech();
    final theme = _Theme();
    final voice = SpeechVoiceInput(speech: speech, beforeStart: theme.stop);
    expect((await voice.locales()).map((l) => l.id), ['zh-CN', 'en-US']);
    await voice.start(localeId: 'zh-CN');
    expect(theme.stops, 1);
    expect(speech.locale, 'zh-CN');
    final revision = voice.snapshot.revision;
    final oldResult = speech.result!;
    final oldLevel = speech.level!;
    final oldError = speech.errorListener!;
    final oldStatus = speech.statusListener!;
    oldResult(_result('星', false));
    oldLevel(100);
    expect(voice.snapshot.partialText, '星');
    expect(voice.snapshot.soundLevel, 1);
    await voice.stop();
    expect(voice.snapshot.phase, VoicePhase.finishing);
    expect(speech.stops, 1);
    oldStatus(SpeechToText.doneStatus);
    expect(voice.snapshot.phase, VoicePhase.finishing);
    oldResult(_result('星际穿越', true));
    expect(voice.snapshot.finalText, '星际穿越');
    expect(voice.snapshot.revision, revision);
    expect(voice.snapshot.phase, VoicePhase.completed);
    await voice.start(localeId: 'en-US');
    expect(speech.locale, 'en-US');
    oldResult(_result('late old words', true));
    oldLevel(9);
    oldError(SpeechRecognitionError('error_no_match', true));
    oldStatus(SpeechToText.doneStatus);
    expect(voice.snapshot.revision, greaterThan(revision));
    expect(voice.snapshot.phase, VoicePhase.listening);
    expect(voice.snapshot.finalText, isNull);
    expect(voice.snapshot.soundLevel, isNull);
    speech.result!(_result('hello', true));
    expect(voice.snapshot.finalText, 'hello');
    await voice.start();
    final cancelledResult = speech.result!;
    await voice.cancel();
    cancelledResult(_result('late', true));
    expect(voice.snapshot.phase, VoicePhase.idle);
    expect(voice.snapshot.finalText, isNull);
    await voice.close();
  });

  test(
    'C1.24 permission, no service and no recognition are distinguishable',
    () async {
      final speech = _Speech()..permitted = false;
      final voice = SpeechVoiceInput(speech: speech);
      await voice.start();
      expect(voice.snapshot.failureKind, VoiceFailureKind.permissionDenied);
      speech.permitted = true;
      speech.available = false;
      await voice.start();
      expect(voice.snapshot.failureKind, VoiceFailureKind.unavailable);
      speech.available = true;
      await voice.start();
      speech.errorListener!(SpeechRecognitionError('error_no_match', true));
      expect(voice.snapshot.failureKind, VoiceFailureKind.recognitionFailed);
      expect(voice.snapshot.failure?.reason, isNotEmpty);
      await voice.close();
    },
  );

  test('C1.25 idle lifetime covers opening, buffering, pause, modal, voice and session replacement', () {
    fakeAsync((time) {
      final prefs = _Prefs(
        const LocalPreferences(screensaverDelay: Duration(seconds: 5)),
      );
      final voice = SpeechVoiceInput(speech: _Speech());
      final theme = _Theme();
      final idle = AccountIdleService(
        preferences: prefs,
        onIdle: theme.stop,
        voice: voice,
      );
      time.elapse(const Duration(seconds: 5));
      expect(idle.snapshot.isIdle, isTrue);
      expect(theme.stops, 1);
      idle.activity();
      expect(idle.snapshot.isIdle, isFalse);
      final session = _Session();
      idle.watchPlayback(session);
      expect(idle.snapshot.blockers, {IdleBlock.playback});
      for (final phase in [
        PlaybackPhase.preparing,
        PlaybackPhase.opening,
        PlaybackPhase.buffering,
        PlaybackPhase.paused,
        PlaybackPhase.playing,
      ]) {
        session.phase(phase);
        time.elapse(const Duration(seconds: 6));
        expect(idle.snapshot.isIdle, isFalse, reason: phase.name);
      }
      final replacement = _Session();
      idle.watchPlayback(replacement);
      unawaited(session.close());
      time.flushMicrotasks();
      expect(idle.snapshot.blockers, {IdleBlock.playback});
      unawaited(replacement.close());
      time.flushMicrotasks();
      time.elapse(const Duration(seconds: 4));
      expect(idle.snapshot.isIdle, isFalse);
      idle.setBlocked(IdleBlock.modal, true);
      unawaited(voice.start());
      time.flushMicrotasks();
      expect(idle.snapshot.blockers, {IdleBlock.modal, IdleBlock.voice});
      idle.setBlocked(IdleBlock.modal, false);
      time.elapse(const Duration(seconds: 6));
      expect(idle.snapshot.isIdle, isFalse);
      unawaited(voice.cancel());
      time.flushMicrotasks();
      time.elapse(const Duration(seconds: 4));
      expect(idle.snapshot.isIdle, isFalse);
      time.elapse(const Duration(seconds: 1));
      expect(idle.snapshot.isIdle, isTrue);
      unawaited(idle.close());
      expect(idle.snapshot.isIdle, isFalse);
      expect(idle.snapshot.blockers, isEmpty);
      time.elapse(const Duration(minutes: 1));
      expect(theme.stops, 2);
      unawaited(voice.close());
      unawaited(prefs.events.close());
      time.flushMicrotasks();
    });
  });
  test('屏保只在大屏可用：桌面尺寸不计时，切到大屏马上开始，切回即停', () {
    fakeAsync((time) {
      final prefs = _Prefs(
        const LocalPreferences(screensaverDelay: Duration(seconds: 5)),
      );
      final host = StreamController<Object?>.broadcast();
      final theme = _Theme();
      var launcher = false;
      final idle = AccountIdleService(
        preferences: prefs,
        onIdle: theme.stop,
        available: (p) => launcher || p.uiSize == UiSizePreference.big,
        availabilityChanges: host.stream,
      );
      expect(idle.enabled, isFalse);
      time.elapse(const Duration(minutes: 30));
      expect(idle.snapshot.isIdle, isFalse);
      expect(theme.stops, 0);

      unawaited(
        prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.big)),
      );
      time.flushMicrotasks();
      expect(idle.enabled, isTrue);
      time.elapse(const Duration(seconds: 4));
      expect(idle.snapshot.isIdle, isFalse, reason: '从切到大屏那刻重新计时');
      time.elapse(const Duration(seconds: 1));
      expect(idle.snapshot.isIdle, isTrue);

      unawaited(
        prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.desk)),
      );
      time.flushMicrotasks();
      expect(idle.snapshot.isIdle, isFalse);

      launcher = true;
      host.add(null);
      time.flushMicrotasks();
      expect(idle.enabled, isTrue, reason: '从桌面启动器进入时变成大屏');
      unawaited(idle.close());
      unawaited(host.close());
      unawaited(prefs.events.close());
      time.flushMicrotasks();
    });
  });
  test('C1.25 preference changes recalculate elapsed, disable immediately, restart on enable', () {
    fakeAsync((time) {
      final prefs = _Prefs(const LocalPreferences());
      final idle = AccountIdleService(
        preferences: prefs,
        onIdle: _Theme().stop,
      );
      expect(idle.enabled, isTrue);
      expect(idle.timeout, const Duration(minutes: 5));
      time.elapse(const Duration(seconds: 10));
      unawaited(
        prefs.update(
          prefs.current.copyWith(screensaverDelay: const Duration(seconds: 8)),
        ),
      );
      expect(idle.snapshot.isIdle, isTrue);
      unawaited(
        prefs.update(
          prefs.current.copyWith(screensaverDelay: const Duration(seconds: 15)),
        ),
      );
      expect(idle.snapshot.isIdle, isFalse);
      time.elapse(const Duration(seconds: 5));
      expect(idle.snapshot.isIdle, isTrue);
      unawaited(
        prefs.update(prefs.current.copyWith(screensaverEnabled: false)),
      );
      expect(idle.snapshot.isIdle, isFalse);
      time.elapse(const Duration(minutes: 1));
      expect(idle.snapshot.isIdle, isFalse);
      unawaited(prefs.update(prefs.current.copyWith(screensaverEnabled: true)));
      time.elapse(const Duration(seconds: 14));
      expect(idle.snapshot.isIdle, isFalse);
      time.elapse(const Duration(seconds: 1));
      expect(idle.snapshot.isIdle, isTrue);
      unawaited(idle.close());
      unawaited(prefs.events.close());
      time.flushMicrotasks();
    });
  });
  test(
    'C1.24 a non-returning system locales query does not poison recognition',
    () {
      fakeAsync((time) {
        final speech = _Speech()
          ..localeResponse = Completer<List<LocaleName>>().future;
        final voice = SpeechVoiceInput(speech: speech);
        EmbyViewFailure? failure;
        unawaited(
          voice.locales().then<void>(
            (_) {},
            onError: (Object error) {
              failure = error as EmbyViewFailure;
            },
          ),
        );
        time.flushMicrotasks();
        time.elapse(const Duration(seconds: 5));
        expect(failure?.code, VoiceFailureKind.unavailable.name);
        unawaited(voice.start(localeId: 'zh_CN'));
        time.flushMicrotasks();
        expect(speech.locale, 'zh_CN');
        expect(voice.snapshot.phase, VoicePhase.listening);
        unawaited(voice.close());
        time.flushMicrotasks();
      });
    },
  );

  test('C1.26 account boundaries revoke voice callbacks and old idle timers while retaining device service identity', () async {
    final prefs = _Prefs(
      const LocalPreferences(screensaverDelay: Duration(milliseconds: 100)),
    );
    final speech = _Speech();
    final voice = SpeechVoiceInput(speech: speech);
    final accounts = _Accounts();
    final entry = EmbyViewEntry(
      preferences: prefs,
      accounts: accounts,
      voice: voice,
      createSession: (_) {
        final theme = _Theme();
        final idle = AccountIdleService(
          preferences: prefs,
          onIdle: theme.stop,
          voice: voice,
        );
        return EmbyViewSessionServices(
          data: _Data(),
          playback: _Playback(),
          immersion: theme,
          idle: idle,
          invalidate: () => unawaited(idle.close()),
          dispose: idle.close,
        );
      },
    );
    addTearDown(() async {
      await entry.close();
      entry.dispose();
      await accounts.events.close();
      await prefs.events.close();
    });
    await entry.ready;
    expect(entry.services.voice, same(voice));
    expect(entry.services.idle, isNull);
    await voice.start();
    final preloginResult = speech.result!;
    final preloginRevision = voice.snapshot.revision;
    accounts.emit(const AccountSnapshot(phase: AccountPhase.choosing));
    await pumpEventQueue();
    expect(voice.snapshot.revision, preloginRevision);
    expect(voice.snapshot.phase, VoicePhase.listening);
    accounts.signInAs('a');
    await pumpEventQueue();
    preloginResult(_result('late prelogin', true));
    expect(entry.services.voice, same(voice));
    expect(voice.snapshot.phase, VoicePhase.idle);
    final old = entry.services;
    final idle = old.idle!;
    await voice.start();
    expect(idle.snapshot.blockers, {IdleBlock.voice});
    final oldResult = speech.result!;
    accounts.emit(const AccountSnapshot(phase: AccountPhase.signedOut));
    expect(entry.services.idle, isNull);
    expect(voice.snapshot.phase, VoicePhase.idle);
    oldResult(_result('late old account', true));
    accounts.signInAs('b');
    await pumpEventQueue();
    expect(entry.failure, isNull);
    expect(entry.services.voice, same(voice));
    expect(entry.services.idle, isNotNull);
    expect(entry.services.idle, isNot(same(idle)));
    expect(entry.services.data, isNot(same(old.data)));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(idle.snapshot.isIdle, isFalse);
    expect(idle.snapshot.blockers, isEmpty);
    expect(entry.services.idle!.snapshot.isIdle, isTrue);
    expect(voice.snapshot.finalText, isNull);
  });

  test('C1.25 screen saver preferences survive reopen and repair nonpositive duration', () async {
    SharedPreferences.setMockInitialValues({
      'embyview.machine.v1': '{"theme":"paper","screensaverDelay":-1}',
    });
    var prefs = await MachinePreferences.open();
    expect(prefs.current.theme, ThemeMode.paper);
    expect(prefs.current.screensaverEnabled, isTrue);
    expect(prefs.current.screensaverDelay, const Duration(minutes: 5));
    await prefs.update(
      prefs.current.copyWith(
        screensaverEnabled: false,
        screensaverDelay: const Duration(seconds: 19),
      ),
    );
    await prefs.close();
    prefs = await MachinePreferences.open();
    expect(prefs.current.screensaverEnabled, isFalse);
    expect(prefs.current.screensaverDelay, const Duration(seconds: 19));
    await prefs.close();
  });
}
