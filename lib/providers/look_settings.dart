import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings for the photo background, the low row layout, the idle screensaver and keeping the screen on.
/// They're only changed through the configuration, which keeps every stored preference,
/// and they're all off until set.
class LookSettings extends ChangeNotifier {
  final SharedPreferences _preferences;

  /// Notifies when the settings were reloaded, for example after ADB replaced them.
  final Listenable _reloaded;

  String photoFeedUrl = '';
  Duration photoInterval = Duration.zero;
  bool lowRowLayout = false;
  double dimmedRowOpacity = 1;
  Duration idleScreensaver = Duration.zero;

  /// How long the screen stays on after the last key while the home screen's rows are hidden.
  /// Zero lets the TV's own screen-off time run as usual.
  Duration keepAwake = const Duration(seconds: 60);

  bool get photosEnabled => photoFeedUrl.isNotEmpty && photoInterval > Duration.zero;

  LookSettings(this._preferences, this._reloaded) {
    _read();
    _reloaded.addListener(_onReloaded);
  }

  // A value of the wrong type counts as unset, so a mistake can't stop the launcher.
  T _get<T>(String key, T unset) {
    final value = _preferences.get(key);
    return value is T ? value : unset;
  }

  List<Object> _read() {
    photoFeedUrl = _get('photo_feed_url', '').trim();
    photoInterval = Duration(minutes: _get('photo_background_minutes', 0).clamp(0, 24 * 60));
    lowRowLayout = _get('low_row_layout', false);
    dimmedRowOpacity = _get('dimmed_row_percent', 100).clamp(0, 100) / 100;
    idleScreensaver = Duration(seconds: _get('idle_screensaver_seconds', 0).clamp(0, 24 * 3600));
    keepAwake = Duration(seconds: _get('keep_awake_seconds', 60).clamp(0, 24 * 3600));
    return [photoFeedUrl, photoInterval, lowRowLayout, dimmedRowOpacity, idleScreensaver, keepAwake];
  }

  void _onReloaded() {
    final before = [photoFeedUrl, photoInterval, lowRowLayout, dimmedRowOpacity, idleScreensaver, keepAwake];
    if (!listEquals(before, _read())) notifyListeners();
  }

  @override
  void dispose() {
    _reloaded.removeListener(_onReloaded);
    super.dispose();
  }
}
