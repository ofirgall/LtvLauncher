import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flauncher/providers/look_settings.dart';
import 'package:flutter/widgets.dart';

/// Keeps a small store of photos from the photo feed and changes the shown one.
/// It contacts only the feed's own address, and nothing while another app is open.
class PhotoService extends ChangeNotifier {
  static const keep = 30;
  static const replacePerDay = 10;
  static const refreshEvery = Duration(hours: 1);
  static const replaceEvery = Duration(days: 1);
  static const maxFeedBytes = 5 * 1024 * 1024;
  static const maxPhotoBytes = 5 * 1024 * 1024;
  static const timeout = Duration(seconds: 15);
  static final _id = RegExp(r'^[a-z][a-z_]*-[0-9a-f]{12}$');

  final LookSettings _look;
  final Future<Directory> Function() _directory;
  final HttpClient Function() _newClient;
  final DateTime Function() _now;
  final Random _random;
  late final AppLifecycleListener _lifecycle;

  late Directory _dir;
  bool _ready = false;
  bool _active = true;
  Timer? _timer;
  File? _current;
  String _url = '';
  DateTime? _changedAt;
  DateTime? _refreshedAt;
  Future<void>? _refreshing;
  HttpClient? _client;

  /// The photo to show, or null when there is none.
  File? get current => _current;

  PhotoService(this._look, this._directory,
      {HttpClient Function()? newClient, DateTime Function()? now, Random? random})
      : _newClient = newClient ?? HttpClient.new,
        _now = now ?? DateTime.now,
        _random = random ?? Random() {
    _lifecycle = AppLifecycleListener(onResume: resume, onHide: pause, onPause: pause);
    _look.addListener(_apply);
    _init();
  }

  Future<void> _init() async {
    try {
      _dir = Directory('${(await _directory()).path}/photos');
      await _dir.create(recursive: true);
      // Leftovers of a download that was cut off.
      for (final file in _dir.listSync().whereType<File>()) {
        if (file.path.endsWith('.part')) file.deleteSync();
      }
      _ready = true;
      _apply();
    } catch (e) {
      debugPrint('Photos are unavailable: $e');
    }
  }

  void _apply() {
    _timer?.cancel();
    _timer = null;
    if (!_ready) return;
    if (_url != _look.photoFeedUrl) {
      _url = _look.photoFeedUrl;
      _refreshedAt = null;
    }
    if (!_look.photosEnabled) {
      _client?.close(force: true);
      if (_current != null) {
        _current = null;
        notifyListeners();
      }
      return;
    }
    if (!_active) return;
    final changedAt = _changedAt;
    if (_current == null || changedAt == null || _now().difference(changedAt) >= _look.photoInterval) next();
    _timer = Timer.periodic(_look.photoInterval, (_) {
      next();
      refreshIfDue();
    });
    refreshIfDue();
  }

  void resume() {
    if (_active) return;
    _active = true;
    _apply();
  }

  void pause() {
    _active = false;
    _timer?.cancel();
    _timer = null;
    _client?.close(force: true);
  }

  List<File> _stored() => _dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList();

  static String _idOf(File file) => file.uri.pathSegments.last.replaceFirst('.jpg', '');

  /// Shows another stored photo.
  void next() {
    final stored = _stored();
    final others = stored.where((f) => f.path != _current?.path).toList();
    _changedAt = _now();
    if (others.isEmpty && stored.isNotEmpty) return;
    final chosen = others.isEmpty ? null : others[_random.nextInt(others.length)];
    if (chosen?.path == _current?.path) return;
    _current = chosen;
    notifyListeners();
  }

  /// Drops a photo that couldn't be drawn.
  void reject(File file) {
    _delete(file);
    if (file.path == _current?.path) next();
  }

  void _delete(File file) {
    try {
      file.deleteSync();
    } on FileSystemException {
      // Already gone.
    }
  }

  Future<void> refreshIfDue() async {
    final last = _refreshedAt;
    if (last != null && _now().difference(last) < refreshEvery) return;
    await refresh();
  }

  /// Reads the feed and brings the store in line with it. Never throws: without the Pi,
  /// the stored photos keep rotating.
  Future<void> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    if (!_ready || !_active || !_look.photosEnabled) return;
    _refreshedAt = _now();
    final url = _look.photoFeedUrl;
    final client = _client = _newClient()..connectionTimeout = timeout;
    bool stopped() => !_active || _look.photoFeedUrl != url || !_look.photosEnabled;
    try {
      final feed = Uri.parse(url);
      final offered = _photos(feed, json.decode(utf8.decode(await _get(client, feed, maxFeedBytes))));
      // An empty feed is more likely a Pi that was just set up than a wish for no photos.
      if (offered.isEmpty || stopped()) return;

      for (final file in _stored()) {
        if (!offered.containsKey(_idOf(file))) _delete(file);
      }
      var stored = _stored()..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      if (_current != null && !_current!.existsSync()) next();

      final have = stored.map(_idOf).toSet();
      final candidates = offered.keys.where((id) => !have.contains(id)).toList()..shuffle(_random);
      final stale = stored.length >= keep && _now().difference(stored.last.lastModifiedSync()) >= replaceEvery;
      var wanted = stale ? replacePerDay : keep - stored.length;
      var failures = 0;
      for (final id in candidates) {
        if (wanted <= 0 || failures >= 3 || stopped()) break;
        if (!await _download(client, offered[id]!, File('${_dir.path}/$id.jpg'))) {
          failures++;
          continue;
        }
        wanted--;
        if (stale) {
          final oldest = stored.firstWhere((f) => f.path != _current?.path);
          stored = [...stored]..remove(oldest);
          _delete(oldest);
        }
        if (_current == null && !stopped()) next();
      }
    } catch (e) {
      debugPrint('Reading the photo feed failed: $e');
    } finally {
      client.close(force: true);
      if (_client == client) _client = null;
      // Stopped half-way, so look again next time.
      if (!_active) _refreshedAt = null;
    }
  }

  /// The feed's photos by ID, leaving out any that aren't on the feed's own address.
  static Map<String, Uri> _photos(Uri feed, Object? data) {
    final found = <String, Uri>{};
    final photos = data is Map ? data['photos'] : null;
    if (photos is! List) return found;
    for (final photo in photos) {
      if (photo is! Map) continue;
      final id = photo['id'], url = photo['url'];
      if (id is! String || url is! String || !_id.hasMatch(id)) continue;
      final address = Uri.tryParse(url);
      if (address == null || address.scheme != feed.scheme || address.host != feed.host ||
          address.port != feed.port || address.userInfo.isNotEmpty) {
        continue;
      }
      found[id] = address;
    }
    return found;
  }

  static Future<List<int>> _get(HttpClient client, Uri url, int maxBytes) async {
    if (url.scheme != 'http' && url.scheme != 'https') throw FormatException('not a web address: $url');
    Future<List<int>> read() async {
      final request = await client.getUrl(url)
        ..followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) throw HttpException('HTTP ${response.statusCode}', uri: url);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) throw HttpException('too large', uri: url);
      }
      return bytes.takeBytes();
    }

    return read().timeout(timeout);
  }

  /// Saves one photo, and only a complete JPEG.
  Future<bool> _download(HttpClient client, Uri url, File to) async {
    final part = File('${to.path}.part');
    try {
      final bytes = await _get(client, url, maxPhotoBytes);
      final n = bytes.length;
      final whole = n > 1000 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[n - 2] == 0xFF && bytes[n - 1] == 0xD9;
      if (!whole) throw const FormatException('not a complete JPEG');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(to.path);
      return true;
    } catch (e) {
      debugPrint('Skipped a photo: $e');
      _delete(part);
      return false;
    }
  }

  @override
  void dispose() {
    pause();
    _look.removeListener(_apply);
    _lifecycle.dispose();
    super.dispose();
  }
}
