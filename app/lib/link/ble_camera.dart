import 'dart:async';
import 'dart:convert';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../protocol.dart';
import '../transfer/photo_source.dart';
import 'camera_link.dart';
import 'xfer.dart';

/// Real transport: talks to the camera over BLE as described in
/// docs/ble-protocol.md.
class BleCameraLink extends CameraLink {
  BleCameraLink({FlutterReactiveBle? ble, SharedPreferences? prefs})
      : _ble = ble ?? FlutterReactiveBle(),
        _prefs = prefs;

  static const _kLast = 'ble.last';
  final SharedPreferences? _prefs;

  final FlutterReactiveBle _ble;
  final _service = Uuid.parse(serviceUuid);

  LinkState _state = LinkState.disconnected;
  CamStatus _status = const CamStatus();
  List<String> _films = const [];
  List<FilmParams> _presets = const [];
  String? _deviceId;
  StreamSubscription<ConnectionStateUpdate>? _conn;
  StreamSubscription<List<int>>? _notify;
  StreamSubscription<List<int>>? _xferSub;
  final _xferIn = StreamController<List<int>>.broadcast(sync: true);
  Future<void> _xferQueue = Future.value();

  /// Human-readable reason of the last failed connect (null if none).
  @override
  String? lastError;

  Timer? _retry;
  int _retries = 0;
  // False once the OS told us the link is gone. Cancelling a characteristic subscription after that
  // makes flutter_reactive_ble throw an UndeliverableException on the main thread and kills the app
  // ("Disconnected ... status 8"), so [_teardown] only cancels them while the link is up.
  bool _linkUp = false;
  bool _reconnecting = false;
  bool _userClosed = false;
  @override
  bool get reconnecting => _reconnecting;

  @override
  LinkState get state => _state;
  @override
  CamStatus get status => _status;
  @override
  List<String> get films => _films;
  @override
  List<FilmParams> get presets => _presets;

  QualifiedCharacteristic _ch(String uuid) => QualifiedCharacteristic(
      serviceId: _service, characteristicId: Uuid.parse(uuid), deviceId: _deviceId!);

  void _setState(LinkState s) {
    _state = s;
    notifyListeners();
  }

  static const _perm = MethodChannel('charmcam/perm');

  /// Android 12+: BLUETOOTH_SCAN/CONNECT; older: fine location (MainActivity.kt).
  Future<bool> _permissions() async => await _perm.invokeMethod<bool>('ble') ?? false;

  @override
  Future<void> connect() async {
    if (_state != LinkState.disconnected) return;
    _userClosed = false;
    lastError = null;
    _setState(LinkState.connecting);
    try {
      if (!await _permissions()) throw 'Bluetooth permission denied';
      await _ble.initialize(); // required before the first scan
      await _reach();
      await _loadAll();
      _setState(LinkState.connected);
    } catch (e) {
      lastError = e.toString();
      await _teardown();
      _setState(LinkState.disconnected);
    }
  }

  /// Opens the link to the camera. First the address that worked last time, straight
  /// away: that also works when the camera is not advertising (it already holds a link
  /// to this phone, e.g. the app was restarted) and saves a scan. Only if that fails,
  /// scan (the address may have changed after a reset).
  Future<void> _reach() async {
    final last = _deviceId ?? _prefs?.getString(_kLast);
    if (last != null) {
      _deviceId = last;
      try {
        await _open(timeout: const Duration(seconds: 6));
        return;
      } catch (_) {
        await _teardown();
      }
    }
    _deviceId = await _scan();
    await _open();
    await _prefs?.setString(_kLast, _deviceId!);
  }

  /// Called when the app starts and whenever it comes back to the foreground: connects
  /// again to a camera this phone has connected to before. Never pops up a pairing flow
  /// for an unknown camera, and respects an explicit Disconnect.
  @override
  Future<void> autoConnect() async {
    if (_state != LinkState.disconnected || _userClosed) return;
    if (_prefs?.getString(_kLast) == null) return;
    await connect();
    if (_state == LinkState.connected) {
      _retries = 0;
      _retry?.cancel();
    } else {
      _scheduleRetry();
    }
  }

  Future<String> _scan() async {
    final found = await _ble
        .scanForDevices(withServices: [_service], scanMode: ScanMode.lowLatency)
        .first
        .timeout(const Duration(seconds: 12),
            onTimeout: () => throw 'Camera not found (is it on and in range?)');
    return found.id;
  }

  Future<void> _open({Duration timeout = const Duration(seconds: 15)}) async {
    final ready = Completer<void>();
    _conn = _ble
        .connectToDevice(
            id: _deviceId!,
            servicesWithCharacteristicsToDiscover: {
              _service: [
                Uuid.parse(statusUuid),
                Uuid.parse(commandUuid),
                Uuid.parse(filmsUuid),
                Uuid.parse(presetsUuid),
                Uuid.parse(wifiUuid),
                Uuid.parse(xferUuid),
              ]
            },
            connectionTimeout: timeout)
        .listen((u) {
      if (u.connectionState == DeviceConnectionState.connected && !ready.isCompleted) {
        _linkUp = true;
        ready.complete();
      } else if (u.connectionState == DeviceConnectionState.disconnected) {
        _linkUp = false;
        if (!ready.isCompleted) {
          ready.completeError('Connection failed');
        } else {
          _onLost();
        }
      }
    }, onError: (Object e) {
      if (!ready.isCompleted) {
        ready.completeError(e);
      } else {
        _linkUp = false; // e.g. "status 8": the link is gone; reconnect like for a plain disconnect
        _onLost();
      }
    });
    await ready.future;
    // Android caches the GATT table per device; after a firmware update that adds
    // characteristics the old table is served ("characteristic not found"). Drop it.
    try {
      await _ble.clearGattCache(_deviceId!);
      await _ble.discoverAllServices(_deviceId!);
    } catch (_) {/* not fatal: iOS / older plugin paths */}
    // The firmware only notifies the full JSON when it fits in one packet.
    try {
      await _ble.requestMtu(deviceId: _deviceId!, mtu: 247);
    } catch (_) {/* not fatal: the hint path covers small MTUs */}
  }

  /// Every characteristic needs an encrypted link, so the first read triggers
  /// Android's pairing dialog. Retry while the bond is being created.
  Future<List<int>> _read(String uuid) async {
    Object? last;
    for (var i = 0; i < 4; i++) {
      try {
        return await _ble.readCharacteristic(_ch(uuid));
      } catch (e) {
        last = e;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    throw 'Could not read the camera (not paired? hold the Wi-Fi button 6 s first): $last';
  }

  Future<void> _loadAll() async {
    _films = parseFilms(await _read(filmsUuid));
    _presets = decodePresets(await _read(presetsUuid));
    await _refreshStatus();
    try {
      // The camera has no clock: give it ours so its photos carry a date (older firmware says "bad").
      await _ble.writeCharacteristicWithResponse(_ch(commandUuid), value: utf8.encode(clockCommand(DateTime.now())));
    } catch (_) {}
    _notify = _ble.subscribeToCharacteristic(_ch(statusUuid)).listen((bytes) {
      final s = CamStatus.parse(bytes);
      if (s != null) {
        _status = s;
        notifyListeners();
      } else {
        _refreshStatus(); // {"u":1} hint: read the full JSON
      }
    }, onError: (Object _) {});
    // One long-lived subscription; every transfer listens to [_xferIn].
    _xferSub = _ble.subscribeToCharacteristic(_ch(xferUuid)).listen(_xferIn.add, onError: (Object _) {});
  }

  Future<void> _refreshStatus() async {
    final s = CamStatus.parse(await _read(statusUuid));
    if (s != null) {
      _status = s;
      notifyListeners();
    }
  }

  /// The camera went away (out of range, reset, ...). Try to come back a few
  /// times before giving up, so an open editor keeps working meanwhile.
  Future<void> _onLost() async {
    if (_userClosed || _reconnecting) return;
    _reconnecting = true;
    await _teardown();
    _setState(LinkState.connecting);
    Object? lastCause;
    for (final wait in const [1, 2, 4, 8, 15, 30]) {
      await Future<void>.delayed(Duration(seconds: wait));
      if (_userClosed) break;
      try {
        await _reach();
        await _loadAll();
        _reconnecting = false;
        _setState(LinkState.connected);
        return;
      } catch (e) {
        lastCause = e;
        await _teardown();
      }
    }
    _reconnecting = false;
    lastError = 'Connection to the camera was lost${lastCause == null ? '' : ' ($lastCause)'}';
    _setState(LinkState.disconnected);
    _scheduleRetry();
  }

  /// The camera may be switched off or out of range: keep looking
  /// now and then for a few minutes, so it comes back without a tap. Resume / Connect cover the rest.
  void _scheduleRetry() {
    _retry?.cancel();
    if (_userClosed || _retries >= 8) return;
    _retries++;
    _retry = Timer(const Duration(seconds: 45), autoConnect);
  }

  Future<void> _teardown() async {
    if (_linkUp) {
      await _notify?.cancel();
      await _xferSub?.cancel();
    } // else: the native side already ended them; their onError handlers swallow the error
    _notify = null;
    _xferSub = null;
    _linkUp = false;
    await _conn?.cancel(); // cancelling the connect stream disconnects
    _conn = null;
  }

  @override
  Future<void> disconnect() async {
    _userClosed = true;
    _retry?.cancel();
    await _teardown();
    _setState(LinkState.disconnected);
  }

  @override
  Future<void> command(String cmd) async {
    if (_state != LinkState.connected) return;
    await _ble.writeCharacteristicWithResponse(_ch(commandUuid), value: utf8.encode(cmd));
    if (cmd == 'presets:reset') {
      _presets = decodePresets(await _read(presetsUuid));
      notifyListeners();
    }
    if (cmd == 'pair:clear') await disconnect();
  }

  @override
  Future<bool> writePresets(List<FilmParams> p) async {
    if (_state != LinkState.connected) return false;
    await _ble.writeCharacteristicWithResponse(_ch(presetsUuid), value: encodePresets(p));
    // The camera answers via Status.res; confirm by reading the table back.
    final back = decodePresets(await _read(presetsUuid));
    final ok = back.length == p.length &&
        List.generate(p.length, (i) => back[i] == p[i]).every((e) => e);
    if (ok) {
      _presets = back;
      notifyListeners();
    }
    return ok;
  }

  @override
  Future<WifiCreds?> readWifi() async {
    if (_state != LinkState.connected) return null;
    // Firmware publishes the credentials from its main loop after `wifi:1`.
    for (var i = 0; i < 5; i++) {
      final j = jsonDecode(utf8.decode(await _read(wifiUuid)));
      if (j is Map && j['ssid'] != null) {
        return WifiCreds(j['ssid'] as String, j['pass'] as String? ?? '');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return null;
  }

  // ---- photo transfer (Xfer characteristic) --------------------------

  /// Requests run one at a time; a stalled one (no packet for 15 s) is aborted. The camera sends from
  /// its main loop, which a photo blocks for a few seconds (longer in night mode or with bracketing).
  Future<Uint8List> _xfer(String request, void Function(int, int?)? onProgress) {
    final r = _xferQueue.then((_) => _xferRun(request, onProgress));
    _xferQueue = r.then((_) {}, onError: (_) {});
    return r;
  }

  Future<Uint8List> _xferRun(String request, void Function(int, int?)? onProgress) async {
    if (_state != LinkState.connected) throw 'Not connected to the camera';
    final asm = XferAssembler(onProgress: onProgress);
    final done = Completer<Uint8List>();
    Timer? idle;
    void arm() {
      idle?.cancel();
      idle = Timer(const Duration(seconds: 15), () {
        if (!done.isCompleted) done.completeError('The camera stopped answering');
      });
    }

    final sub = _xferIn.stream.listen((p) {
      if (done.isCompleted) return;
      try {
        asm.add(p);
        arm();
        if (asm.done) done.complete(asm.bytes);
      } catch (e) {
        done.completeError(e);
      }
    });
    arm();
    try {
      await _ble.writeCharacteristicWithResponse(_ch(xferUuid), value: utf8.encode(request));
      return await done.future;
    } catch (e) {
      try {
        await _ble.writeCharacteristicWithResponse(_ch(xferUuid), value: utf8.encode('stop'));
      } catch (_) {}
      rethrow;
    } finally {
      idle?.cancel();
      await sub.cancel();
    }
  }

  @override
  Future<List<PhotoRef>> listPhotos() async {
    final text = utf8.decode(await _xfer('ls', null));
    final out = <PhotoRef>[];
    for (final line in const LineSplitter().convert(text)) {
      final t = line.split('\t');
      if (t.length == 2 && t[0].isNotEmpty) out.add(PhotoRef('', t[0], int.tryParse(t[1])));
    }
    return out;
  }

  @override
  Future<Uint8List> fetchPhoto(String name, {void Function(int got, int? total)? onProgress}) =>
      _xfer('get:$name', onProgress);

  @override
  Future<String> fetchLog() async => utf8.decode(await _xfer('log', null), allowMalformed: true);
}
