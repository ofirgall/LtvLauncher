import 'package:flauncher/providers/look_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final reloaded = ChangeNotifier();

  Future<LookSettings> look(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return LookSettings(await SharedPreferences.getInstance(), reloaded);
  }

  test('everything is off until set', () async {
    final settings = await look({});
    expect(settings.photosEnabled, isFalse);
    expect(settings.lowRowLayout, isFalse);
    expect(settings.dimmedRowOpacity, 1);
    expect(settings.idleScreensaver, Duration.zero);
  });

  test('wrong types and out-of-range numbers are harmless', () async {
    final settings = await look({
      'photo_feed_url': 5, 'photo_background_minutes': 'x', 'low_row_layout': 1,
      'dimmed_row_percent': 900, 'idle_screensaver_seconds': -4,
    });
    expect(settings.photosEnabled, isFalse);
    expect(settings.lowRowLayout, isFalse);
    expect(settings.dimmedRowOpacity, 1);
    expect(settings.idleScreensaver, Duration.zero);
  });

  test('a reload is announced only when something changed', () async {
    final settings = await look({'dimmed_row_percent': 35});
    var announced = 0;
    settings.addListener(() => announced++);
    reloaded.notifyListeners();
    expect(announced, 0);
    await (await SharedPreferences.getInstance()).setInt('idle_screensaver_seconds', 60);
    reloaded.notifyListeners();
    expect(announced, 1);
    expect(settings.idleScreensaver, const Duration(minutes: 1));
    expect(settings.dimmedRowOpacity, 0.35);
  });
}
