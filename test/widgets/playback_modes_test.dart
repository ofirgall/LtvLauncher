import 'dart:async';

import 'package:flauncher/flauncher.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/l10n/app_localizations.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/look_settings.dart';
import 'package:flauncher/providers/network_service.dart';
import 'package:flauncher/providers/notifications_service.dart';
import 'package:flauncher/providers/playback_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/tv_inputs_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/providers/watch_next_service.dart';
import 'package:flauncher/providers/weather_service.dart';
import 'package:flauncher/widgets/app_card.dart';
import 'package:flauncher/widgets/rows_fade.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../flauncher_test.dart'
    show mkAppService, mkNotificationsService, mkSettingsService, mkTvInputsService, mkWallpaperService, mkWatchNextService, mkWeatherService;
import '../mocks.dart';
import 'package:flauncher/widgets/settings/back_button_actions.dart';
import '../mocks.mocks.dart';

/// Stands in for the Android side: records what the launcher tells it, and says when the playback is there.
class FakePlaybackChannel extends PlaybackChannel {
  final available = StreamController<bool>.broadcast();
  final back = StreamController<void>.broadcast();
  final calls = <String>[];
  @override
  Stream<bool> availability() => available.stream;

  @override
  Stream<void> rowsBack() => back.stream;

  @override
  Future<void> setRowsHidden(bool hidden, {Duration keepAwake = Duration.zero}) async =>
      calls.add(hidden ? 'hidden ${keepAwake.inMilliseconds}' : 'shown');
}

void main() {
  setUpAll(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.textScaleFactorTestValue = 0.8;
  });

  group('keep_awake_seconds', () {
    Future<LookSettings> look(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      return LookSettings(await SharedPreferences.getInstance(), ChangeNotifier());
    }

    test('is 60 seconds until set', () async {
      expect((await look({})).keepAwake, const Duration(seconds: 60));
    });

    test('is read in seconds, and 0 means the screen is not kept on', () async {
      expect((await look({'keep_awake_seconds': 300})).keepAwake, const Duration(minutes: 5));
      expect((await look({'keep_awake_seconds': 0})).keepAwake, Duration.zero);
    });

    test('a wrong type or out-of-range number is harmless', () async {
      expect((await look({'keep_awake_seconds': 'x'})).keepAwake, const Duration(seconds: 60));
      expect((await look({'keep_awake_seconds': -5})).keepAwake, Duration.zero);
      expect((await look({'keep_awake_seconds': 999999})).keepAwake, const Duration(hours: 24));
    });

    testWidgets('is what the rows tell Aerial Views when they have hidden', (tester) async {
      final channel = FakePlaybackChannel();
      final playback = PlaybackService(channel, keepAwake: () => const Duration(seconds: 45));
      addTearDown(playback.dispose);
      channel.available.add(true);
      await tester.pump();
      playback.hide();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(channel.calls, ['hidden 45000']);
    });
  });

  group('the home screen with the playback', () {
    late FakePlaybackChannel channel;
    late MockAppsService apps;
    late PlaybackService playback;

    Future<void> becomeAvailable(WidgetTester tester, [bool value = true]) async {
      channel.available.add(value);
      await tester.pump();
    }

    // Ten seconds of idle time, and a row with some apps to focus.
    Future<void> pump(WidgetTester tester, {bool available = true, int idleSeconds = 10}) async {
      SharedPreferences.setMockInitialValues({'idle_screensaver_seconds': idleSeconds});
      final look = LookSettings(await SharedPreferences.getInstance(), ChangeNotifier());
      channel = FakePlaybackChannel();
      playback = PlaybackService(channel, keepAwake: () => look.keepAwake);
      addTearDown(playback.dispose);
      apps = mkAppService() as MockAppsService;
      when(apps.startAmbientMode()).thenAnswer((_) async {});
      final row = fakeCategory(name: 'Favorites', order: 0, type: CategoryType.row);
      for (var i = 0; i < 3; i++) {
        row.applications.add(fakeApp(packageName: 'app.$i', name: 'App $i'));
      }
      when(apps.launcherSections).thenReturn([row, fakeCategory(name: 'Applications', order: 1)]);
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<WallpaperService>.value(value: mkWallpaperService()),
          ChangeNotifierProvider<AppsService>.value(value: apps),
          ChangeNotifierProvider<SettingsService>.value(value: mkSettingsService()),
          ChangeNotifierProvider<TvInputsService>.value(value: mkTvInputsService()),
          ChangeNotifierProvider<NotificationsService>.value(value: mkNotificationsService()),
          ChangeNotifierProvider<WatchNextService>.value(value: mkWatchNextService()),
          ChangeNotifierProvider<WeatherService>.value(value: mkWeatherService()),
          ChangeNotifierProvider<LookSettings?>.value(value: look),
          ChangeNotifierProvider<PlaybackService?>.value(value: playback),
          ChangeNotifierProvider(create: (_) => LauncherState()),
          ChangeNotifierProvider(create: (_) => NetworkService(FLauncherChannel())),
        ],
        builder: (_, __) => const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: FLauncher(),
        ),
      ));
      if (available) await becomeAvailable(tester);
      // Focus something in the rows, as the TV's remote would.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }

    Future<void> elapse(WidgetTester tester, int ms) async {
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    // Goes idle and waits out the fade, so the rows are hidden.
    Future<void> hide(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 10));
      await elapse(tester, 600);
      expect(playback.mode, RowsMode.hidden);
    }

    testWidgets('the photos and wallpaper are the fallback, drawn until the playback is there', (tester) async {
      await pump(tester, available: false);
      expect(find.byType(Image), findsOneWidget);
      await becomeAvailable(tester);
      expect(find.byType(Image), findsNothing);
      // Aerial Views stops: the background is back.
      await becomeAvailable(tester, false);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('idle without the playback starts the system screensaver, and the rows stay', (tester) async {
      await pump(tester, available: false);
      await tester.pump(const Duration(seconds: 11));
      verify(apps.startAmbientMode()).called(1);
      expect(playback.mode, RowsMode.shown);
      expect(channel.calls, isEmpty);
    });

    testWidgets('idle with the playback fades the rows out over 600 ms, then tells Aerial Views', (tester) async {
      await pump(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(playback.mode, RowsMode.hiding);
      await elapse(tester, 500);
      expect(playback.mode, RowsMode.hiding);
      expect(channel.calls, isEmpty);
      await elapse(tester, 100);
      expect(playback.mode, RowsMode.hidden);
      // keep_awake_seconds is 60 until set.
      expect(channel.calls, ['hidden 60000']);
      verifyNever(apps.startAmbientMode());
      await tester.pumpAndSettle();
      expect(find.byType(RowsFade), findsNWidgets(2));
      for (final fade in tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))) {
        if (fade.duration == Duration.zero) expect(fade.opacity, 0);
      }
    });

    testWidgets('a menu that is open stops idle from hiding the rows', (tester) async {
      await pump(tester);
      showDialog(context: tester.element(find.byType(FLauncher)), builder: (_) => const Text('menu'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 25));
      expect(playback.mode, RowsMode.shown);
      expect(channel.calls, isEmpty);
    });

    testWidgets('Down brings the rows back: Aerial Views first, 200 ms, then a 400 ms fade, with the focus kept', (tester) async {
      await pump(tester);
      final focused = FocusManager.instance.primaryFocus;
      expect(focused, isNotNull);
      await hide(tester);
      channel.calls.clear();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(playback.mode, RowsMode.waiting);
      expect(channel.calls, ['shown']);
      await elapse(tester, 199);
      expect(playback.mode, RowsMode.waiting);
      await elapse(tester, 1);
      expect(playback.mode, RowsMode.fadingIn);
      await elapse(tester, 399);
      expect(playback.mode, RowsMode.fadingIn);
      await elapse(tester, 1);
      expect(playback.mode, RowsMode.shown);
      expect(FocusManager.instance.primaryFocus, same(focused));
    });

    testWidgets('Up brings the rows back too', (tester) async {
      await pump(tester);
      await hide(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(playback.mode, RowsMode.waiting);
      await elapse(tester, 700);
      expect(playback.mode, RowsMode.shown);
    });

    testWidgets('keys that reach Flutter while the rows are hidden do nothing but Up, Down and OK', (tester) async {
      await pump(tester);
      final focused = FocusManager.instance.primaryFocus;
      await hide(tester);
      channel.calls.clear();
      for (final key in [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.space, LogicalKeyboardKey.escape]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(playback.mode, RowsMode.hidden);
      expect(channel.calls, isEmpty);
      // The rows kept nothing: Up brings them back with the focus where it was.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await elapse(tester, 700);
      expect(FocusManager.instance.primaryFocus, same(focused));
    });

    for (final key in [LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter]) {
      testWidgets('${key.keyLabel.isEmpty ? key.debugName : key.keyLabel} brings the rows back with the same app selected, without opening it', (tester) async {
        await pump(tester);
        final focused = FocusManager.instance.primaryFocus;
        await hide(tester);
        channel.calls.clear();

        await tester.sendKeyEvent(key);
        await tester.pump();
        expect(playback.mode, RowsMode.waiting);
        expect(channel.calls, ['shown']);
        await elapse(tester, 700);
        expect(playback.mode, RowsMode.shown);
        expect(FocusManager.instance.primaryFocus, same(focused));
        await tester.pump(const Duration(milliseconds: 300));
        verifyNever(apps.launchApp(any));
      });
    }

    testWidgets('a held OK is swallowed, repeats and release too, and the tile is not activated when the rows are back', (tester) async {
      await pump(tester);
      // The first app is the one selected, as the remote would leave it
      FocusManager.instance.rootScope.descendants
          .firstWhere((n) => n.canRequestFocus && n.context != null && find.ancestor(of: find.byWidget(n.context!.widget), matching: find.byType(AppCard)).evaluate().isNotEmpty)
          .requestFocus();
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus;
      expect(focused?.context?.widget, isNot(isA<FocusScope>()));
      await hide(tester);
      channel.calls.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      // held past the wait and the fade, with repeats arriving the whole time
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      }
      expect(playback.mode, RowsMode.shown);
      expect(FocusManager.instance.primaryFocus, isNot(same(focused)), reason: 'the focus waits for the release');
      expect(channel.calls, ['shown']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(focused));
      // the tile opens its app a moment after a press (150 ms)
      await tester.pump(const Duration(milliseconds: 300));
      verifyNever(apps.launchApp(any));

      // the next OK is the tile's again
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 300));
      verify(apps.launchApp(any)).called(1);
      await tester.pump(const Duration(milliseconds: 600)); // the card's own reset timer
    });

    testWidgets('a held Down brings the rows back once, and moves nothing until they are fading in', (tester) async {
      await pump(tester);
      final focused = FocusManager.instance.primaryFocus;
      await hide(tester);
      channel.calls.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus, isNot(same(focused)));
      expect(channel.calls, ['shown']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 1));
      expect(playback.mode, RowsMode.shown);
      expect(FocusManager.instance.primaryFocus, same(focused));
    });

    testWidgets('a key while the rows are fading out keeps them', (tester) async {
      await pump(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(playback.mode, RowsMode.hiding);
      await elapse(tester, 300);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(playback.mode, RowsMode.shown);
      await elapse(tester, 1000);
      expect(playback.mode, RowsMode.shown);
      expect(channel.calls, isEmpty);
    });

    testWidgets('the playback stopping while the rows are hidden brings them back at once', (tester) async {
      await pump(tester);
      await hide(tester);
      await becomeAvailable(tester, false);
      expect(playback.mode, RowsMode.shown);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('leaving the home screen with the rows hidden brings them back, and the playback stays', (tester) async {
      await pump(tester);
      await hide(tester);
      channel.back.add(null);
      await tester.pump();
      expect(playback.mode, RowsMode.shown);
      expect(playback.available, isTrue);
      // Still see-through: the photos are not drawn while the playback is behind
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('the time to idle starts again after the rows come back', (tester) async {
      await pump(tester);
      await hide(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await elapse(tester, 700);
      expect(playback.mode, RowsMode.shown);
      await tester.pump(const Duration(seconds: 9));
      expect(playback.mode, RowsMode.shown);
      await tester.pump(const Duration(milliseconds: 500));
      expect(playback.mode, RowsMode.hiding);
      await elapse(tester, 1000);
    });
  });

  group('keys and focus around the rows', () {
    // A stand-in for the rows: a focused node that records the keys it gets.
    late FakePlaybackChannel channel;
    late PlaybackService playback;
    late List<LogicalKeyboardKey> received;
    late FocusNode rows;

    Future<void> pump(WidgetTester tester) async {
      channel = FakePlaybackChannel();
      playback = PlaybackService(channel);
      addTearDown(playback.dispose);
      received = [];
      rows = FocusNode();
      addTearDown(rows.dispose);
      await tester.pumpWidget(ChangeNotifierProvider<PlaybackService?>.value(
        value: playback,
        child: HiddenRowsKeys(
          child: RowsFade(
            child: Focus(
              focusNode: rows,
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) received.add(event.logicalKey);
                return KeyEventResult.handled;
              },
              child: const SizedBox(),
            ),
          ),
        ),
      ));
      channel.available.add(true);
      await tester.pump();
    }

    Future<void> hide(WidgetTester tester) async {
      playback.hide();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(playback.mode, RowsMode.hidden);
    }

    testWidgets('while the rows are shown, every key reaches them and nothing is hidden', (tester) async {
      await pump(tester);
      for (final key in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.select]) {
        await tester.sendKeyEvent(key);
      }
      expect(received, [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.select]);
      expect(playback.mode, RowsMode.shown);
      expect(channel.calls, isEmpty);
    });

    testWidgets('while the rows are hidden, no key reaches them, and Up or Down brings them back with the focus', (tester) async {
      await pump(tester);
      await hide(tester);
      expect(rows.hasFocus, isFalse);
      for (final key in [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.space, LogicalKeyboardKey.escape]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pump(const Duration(seconds: 1));
      expect(received, isEmpty);
      expect(playback.mode, RowsMode.hidden);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(received, isEmpty, reason: 'the key that brings the rows back is not for them');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(playback.mode, RowsMode.shown);
      expect(rows.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(received, [LogicalKeyboardKey.arrowRight]);
    });

    testWidgets('OK brings the rows back and neither its press, repeats nor release reach them', (tester) async {
      await pump(tester);
      await hide(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      }
      expect(playback.mode, RowsMode.shown);
      expect(rows.hasPrimaryFocus, isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(received, isEmpty);
      expect(rows.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(received, [LogicalKeyboardKey.select]);
    });

    testWidgets('the rows are see-through while hidden, and opaque again once back', (tester) async {
      double opacity() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
      await pump(tester);
      expect(opacity(), 1);
      await hide(tester);
      expect(opacity(), 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 199));
      expect(opacity(), 0);
      await tester.pump(const Duration(milliseconds: 2));
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    });
  });

  group('Back on the home screen', () {
    Future<(FakePlaybackChannel, PlaybackService, MockAppsService)> pump(WidgetTester tester, {required bool available}) async {
      final channel = FakePlaybackChannel();
      final playback = PlaybackService(channel);
      addTearDown(playback.dispose);
      final apps = MockAppsService();
      final settings = mkSettingsService();
      when(settings.backButtonAction).thenReturn(BACK_BUTTON_ACTION_SCREENSAVER);
      when(apps.isDefaultLauncher()).thenAnswer((_) async => true);
      when(apps.startAmbientMode()).thenAnswer((_) async {});
      final state = LauncherState();
      await state.refresh(apps);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AppsService>.value(value: apps),
          ChangeNotifierProvider<SettingsService>.value(value: settings),
          ChangeNotifierProvider<LauncherState>.value(value: state),
          ChangeNotifierProvider<PlaybackService?>.value(value: playback),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: (context) => GestureDetector(onTap: () => state.handleBackNavigation(context), child: const Text('Back'))),
        ),
      ));
      channel.available.add(available);
      await tester.pump();
      return (channel, playback, apps);
    }

    testWidgets('hides the rows when the playback is there', (tester) async {
      final (channel, playback, apps) = await pump(tester, available: true);
      await tester.tap(find.text('Back'));
      await tester.pump();
      expect(playback.mode, RowsMode.hiding);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(playback.mode, RowsMode.hidden);
      expect(channel.calls.single, startsWith('hidden '));
      verifyNever(apps.startAmbientMode());
    });

    testWidgets('starts the system screensaver when it is not there', (tester) async {
      final (channel, playback, apps) = await pump(tester, available: false);
      await tester.tap(find.text('Back'));
      await tester.pump();
      verify(apps.startAmbientMode()).called(1);
      expect(playback.mode, RowsMode.shown);
      expect(channel.calls, isEmpty);
    });
  });
}
