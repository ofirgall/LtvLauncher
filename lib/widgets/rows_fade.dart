import 'package:flauncher/providers/playback_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Fades its child out when the rows hide, and in when they come back.
/// Does nothing without a [PlaybackService].
class RowsFade extends StatelessWidget {
  final Widget child;

  const RowsFade({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final mode = context.select<PlaybackService?, RowsMode?>((playback) => playback?.mode);
    if (mode == null) return child;
    final visible = mode == RowsMode.shown || mode == RowsMode.fadingIn;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: switch (mode) {
        RowsMode.hiding => rowsFadeOut,
        RowsMode.fadingIn => rowsFadeIn,
        // A fade that was cut short, or the playback stopping, brings the rows back quickly.
        RowsMode.shown => const Duration(milliseconds: 150),
        _ => Duration.zero,
      },
      child: IgnorePointer(ignoring: mode == RowsMode.hidden || mode == RowsMode.hiding, child: child),
    );
  }
}

/// Keeps the keys from the rows while they're hidden. The activity forwards every key to Aerial Views
/// first, so the ones that get here are the ones it didn't use: Up, Down and OK (Select, Enter, Numpad
/// Enter) bring the rows back, and nothing else does anything.
///
/// The focus moves to an invisible node while the rows are hidden, because a key press can't be
/// kept from the focused tile any other way, and goes back to where it was when the rows return.
/// A key that brought the rows back keeps being swallowed (its repeats and its release) until it is
/// let go, and only then does the focus go back, so OK can't also open the focused tile.
class HiddenRowsKeys extends StatefulWidget {
  final Widget child;

  const HiddenRowsKeys({super.key, required this.child});

  @override
  State<HiddenRowsKeys> createState() => _HiddenRowsKeysState();
}

class _HiddenRowsKeysState extends State<HiddenRowsKeys> {
  final FocusNode _sink = FocusNode(debugLabel: 'hidden rows', skipTraversal: true);
  PlaybackService? _playback;
  RowsMode _last = RowsMode.shown;
  FocusNode? _restore;

  // Keys that brought the rows back and haven't been released yet, and whether the focus waits for that
  final Set<LogicalKeyboardKey> _wakeKeys = {};
  bool _restorePending = false;

  static final Set<LogicalKeyboardKey> _wakers = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = context.read<PlaybackService?>();
    if (playback == _playback) return;
    _playback?.removeListener(_onMode);
    _playback = playback?..addListener(_onMode);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _playback?.removeListener(_onMode);
    _sink.dispose();
    super.dispose();
  }

  void _onMode() {
    final mode = _playback!.mode;
    final away = _last == RowsMode.hidden || _last == RowsMode.waiting;
    if (mode == RowsMode.hidden && _last != RowsMode.hidden) {
      final focused = FocusManager.instance.primaryFocus;
      _restore = focused == _sink ? null : focused;
      _sink.requestFocus();
    } else if (away && (mode == RowsMode.fadingIn || mode == RowsMode.shown)) {
      if (_wakeKeys.isEmpty) {
        _restoreFocus();
      } else {
        _restorePending = true;
      }
    }
    _last = mode;
  }

  void _restoreFocus() {
    _restorePending = false;
    final restore = _restore;
    _restore = null;
    if (restore != null && restore.context != null && restore.canRequestFocus) {
      restore.requestFocus();
    } else if (_sink.hasPrimaryFocus) {
      _sink.unfocus();
    }
  }

  // A key while the rows are fading out means they're still wanted.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && _playback?.mode == RowsMode.hiding) _playback!.cancelHide();
    // A key let go before the focus is due back is done with; after that the sink sees its release itself
    if (event is KeyUpEvent && !_restorePending) _wakeKeys.remove(event.logicalKey);
    return false;
  }

  KeyEventResult _onSinkKey(FocusNode node, KeyEvent event) {
    final playback = _playback;
    final key = event.logicalKey;
    // The release (or repeat) of the key that brought the rows back: nobody else gets it
    if (_wakeKeys.contains(key)) {
      if (event is KeyUpEvent) {
        _wakeKeys.remove(key);
        if (_wakeKeys.isEmpty && _restorePending) _restoreFocus();
      }
      return KeyEventResult.handled;
    }
    // Only while the rows are hidden or coming back: otherwise this is just an ancestor of the rows.
    final away = playback != null && (playback.mode == RowsMode.hidden || playback.mode == RowsMode.waiting);
    if (!away) {
      // Another key while the rows are back but the focus still waits for a release: it can go now
      if (_restorePending && event is KeyDownEvent) {
        _wakeKeys.clear();
        _restoreFocus();
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && _wakers.contains(key)) {
      _wakeKeys.add(key);
      playback.show();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: _sink, onKeyEvent: _onSinkKey, child: widget.child);
}
