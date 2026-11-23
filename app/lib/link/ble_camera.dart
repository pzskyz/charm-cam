import 'dart:async';
import 'dart:convert';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter/services.dart';
import '../protocol.dart';
import '../transfer/photo_source.dart';
import 'camera_link.dart';
import 'xfer.dart';

/// Real transport: talks to the camera over BLE as described in
/// docs/ble-protocol.md. NOT yet tested against hardware.
class BleCameraLink extends CameraLink {
  BleCameraLink({FlutterReactiveBle? ble}) : _ble = ble ?? FlutterReactiveBle();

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
      _deviceId = await _scan(); // always rescan: the camera's address may change after a reset
      await _open();
      await _loadAll();
      _setState(LinkState.connected);
    } catch (e) {
      lastError = e.toString();
      await _teardown();
      _setState(LinkState.disconnected);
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

  Future<void> _open() async {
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
            connectionTimeout: const Duration(seconds: 15))
        .listen((u) {
      if (u.connectionState == DeviceConnectionState.connected && !ready.isCompleted) {
        ready.complete();
      } else if (u.connectionState == DeviceConnectionState.disconnected) {
        if (!ready.isCompleted) {
          ready.completeError('Connection failed');
        } else {
          _onLost();
        }
      }
    }, onError: (Object e) {
      if (!ready.isCompleted) ready.completeError(e);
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
    for (final wait in const [1, 3, 6, 12]) {
      await Future<void>.delayed(Duration(seconds: wait));
      if (_userClosed) break;
      try {
        _deviceId = await _scan();
        await _open();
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
  }

  Future<void> _teardown() async {
    await _notify?.cancel();
    _notify = null;
    await _xferSub?.cancel();
    _xferSub = null;
    await _conn?.cancel(); // cancelling the connect stream disconnects
    _conn = null;
  }

  @override
  Future<void> disconnect() async {
    _userClosed = true;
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

  /// Requests run one at a time; a stalled one (no packet for 6 s) is aborted.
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
      idle = Timer(const Duration(seconds: 6), () {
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
}
