import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../link/camera_link.dart';
import '../look/date_stamp.dart';
import '../look/develop.dart';
import '../look/film_look.dart';
import '../look/frames.dart';
import 'download_log.dart';
import 'geotag.dart';
import 'photo_saver.dart';
import 'photo_source.dart';

enum PhotoSync { onPhone, active, queued, failed, camera }

/// Saves every new photo to the phone gallery over BLE, right after it was taken
/// (digital mode). Photos taken while the app was not connected are fetched when it
/// connects again, as long as they are newer than the point where auto-sync was first
/// on; older photos stay for "Get photos". The hotspot is only needed for bulk transfers.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.link,
    required this.saver,
    required this.log,
    this.lookOf,
    this.prefs,
    this.stamp,
    this.geotag,
    this.frame,
    this.retryDelay = const Duration(seconds: 2),
    this.pausedRetry = const Duration(seconds: 5),
  }) : enabled = prefs?.getBool(_kOn) ?? true;

  static const _kOn = 'sync.on';
  static const _kBase = 'sync.base';

  final CameraLink link;
  final PhotoSaver saver;
  final DownloadLog log;
  final FilmLook Function(String film)? lookOf;
  final SharedPreferences? prefs;
  final Duration retryDelay;

  /// After a failed round (camera busy shooting, link hiccup) everything is tried again after this
  /// long, doubling up to a minute, until a round goes through. Without it a sync stayed paused
  /// until the next photo or a visit to the Gallery tab.
  final Duration pausedRetry;
  Timer? _retry;
  int _retries = 0;

  /// Print the capture date on synced photos (null: no such option).
  final DateStampPref? stamp;

  /// Add the phone's position to photos taken just now (null: no such option).
  final GeotagPref? geotag;

  /// A retro border baked into synced photos (null: no such option).
  final FramePref? frame;

  bool enabled;

  /// Apply the phone look to photos taken in Flat mode (the camera sent them neutral).
  bool develop = true;

  int pending = 0, saved = 0;

  /// The newest photo saved to the gallery (what the phone stored) and its name, for a quick preview.
  Uint8List? lastSavedJpeg;
  String? lastSavedName;

  /// The camera's loose photos as of the last list (empty until connected).
  List<PhotoRef> cameraPhotos = const [];

  /// Camera photos waiting for a turn, the one being fetched, and the ones that failed.
  final _queued = <String>{};
  final failed = <String, String>{};
  String? activeName;
  final _manual = <PhotoRef>[];

  /// Where a camera photo stands. [onPhone]: already in the log or in the album.
  PhotoSync stateOf(PhotoRef p, {bool onPhone = false}) {
    if (onPhone || log.has(p)) return PhotoSync.onPhone;
    if (activeName == p.name) return PhotoSync.active;
    if (failed.containsKey(p.name)) return PhotoSync.failed;
    if (_queued.contains(p.name)) return PhotoSync.queued;
    return (numberOf(p.name) ?? 0) > _base && enabled ? PhotoSync.queued : PhotoSync.camera;
  }

  /// Photos older than the point where auto-sync was switched on stay on the camera until asked for.
  Future<void> syncNow(List<PhotoRef> chosen) async {
    for (final p in chosen) {
      failed.remove(p.name);
      if (!_manual.any((m) => m.name == p.name)) _manual.add(p);
    }
    _notify();
    _kick();
  }

  /// Lists the camera again (when connected) so the Gallery tab can show what is still there.
  Future<void> refresh() async {
    if (link.state != LinkState.connected || link.status.wifi || _running) return;
    _fullWanted = true;
    _kick();
  }
  double? progress; // of the photo being fetched, 0..1
  String? error;
  bool get busy => _running;

  int? _lastSeq; // newest digital photo number seen in this connection
  int _base = -1;
  bool _running = false;
  bool _fullWanted = false;
  final _fast = <(String, String?)>[]; // (name, film to develop with)
  bool _started = false;
  bool _disposed = false;

  static int? numberOf(String name) {
    final m = RegExp(r'^digital_(\d+)\.jpe?g$', caseSensitive: false).firstMatch(name);
    return m == null ? null : int.parse(m.group(1)!);
  }

  void start() {
    if (_started) return;
    _started = true;
    _base = prefs?.getInt(_kBase) ?? -1;
    link.addListener(_onLink);
    _onLink();
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await prefs?.setBool(_kOn, v);
    if (v) {
      _lastSeq = null;
      _onLink();
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onLink() {
    if (!enabled || link.state != LinkState.connected) {
      _lastSeq = null;
      _retry?.cancel();
      return;
    }
    final s = link.status;
    if (s.wifi) return; // a Wi-Fi session is busy with the camera
    final seq = s.digitalSeq;
    if (_lastSeq == null) {
      _lastSeq = seq;
      if (_base < 0) {
        _base = seq; // first time on: only what is taken from now on
        prefs?.setInt(_kBase, _base);
      }
      _fullWanted = true;
      _kick();
    } else if (seq != _lastSeq) {
      final film = (s.flat && s.film.isNotEmpty) ? s.film : null;
      if (seq == _lastSeq! + 1) {
        _fast.add(('digital_$seq.jpg', film));
      } else {
        _fullWanted = true;
      }
      _lastSeq = seq;
      _kick();
    }
  }

  void _kick() {
    if (_running) return;
    _running = true;
    _run().whenComplete(() {
      _running = false;
      pending = 0;
      progress = null;
      _notify();
      if (_fullWanted || _fast.isNotEmpty) {
        _kick();
      } else {
        _scheduleRetry();
      }
    });
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (error == null) {
      _retries = 0;
      return;
    }
    if (_disposed || !enabled || link.state != LinkState.connected) return;
    final wait = pausedRetry * (1 << _retries.clamp(0, 4));
    final cap = const Duration(seconds: 60);
    _retries++;
    _retry = Timer(wait > cap ? cap : wait, () {
      if (_disposed || !enabled || link.state != LinkState.connected || _running) return;
      failed.clear();
      _fullWanted = true;
      _kick();
    });
  }

  Future<void> _run() async {
    while (_fullWanted || _fast.isNotEmpty || _manual.isNotEmpty) {
      if (link.state != LinkState.connected) {
        _fast.clear();
        _manual.clear();
        _fullWanted = false;
        return;
      }
      if (_manual.isNotEmpty) {
        final p = _manual.removeAt(0);
        _queued.add(p.name);
        pending = _manual.length + 1;
        _notify();
        try {
          await _fetchAndSave(p, null);
        } catch (e) {
          failed[p.name] = e.toString();
          error = e.toString();
        }
        _queued.remove(p.name);
        continue;
      }
      if (!enabled) _fast.clear(); // switched off: only the list for the Gallery tab
      if (_fast.isNotEmpty) {
        final (name, film) = _fast.removeAt(0);
        // show it in the Gallery right away as a tile that is being saved
        if (!cameraPhotos.any((c) => c.name == name)) cameraPhotos = [...cameraPhotos, PhotoRef('', name)];
        pending = _fast.length + 1;
        _notify();
        try {
          await _fetchAndSave(PhotoRef('', name), film);
        } catch (e) {
          error = e.toString();
          _fullWanted = true; // the file may not be readable yet: list again
          await Future<void>.delayed(retryDelay);
        }
        continue;
      }
      _fullWanted = false;
      try {
        final all = await link.listPhotos();
        cameraPhotos = all;
        _notify();
        final todo = [
          for (final p in all)
            if (enabled && (numberOf(p.name) ?? 0) > _base && !log.has(p)) p
        ]..sort((a, b) => (numberOf(a.name) ?? 0).compareTo(numberOf(b.name) ?? 0));
        pending = todo.length;
        _queued
          ..clear()
          ..addAll(todo.map((p) => p.name));
        _notify();
        for (final p in todo) {
          if (!enabled || link.state != LinkState.connected) break;
          try {
            await _fetchAndSave(p, null);
          } catch (e) {
            error = e.toString();
            failed[p.name] = e.toString();
            break; // try the rest next time
          }
          _queued.remove(p.name);
          pending--;
        }
        _queued.clear();
      } catch (e) {
        error = e.toString();
      }
    }
  }

  Future<void> _fetchAndSave(PhotoRef p, String? film) async {
    activeName = p.name;
    progress = 0;
    _notify();
    try {
      await _fetchAndSave0(p, film);
    } finally {
      activeName = null;
    }
  }

  Future<void> _fetchAndSave0(PhotoRef p, String? film) async {
    final bytes = await link.fetchPhoto(p.name, onProgress: (got, total) {
      progress = total == null || total == 0 ? null : got / total;
      _notify();
    });
    Uint8List out = bytes;
    final look = develop && film != null && lookOf != null ? lookOf!(film) : null;
    final dated = stamp?.on ?? false;
    // the film it was shot on: the camera's current one (digital photos carry no film in the name)
    final shotOn = film ?? (link.status.film.isEmpty ? null : link.status.film);
    final border = frame?.specFor(shotOn, number: frameNumberOf(p.name));
    if (look != null || dated || border != null) {
      // An undecodable photo (or one with nothing to do) is saved as it came, never lost.
      out = await developJpeg(bytes, look, dateStamp: dated, frame: border) ?? bytes;
    }
    if (geotag != null) out = await geotag!.apply(out);
    final base = p.name.replaceAll(RegExp(r'\.jpe?g$', caseSensitive: false), '');
    await saver.save(out, base);
    await log.add(PhotoRef('', p.name), bytes.length);
    saved++;
    lastSavedJpeg = out;
    lastSavedName = base;
    if (!cameraPhotos.any((c) => c.name == p.name)) cameraPhotos = [...cameraPhotos, PhotoRef('', p.name, bytes.length)];
    failed.remove(p.name);
    error = null;
    progress = null;
    _notify();
  }

  /// One line for the UI, or null when there is nothing to say.
  String? get line {
    if (!enabled) return null;
    if (error != null && !_running) return 'Sync paused: $error · retrying';
    if (_running && pending > 0) {
      final pc = progress == null ? '' : ' · ${(progress! * 100).round()}%';
      return 'Saving to gallery · $pending left$pc';
    }
    if (saved > 0) return 'Saved $saved new photo${saved == 1 ? '' : 's'} to the gallery';
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    link.removeListener(_onLink);
    super.dispose();
  }
}
