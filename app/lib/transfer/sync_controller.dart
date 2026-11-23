import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../link/camera_link.dart';
import '../look/develop.dart';
import '../look/film_look.dart';
import 'download_log.dart';
import 'photo_saver.dart';
import 'photo_source.dart';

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
    this.retryDelay = const Duration(seconds: 2),
  }) : enabled = prefs?.getBool(_kOn) ?? true;

  static const _kOn = 'sync.on';
  static const _kBase = 'sync.base';

  final CameraLink link;
  final PhotoSaver saver;
  final DownloadLog log;
  final FilmLook Function(String film)? lookOf;
  final SharedPreferences? prefs;
  final Duration retryDelay;

  bool enabled;

  /// Apply the phone look to photos taken in Flat mode (the camera sent them neutral).
  bool develop = true;

  int pending = 0, saved = 0;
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
      if (_fullWanted || _fast.isNotEmpty) _kick();
    });
  }

  Future<void> _run() async {
    while (_fullWanted || _fast.isNotEmpty) {
      if (!enabled || link.state != LinkState.connected) {
        _fast.clear();
        _fullWanted = false;
        return;
      }
      if (_fast.isNotEmpty) {
        final (name, film) = _fast.removeAt(0);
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
        final todo = [
          for (final p in all)
            if ((numberOf(p.name) ?? 0) > _base && !log.has(p)) p
        ]..sort((a, b) => (numberOf(a.name) ?? 0).compareTo(numberOf(b.name) ?? 0));
        pending = todo.length;
        _notify();
        for (final p in todo) {
          if (!enabled || link.state != LinkState.connected) break;
          try {
            await _fetchAndSave(p, null);
          } catch (e) {
            error = e.toString();
            break; // try the rest next time
          }
          pending--;
        }
      } catch (e) {
        error = e.toString();
      }
    }
  }

  Future<void> _fetchAndSave(PhotoRef p, String? film) async {
    progress = 0;
    _notify();
    final bytes = await link.fetchPhoto(p.name, onProgress: (got, total) {
      progress = total == null || total == 0 ? null : got / total;
      _notify();
    });
    Uint8List out = bytes;
    if (develop && film != null && lookOf != null) {
      // An undecodable photo is saved as it came, never lost.
      out = await developJpeg(bytes, lookOf!(film)) ?? bytes;
    }
    final base = p.name.replaceAll(RegExp(r'\.jpe?g$', caseSensitive: false), '');
    await saver.save(out, base);
    await log.add(PhotoRef('', p.name), bytes.length);
    saved++;
    error = null;
    progress = null;
    _notify();
  }

  /// One line for the UI, or null when there is nothing to say.
  String? get line {
    if (!enabled) return null;
    if (error != null && !_running) return 'Sync paused: $error';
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
    link.removeListener(_onLink);
    super.dispose();
  }
}
