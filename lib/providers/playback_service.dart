import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the home screen is with the aerial playback behind it.
enum RowsMode {
  /// The rows are on screen over the playback.
  shown,

  /// The rows are fading out.
  hiding,

  /// The rows are gone. Every key goes to Aerial Views first.
  hidden,

  /// The rows are coming back, and haven't started to fade in yet.
  waiting,

  /// The rows are fading in.
  fadingIn,
}

const rowsFadeOut = Duration(milliseconds: 600);
const rowsFadeInDelay = Duration(milliseconds: 200);
const rowsFadeIn = Duration(milliseconds: 400);

/// How long the screen may be kept on, when the TV has no sleep time set.
const defaultSleepTimeout = Duration(hours: 4);

/// How long after the last key the screen stays on while the rows are hidden: the TV's sleep
/// time less its screen-off time, which is when the system screensaver would have started
/// and then put the TV to sleep. Never negative, and zero means the screen isn't kept on.
Duration keepAwakeCap({int? sleepTimeoutMs, int? screenOffTimeoutMs}) {
  final sleep = sleepTimeoutMs == null || sleepTimeoutMs <= 0 ? defaultSleepTimeout : Duration(milliseconds: sleepTimeoutMs);
  final screenOff = Duration(milliseconds: (screenOffTimeoutMs ?? 0) < 0 ? 0 : screenOffTimeoutMs ?? 0);
  final cap = sleep - screenOff;
  return cap.isNegative ? Duration.zero : cap;
}

/// The Android side of the playback behind the home screen.
class PlaybackChannel {
  static const _method = MethodChannel('me.efesser.flauncher/playback');
  static const _events = EventChannel('me.efesser.flauncher/event_playback');

  /// True once a picture from Aerial Views is showing, false when it isn't or stopped.
  Stream<bool> availability() => _events.receiveBroadcastStream().map((value) => value == true);

  /// The TV's `sleep_timeout` and `screen_off_timeout` settings, in milliseconds, when they exist.
  Future<({int? sleepTimeoutMs, int? screenOffTimeoutMs})> sleepSettings() async {
    try {
      final values = await _method.invokeMapMethod<String, int>('sleepSettings');
      return (sleepTimeoutMs: values?['sleepTimeoutMs'], screenOffTimeoutMs: values?['screenOffTimeoutMs']);
    } catch (e) {
      debugPrint('PlaybackChannel.sleepSettings failed: $e');
      return (sleepTimeoutMs: null, screenOffTimeoutMs: null);
    }
  }

  /// Tells Aerial Views the rows are gone or back, and from now on has the activity forward
  /// every key to it, or none. [keepAwake] is how long the screen is kept on after the last key.
  Future<void> setRowsHidden(bool hidden, {Duration keepAwake = Duration.zero}) async {
    try {
      await _method.invokeMethod('setRowsHidden', {'hidden': hidden, 'keepAwakeMs': keepAwake.inMilliseconds});
    } catch (e) {
      debugPrint('PlaybackChannel.setRowsHidden failed: $e');
    }
  }
}

/// Whether Aerial Views' playback is behind the home screen, and whether the rows are over it.
/// Everything falls back to the photos and the system screensaver while it isn't available.
class PlaybackService extends ChangeNotifier {
  final PlaybackChannel _channel;
  StreamSubscription<bool>? _subscription;
  Timer? _timer;

  bool _available = false;
  RowsMode _mode = RowsMode.shown;
  int _run = 0;

  PlaybackService(this._channel) {
    _subscription = _channel.availability().listen(_setAvailable, onError: (_) => _setAvailable(false));
  }

  bool get available => _available;
  RowsMode get mode => _mode;

  /// Whether the rows are fully gone, so keys that Aerial Views doesn't use are for us.
  bool get rowsHidden => _mode == RowsMode.hidden;

  void _setAvailable(bool value) {
    if (value == _available) return;
    _available = value;
    if (!value) {
      // Nothing is behind the rows any more, so they come back at once.
      _run++;
      _timer?.cancel();
      _mode = RowsMode.shown;
    }
    notifyListeners();
  }

  void _set(RowsMode mode) {
    _mode = mode;
    notifyListeners();
  }

  /// Fades the rows out, then tells Aerial Views. Does nothing unless the rows are shown
  /// and the playback is available.
  Future<void> hide() async {
    if (!_available || _mode != RowsMode.shown) return;
    final run = ++_run;
    _set(RowsMode.hiding);
    final settingsRead = _channel.sleepSettings();
    await _wait(rowsFadeOut);
    final settings = await settingsRead;
    if (run != _run) return;
    final cap = keepAwakeCap(sleepTimeoutMs: settings.sleepTimeoutMs, screenOffTimeoutMs: settings.screenOffTimeoutMs);
    await _channel.setRowsHidden(true, keepAwake: cap);
    if (run != _run) return;
    _set(RowsMode.hidden);
  }

  /// Stops a fade-out that a key interrupted, and shows the rows again.
  void cancelHide() {
    if (_mode != RowsMode.hiding) return;
    _run++;
    _timer?.cancel();
    _set(RowsMode.shown);
  }

  /// Tells Aerial Views the rows are coming back, then fades them in.
  Future<void> show() async {
    if (_mode != RowsMode.hidden) return;
    final run = ++_run;
    _set(RowsMode.waiting);
    await _channel.setRowsHidden(false);
    if (run != _run) return;
    await _wait(rowsFadeInDelay);
    if (run != _run) return;
    _set(RowsMode.fadingIn);
    await _wait(rowsFadeIn);
    if (run != _run) return;
    _set(RowsMode.shown);
  }

  Future<void> _wait(Duration duration) {
    final done = Completer<void>();
    _timer = Timer(duration, done.complete);
    return done.future;
  }

  @override
  void dispose() {
    _run++;
    _timer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
