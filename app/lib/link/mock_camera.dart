import 'dart:async';
import 'dart:typed_data';
import '../protocol.dart';
import 'camera_link.dart';

const _factory = <String, FilmParams>{
  'natural': FilmParams(1, 0, 0, 0),
  'kodak': FilmParams(1, 2, 1, 6),
  'ilford': FilmParams(0, -2, 2, 2),
  'velvia': FilmParams(0, 2, 2, 0),
  'faded': FilmParams(2, -1, -1, 6),
  'cyano': FilmParams(0, 1, 1, 5),
  'redscale': FilmParams(0, 2, 1, 3),
  'xpro': FilmParams(-1, 2, 2, 4),
};

/// Simulates the firmware (ble.ino + controls.ino) closely enough to build
/// the UI without a board. Rules mirror actionXxx() in controls.ino.
class MockCameraLink extends CameraLink {
  MockCameraLink({this.latency = const Duration(milliseconds: 150)});

  final Duration latency;
  LinkState _state = LinkState.disconnected;
  CamStatus _status = const CamStatus(bonds: 1);
  late List<FilmParams> _presets = _factory.values.toList();
  Timer? _wifiTimer;
  bool _wifiPassIssued = false;
  int _passCounter = 0;

  @override
  LinkState get state => _state;
  @override
  CamStatus get status => _status;
  @override
  List<String> get films => _factory.keys.toList();
  @override
  List<FilmParams> get presets => List.unmodifiable(_presets);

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
      if (s.digital) return _capture(s.frames + 1, s.total);
      if (s.film.isEmpty || s.developed || s.frames >= s.total) {
        return CmdResult.blocked;
      }
      return _capture(s.frames + 1, s.total);
    }
    if (cmd == 'dev') {
      if (s.digital || s.film.isEmpty || s.developed || s.frames == 0) {
        return CmdResult.blocked;
      }
      _status = s.copyWith(frames: 0, developed: false); // fresh roll, same film
      return CmdResult.ok;
    }
    if (cmd.startsWith('film:')) {
      var id = cmd.substring(5);
      if (id == 'next') {
        final i = films.indexOf(s.film);
        id = films[(i + 1) % films.length];
      }
      if (!films.contains(id)) return CmdResult.bad;
      if (s.digital || s.rollInProgress) return CmdResult.blocked;
      _status = s.copyWith(film: id, frames: 0, developed: false);
      return CmdResult.ok;
    }
    switch (cmd) {
      case 'mode:analog':
      case 'mode:digital':
        _status = s.copyWith(digital: cmd == 'mode:digital');
        return CmdResult.ok;
      case 'flash:1':
      case 'flash:0':
        _status = s.copyWith(flash: cmd == 'flash:1');
        return CmdResult.ok;
      case 'wifi:1':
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
        _presets = _factory.values.toList();
        return CmdResult.ok;
      case 'pair:clear':
        _status = s.copyWith(bonds: 0);
        _state = LinkState.disconnected;
        return CmdResult.ok;
    }
    return CmdResult.bad;
  }

  CmdResult _capture(int frames, int total) {
    _status = _status.copyWith(frames: frames);
    return CmdResult.ok;
  }

  @override
  Future<bool> writePresets(List<FilmParams> p) async {
    await Future<void>.delayed(latency);
    // Round-trip through the wire format, like the real firmware validates it.
    final bytes = encodePresets(p);
    final ok = bytes.length == films.length * 4 &&
        decodePresets(bytes).every((f) => FilmParams.valid(f.brightness, f.saturation, f.contrast, f.effect));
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
