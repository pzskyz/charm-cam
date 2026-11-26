import 'dart:async';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../films_data.dart';
import '../protocol.dart';
import '../transfer/photo_source.dart';
import 'camera_link.dart';

/// Simulates the firmware (ble.ino + controls.ino) closely enough to build
/// the UI without a board. Rules mirror actionXxx() in controls.ino.
class MockCameraLink extends CameraLink {
  MockCameraLink({this.latency = const Duration(milliseconds: 150)});

  final Duration latency;
  LinkState _state = LinkState.disconnected;
  CamStatus _status = const CamStatus(bonds: 1, size: 'vga', sizeMax: 'svga', idleSec: 10, sdFreeMb: 7420, sdTotalMb: 7580, lastKb: 0, expUs: 0, rollCount: 0, battery: 76, batteryMv: 3920);
  late List<FilmParams> _presets = [for (final f in factoryFilms) f.factory];
  Timer? _wifiTimer;
  bool _wifiPassIssued = false;
  int _passCounter = 0;

  @override
  LinkState get state => _state;
  @override
  CamStatus get status => _status;
  @override
  List<String> get films => [for (final f in factoryFilms) f.id];
  @override
  List<FilmParams> get presets => List.unmodifiable(_presets);

  /// Tests: pretend the camera reported [s].
  void debugSetStatus(CamStatus s) => _set(s);

  Timer? _selfTimer, _intervalTimer;

  void _set(CamStatus s) {
    _status = s;
    notifyListeners();
  }

  @override
  Future<void> connect() async {
    _state = LinkState.connecting;
    notifyListeners();
    await Future<void>.delayed(latency * 4);
    _state = LinkState.connected;
    notifyListeners();
  }

  @override
  Future<void> disconnect() async {
    _wifiTimer?.cancel();
    _selfTimer?.cancel();
    _intervalTimer?.cancel();
    _state = LinkState.disconnected;
    notifyListeners();
  }

  @override
  Future<void> command(String cmd) async {
    await Future<void>.delayed(latency);
    if (_state != LinkState.connected) return;
    final res = _run(cmd); // _run replaces _status, so evaluate it first
    _set(_status.copyWith(res: res));
  }

  CmdResult _run(String cmd) {
    final s = _status;
    if (cmd == 'cap') {
      if (s.digital) {
        // bracketing: 3 photos per press (not while the auto exposure is locked)
        final n = s.bracket && !(s.lock == 2 && (s.expUs ?? 0) == 0) ? 3 : 1;
        for (var i = 1; i < n; i++) {
          _capture(_status.frames + 1, s.total);
        }
        return _capture(_status.frames + 1, s.total);
      }
      if (s.film.isEmpty || s.developed || s.frames >= s.total) {
        return CmdResult.blocked;
      }
      return _capture(s.frames + 1, s.total);
    }
    if (cmd == 'dev') {
      if (s.digital || s.film.isEmpty || s.developed || s.frames == 0) {
        return CmdResult.blocked;
      }
      _status = s.copyWith(frames: 0, developed: false, rollCount: (s.rollCount ?? 0) + 1); // fresh roll, same film
      return CmdResult.ok;
    }
    if (cmd.startsWith('film:')) {
      var id = cmd.substring(5);
      if (id == 'next') {
        final i = films.indexOf(s.film);
        id = films[(i + 1) % films.length];
      }
      if (!films.contains(id)) return CmdResult.bad;
      // digital: just the sensor look for the next photos (no roll); analog: a fresh roll
      if (s.digital) {
        _status = s.copyWith(film: id);
        return CmdResult.ok;
      }
      if (s.rollInProgress) return CmdResult.blocked;
      _status = s.copyWith(film: id, frames: 0, developed: false);
      return CmdResult.ok;
    }
    switch (cmd) {
      case 'mode:analog':
      case 'mode:digital':
        final d = cmd == 'mode:digital';
        _status = s.copyWith(digital: d, lock: d ? null : 0, bracket: d ? null : false);
        return CmdResult.ok;
      case final c when c.startsWith('exp:'):
        final us = int.tryParse(c.substring(4));
        if (us == null || (us != 0 && (us < 50 || us > 1000000))) return CmdResult.bad;
        _status = s.copyWith(expUs: us, lock: 0);
        return CmdResult.ok;
      case final c when c.startsWith('iso:'):
        final iso = int.tryParse(c.substring(4));
        if (iso == null || (iso != 0 && (iso < 100 || iso > 3200))) return CmdResult.bad;
        _status = s.copyWith(iso: iso, lock: 0);
        return CmdResult.ok;
      case final c when c.startsWith('wb:'):
        final v = c == 'wb:film' ? -1 : int.tryParse(c.substring(3));
        if (v == null || v < -1 || v > 4 || c == 'wb:-1') return CmdResult.bad;
        _status = s.copyWith(wb: v, lock: 0);
        return CmdResult.ok;
      case final c when c.startsWith('q:'):
        final q = int.tryParse(c.substring(2));
        if (q == null || q < 0 || q > 2) return CmdResult.bad;
        _status = s.copyWith(quality: q);
        return CmdResult.ok;
      case final c when c.startsWith('night:'):
        final n = int.tryParse(c.substring(6));
        if (n == null || n < 0 || n > 2) return CmdResult.bad;
        if (n > 0 && !s.digital) return CmdResult.blocked;
        _status = s.copyWith(night: n, lock: 0);
        return CmdResult.ok;
      case final c when c.startsWith('burst:'):
        final n = int.tryParse(c.substring(6));
        if (n == null || n < 2 || n > 8) return CmdResult.bad;
        if (!s.digital) return CmdResult.blocked;
        final first = s.digitalSeq + 1;
        for (var i = 0; i < n; i++) {
          _capture(_status.frames + 1, s.total);
        }
        _status = _status.copyWith(burstFirst: first, burstCount: n);
        return CmdResult.ok;
      case 'bkt:1':
      case 'bkt:0':
        if (!s.digital && cmd == 'bkt:1') return CmdResult.blocked;
        _status = s.copyWith(bracket: cmd == 'bkt:1');
        return CmdResult.ok;
      case 'lock:0':
        _status = s.copyWith(lock: 0);
        return CmdResult.ok;
      case 'lock:1':
        if (!s.digital) return CmdResult.blocked;
        if (s.lock != 0) return CmdResult.ok;
        _status = s.copyWith(lock: 1);
        Timer(latency * 4, () {
          if (_status.lock == 1) _set(_status.copyWith(lock: 2));
        });
        return CmdResult.ok;
      case 'flash:1':
      case 'flash:0':
        _status = s.copyWith(flash: cmd == 'flash:1');
        return CmdResult.ok;
      case final c when c.startsWith('time:'):
        return RegExp(r'^time:\d{10,},-?\d{1,4}$').hasMatch(c) ? CmdResult.ok : CmdResult.bad;
      case final c when c.startsWith('timer:'):
        final n = int.tryParse(c.substring(6));
        if (n == null || (n != 0 && (n < 2 || n > 60))) return CmdResult.bad;
        _selfTimer?.cancel();
        if (n == 0) {
          _status = s.copyWith(timerLeft: 0);
          return CmdResult.ok;
        }
        _status = s.copyWith(timerLeft: n);
        _selfTimer = Timer.periodic(const Duration(seconds: 1), (t) {
          final left = _status.timerLeft - 1;
          if (left > 0) return _set(_status.copyWith(timerLeft: left));
          t.cancel();
          _status = _status.copyWith(timerLeft: 0);
          final r = _run('cap');   // before reading _status: the capture changes it
          _set(_status.copyWith(res: r));
        });
        return CmdResult.ok;
      case final c when c.startsWith('interval:'):
        _intervalTimer?.cancel();
        if (c == 'interval:0') {
          _status = s.copyWith(intervalSec: 0);
          return CmdResult.ok;
        }
        final m = RegExp(r'^interval:(\d{1,4}),(\d{1,4})$').firstMatch(c);
        final every = int.tryParse(m?.group(1) ?? ''), total = int.tryParse(m?.group(2) ?? '');
        if (every == null || total == null || every < 5 || every > 3600) return CmdResult.bad;
        _status = s.copyWith(intervalSec: every, intervalCount: 0, intervalTotal: total);
        _intervalTimer = Timer.periodic(Duration(seconds: every), (t) {
          final r = _run('cap');
          final done = _status.intervalCount + 1;
          final stop = r != CmdResult.ok || (_status.intervalTotal > 0 && done >= _status.intervalTotal);
          if (stop) t.cancel();
          _set(_status.copyWith(intervalCount: r == CmdResult.ok ? done : _status.intervalCount, intervalSec: stop ? 0 : null, res: r));
        });
        return CmdResult.ok;
      case 'find':
      case 'find:0':
        return CmdResult.ok;
      case 'wake':
        _status = s.copyWith(power: 0);
        return CmdResult.ok;
      case 'flat:1':
      case 'flat:0':
        _status = s.copyWith(flat: cmd == 'flat:1');
        return CmdResult.ok;
      case final c when c.startsWith('size:'):
        final id = c.substring(5);
        final want = photoSizes.indexWhere((p) => p.id == id);
        final max = photoSizes.indexWhere((p) => p.id == s.sizeMax);
        if (want < 0 || want > max) return CmdResult.bad;
        _status = s.copyWith(size: id);
        return CmdResult.ok;
      case final c when c.startsWith('idle:'):
        final n = int.tryParse(c.substring(5));
        if (n == null || n < 0 || n > 3600) return CmdResult.bad;
        _status = s.copyWith(idleSec: n);
        return CmdResult.ok;
      case 'wifi:1':
        if (!s.wifi && s.battery >= 0 && s.battery < batteryLowWifiPct) return CmdResult.blocked;
        _wifiPassIssued = true;
        _passCounter++;
        _wifiTimer?.cancel();
        _wifiTimer = Timer(const Duration(minutes: 2), () => _set(_status.copyWith(wifi: false)));
        _status = s.copyWith(wifi: true);
        return CmdResult.ok;
      case 'wifi:0':
        _wifiTimer?.cancel();
        _wifiPassIssued = false;
        _status = s.copyWith(wifi: false);
        return CmdResult.ok;
      case 'presets:reset':
        _presets = [for (final f in factoryFilms) f.factory];
        return CmdResult.ok;
      case 'pair:clear':
        _status = s.copyWith(bonds: 0);
        _state = LinkState.disconnected;
        return CmdResult.ok;
    }
    return CmdResult.bad;
  }

  /// Digital photos on the fake SD card: name -> bytes.
  final photos = <String, Uint8List>{};

  /// Pretend [n] photos were taken while the app was not connected.
  void addPhotos(int n) {
    for (var i = 0; i < n; i++) {
      _addPhoto();
    }
    _status = _status.copyWith(frames: _status.frames + n);
  }

  void _addPhoto() {
    final n = _status.digitalSeq + 1;
    _status = _status.copyWith(digitalSeq: n);
    final pic = img.Image(width: 16, height: 12)..clear(img.ColorRgb8((n * 40) & 255, 120, 200));
    photos['digital_$n.jpg'] = Uint8List.fromList(img.encodeJpg(pic));
  }

  CmdResult _capture(int frames, int total) {
    if (_status.digital) _addPhoto();
    final ex = _status.expUs ?? 0, iso = _status.iso;
    _status = _status.copyWith(frames: frames, lastExpUs: ex > 0 ? ex : 8333, lastIso: iso > 0 ? iso : 200);
    return CmdResult.ok;
  }

  @override
  Future<String> fetchLog() async {
    await Future<void>.delayed(latency);
    if (_state != LinkState.connected) throw 'Not connected';
    return '[0:01] Charm-Cam starting...\n[0:03] Camera initialised OK\n[0:04] BLE: advertising=1 as Charm-Cam, 1 bond(s)\n'
        '[0:12] Idle 10 s: standby (BLE stays connected)\n';
  }

  @override
  Future<List<PhotoRef>> listPhotos() async {
    await Future<void>.delayed(latency);
    if (_state != LinkState.connected) throw 'Not connected';
    return [for (final e in photos.entries) PhotoRef('', e.key, e.value.length)];
  }

  @override
  Future<Uint8List> fetchPhoto(String name, {void Function(int got, int? total)? onProgress}) async {
    await Future<void>.delayed(latency);
    if (_state != LinkState.connected) throw 'Not connected';
    final b = photos[name];
    if (b == null) throw 'Photo not found on the camera';
    onProgress?.call(b.length, b.length);
    return b;
  }

  @override
  Future<bool> writePresets(List<FilmParams> p) async {
    await Future<void>.delayed(latency);
    // Round-trip through the wire format, like the real firmware validates it.
    final bytes = encodePresets(p);
    final ok = bytes.length == films.length * presetStride &&
        decodePresets(bytes).every(FilmParams.valid);
    if (ok) {
      _presets = decodePresets(Uint8List.fromList(bytes));
      _set(_status.copyWith(res: CmdResult.ok));
    } else {
      _set(_status.copyWith(res: CmdResult.bad));
    }
    return ok;
  }

  @override
  Future<WifiCreds?> readWifi() async {
    await Future<void>.delayed(latency);
    if (!_wifiPassIssued) return null;
    return WifiCreds('Charm-Cam', 'mock${_passCounter.toString().padLeft(8, '0')}');
  }
}

/// Mock mode live view: a few colour frames a second in the camera's MJPEG framing.
Future<Stream<List<int>>> mockLiveStream(Uri url) async {
  var n = 0;
  return Stream<List<int>>.periodic(const Duration(milliseconds: 200), (_) {
    n++;
    final pic = img.Image(width: 64, height: 48)..clear(img.ColorRgb8((n * 25) & 255, 90, 160));
    final jpg = img.encodeJpg(pic);
    return [...'--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpg.length}\r\n\r\n'.codeUnits, ...jpg, 13, 10];
  });
}
