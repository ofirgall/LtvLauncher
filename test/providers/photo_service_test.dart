import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flauncher/providers/look_settings.dart';
import 'package:flauncher/providers/photo_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String id(int n) => 'bing-${n.toRadixString(16).padLeft(12, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late HttpServer server;
  late ChangeNotifier reloaded;
  late List<int> offered;
  late List<String> requests;
  late DateTime now;
  Object? Function(String path)? respond; // replaces the normal reply
  PhotoService? service;

  final jpeg = [0xFF, 0xD8, ...List.filled(2000, 7), 0xFF, 0xD9];
  String base() => 'http://127.0.0.1:${server.port}';
  Directory photos() => Directory('${dir.path}/photos');
  List<String> stored() => photos().existsSync()
      ? (photos().listSync().map((f) => f.uri.pathSegments.last.replaceFirst('.jpg', '')).toList()..sort())
      : [];

  setUp(() async {
    HttpOverrides.global = null; // the test binding blocks the network, and this server is local
    dir = await Directory.systemTemp.createTemp('photos');
    reloaded = ChangeNotifier();
    offered = List.generate(50, (i) => i);
    requests = [];
    respond = null;
    now = DateTime.now();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(path);
      final special = respond?.call(path);
      if (special is int) {
        request.response.statusCode = special;
        request.response.headers.set('location', '${base()}/elsewhere.jpg');
      } else if (special is List<int>) {
        request.response.add(special);
      } else if (special is String) {
        request.response.write(special);
      } else if (path == '/launcher.json') {
        request.response.write(json.encode({
          'photos': [for (final n in offered) {'id': id(n), 'url': '${base()}/photos/${id(n)}.jpg'}]
        }));
      } else {
        request.response.add(jpeg);
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    service?.dispose();
    service = null;
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<PhotoService> start({String? url, int minutes = 1}) async {
    SharedPreferences.setMockInitialValues(
        {'photo_feed_url': url ?? '${base()}/launcher.json', 'photo_background_minutes': minutes});
    final look = LookSettings(await SharedPreferences.getInstance(), reloaded);
    final made = service = PhotoService(look, () async => dir, now: () => now, random: Random(1));
    await Future.delayed(const Duration(milliseconds: 20));
    await made.refresh();
    return made;
  }

  Future<void> again() async {
    now = now.add(const Duration(hours: 2));
    await service!.refreshIfDue();
  }

  test('stores 30 photos and shows one', () async {
    final photos = await start();
    expect(stored().length, 30);
    expect(stored(), contains(photos.current!.uri.pathSegments.last.replaceFirst('.jpg', '')));
  });

  test('reads the feed at most once an hour', () async {
    final photos = await start();
    requests.clear();
    now = now.add(const Duration(minutes: 59));
    await photos.refreshIfDue();
    expect(requests, isEmpty);
    now = now.add(const Duration(minutes: 2));
    await photos.refreshIfDue();
    expect(requests, ['/launcher.json']);
  });

  test('replaces ten a day', () async {
    await start();
    final before = stored().toSet();
    await again();
    expect(stored().toSet(), before);
    now = now.add(const Duration(hours: 25));
    await service!.refreshIfDue();
    expect(stored().length, 30);
    expect(stored().toSet().difference(before).length, 10);
  });

  test('keeps rotating when the Pi is off', () async {
    final photos = await start();
    final before = stored();
    respond = (_) => 503;
    await again();
    expect(stored(), before);
    final shown = photos.current!.path;
    photos.next();
    expect(photos.current!.path, isNot(shown));
  });

  test('nothing is shown when no photo was ever loaded', () async {
    respond = (_) => 503;
    expect((await start()).current, isNull);
  });

  test('a photo that left the feed is dropped, also the shown one', () async {
    final photos = await start();
    final shown = photos.current!.uri.pathSegments.last.replaceFirst('.jpg', '');
    offered.removeWhere((n) => id(n) == shown);
    await again();
    expect(stored(), isNot(contains(shown)));
    expect(photos.current!.path, isNot(contains(shown)));
    expect(photos.current!.existsSync(), isTrue);
  });

  test('an empty or broken feed changes nothing', () async {
    await start();
    final before = stored();
    for (final reply in ['{"photos": []}', 'not json', '[]', '{"photos": [1, {"id": "../x", "url": "y"}]}']) {
      respond = (path) => path == '/launcher.json' ? reply : null;
      await again();
      expect(stored(), before, reason: reply);
    }
  });

  test('cut-off files, other files and redirects are skipped', () async {
    for (final reply in <Object>[jpeg.sublist(0, 1500), utf8.encode('<html>${'x' * 2000}</html>'), 302]) {
      respond = (path) => path.startsWith('/photos/') ? reply : null;
      final photos = await start();
      expect(photos.current, isNull);
      expect(stored(), isEmpty);
      expect(requests, isNot(contains('/elsewhere.jpg')));
      photos.dispose();
      service = null;
    }
  });

  test('photos on another address are never requested', () async {
    respond = (path) => path == '/launcher.json'
        ? json.encode({'photos': [
            {'id': id(1), 'url': 'http://127.0.0.1:1/photos/${id(1)}.jpg'},
            {'id': id(2), 'url': 'http://example.com/${id(2)}.jpg'},
            {'id': id(3), 'url': 'file:///etc/hosts'},
            {'id': id(4), 'url': '${base()}/photos/${id(4)}.jpg'},
          ]})
        : null;
    await start();
    expect(stored(), [id(4)]);
  });

  test('makes no requests and changes nothing while another app is open', () async {
    final photos = await start();
    final shown = photos.current;
    photos.pause();
    requests.clear();
    now = now.add(const Duration(days: 3));
    await photos.refresh();
    expect(requests, isEmpty);
    expect(photos.current, shown);
    photos.resume();
    await photos.refresh();
    expect(requests, isNotEmpty);
    expect(photos.current!.path, isNot(shown!.path));
  });

  test('an unreadable photo is deleted and another one shown', () async {
    final photos = await start();
    final bad = photos.current!;
    photos.reject(bad);
    expect(bad.existsSync(), isFalse);
    expect(photos.current!.path, isNot(bad.path));
  });

  test('turned off, it contacts nothing and shows nothing', () async {
    final photos = await start(minutes: 0);
    expect(requests, isEmpty);
    expect(photos.current, isNull);
  });

  test('leftovers of a cut-off download are removed', () async {
    photos().createSync();
    File('${photos().path}/${id(9)}.jpg.part').writeAsStringSync('half');
    await start(minutes: 0);
    expect(stored(), isEmpty);
  });
}
