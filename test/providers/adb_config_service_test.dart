import 'dart:convert';
import 'dart:io';

import 'package:flauncher/database.dart';
import 'package:flauncher/providers/adb_config_service.dart';
import 'package:flauncher/providers/backup_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../mocks.mocks.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late FLauncherDatabase database;
  late SettingsService settings;
  late MockAppsService apps;
  late Directory dir;

  // Sends a call the way ConfigProvider.java does, and returns Dart's reply.
  Future<Object?> call(String method, [Object? argument]) async {
    const codec = StandardMethodCodec();
    final reply = await binding.defaultBinaryMessenger.handlePlatformMessage(
        AdbConfigService.channel.name, codec.encodeMethodCall(MethodCall(method, argument)), null);
    return codec.decodeEnvelope(reply!);
  }

  Future<Map<String, dynamic>> read() async => json.decode(await call('read') as String) as Map<String, dynamic>;

  Future<Object?> load(String contents) async {
    final file = File('${dir.path}/adb_config.json');
    await file.writeAsString(contents);
    return call('load', file.path);
  }

  String config({Object backButton = "SCREENSAVER", String row = "TV"}) => json.encode({
        "version": 1,
        "settings": {"back_button_action": backButton},
        "apps": [
          {"packageName": "com.test.app", "name": "App", "version": "1", "hidden": false, "lastLaunchedAt": null}
        ],
        "categories": [
          {"id": 1, "name": row, "sort": 0, "type": 0, "rowHeight": 110, "columnsCount": 6, "order": 0}
        ],
        "appsCategories": [
          {"categoryId": 1, "appPackageName": "com.test.app", "order": 0}
        ],
        "spacers": [],
      });

  setUp(() async {
    SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
    final preferences = await SharedPreferences.getInstance();
    database = FLauncherDatabase.inMemory();
    settings = SettingsService(preferences);
    apps = MockAppsService();
    when(apps.refreshState()).thenAnswer((_) async {});
    dir = await Directory.systemTemp.createTemp('adb_config_test');
    AdbConfigService(BackupService(database, preferences), settings, apps);
  });

  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  test("a loaded configuration is applied, shown and read back", () async {
    await load(config());

    expect(settings.backButtonAction, "SCREENSAVER");
    verify(apps.refreshState()).called(1);
    final result = await read();
    expect(result["categories"].single["name"], "TV");
    expect(result["appsCategories"].single["appPackageName"], "com.test.app");
  });

  test("settings that aren't mentioned are kept", () async {
    await settings.setAppKeyClickEnabled(false);
    await load(config());
    expect(settings.appKeyClickEnabled, false);
  });

  test("an invalid configuration is refused and changes nothing", () async {
    await load(config());
    await expectLater(load("not json"), throwsA(isA<PlatformException>()));
    await expectLater(load(config(backButton: 3, row: "Other")), throwsA(isA<PlatformException>()));

    expect(settings.backButtonAction, "SCREENSAVER");
    expect((await read())["categories"].single["name"], "TV");
  });
}
