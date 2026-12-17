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

/// The Android side of the playback behind the home screen.
class PlaybackChannel {
  static const _method = MethodChannel('me.efesser.flauncher/playback');
  static const _events = EventChannel('me.efesser.flauncher/event_playback');

  // One stream from Android, read by both getters below: a second listen would replace the first.
  late final Stream<dynamic> _stream = _events.receiveBroadcastStream();

  /// True once a picture from Aerial Views is showing, false when it isn't or stopped.
  Stream<bool> availability() => _stream.where((value) => value is bool).map((value) => value == true);

  /// The home screen was left: the rows are back at once, while the playback stays available.
  Stream<void> rowsBack() => _stream.where((value) => value == 'rowsBack').map((_) {});

  /// Tells Aerial Views the rows are gone or back, and from now on has the activity forward
  /// every key to it, or none. [keepAwake] is how long the screen is kept on after the last key;
  /// zero doesn't keep it on.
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

  /// How long the screen stays on after the last key while the rows are hidden.
  final Duration Function() _keepAwake;
  StreamSubscription<bool>? _subscription;
  StreamSubscription<void>? _rowsBackSubscription;
  Timer? _timer;

  bool _available = false;
  RowsMode _mode = RowsMode.shown;
  int _run = 0;

  PlaybackService(this._channel, {Duration Function()? keepAwake}) : _keepAwake = keepAwake ?? (() => Duration.zero) {
    _subscription = _channel.availability().listen(_setAvailable, onError: (_) => _setAvailable(false));
    _rowsBackSubscription = _channel.rowsBack().listen((_) => _rowsBackNow(), onError: (_) {});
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

  /// Left with the rows hidden: they are there again when the home screen comes back.
  void _rowsBackNow() {
    _run++;
    _timer?.cancel();
    if (_mode != RowsMode.shown) _set(RowsMode.shown);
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
    await _wait(rowsFadeOut);
    if (run != _run) return;
    await _channel.setRowsHidden(true, keepAwake: _keepAwake());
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
    _rowsBackSubscription?.cancel();
    super.dispose();
  }
}
