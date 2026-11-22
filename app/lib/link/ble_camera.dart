import 'dart:async';
import 'dart:convert';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import '../protocol.dart';
import 'camera_link.dart';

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

  /// Human-readable reason of the last failed connect (null if none).
  @override
  String? lastError;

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

  Future<bool> _permissions() async {
    final r = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse, // needed by Android <= 11 for scanning
    ].request();
    // On Android 12+ location is "denied/permanentlyDenied" but not required.
    return (r[Permission.bluetoothScan]?.isGranted ?? false) &&
        (r[Permission.bluetoothConnect]?.isGranted ?? false);
  }

  @override
  Future<void> connect() async {
    if (_state != LinkState.disconnected) return;
    lastError = null;
    _setState(LinkState.connecting);
    try {
      if (!await _permissions()) throw 'Bluetooth permission denied';
      _deviceId ??= await _scan();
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
  }

  Future<void> _refreshStatus() async {
    final s = CamStatus.parse(await _read(statusUuid));
    if (s != null) {
      _status = s;
      notifyListeners();
    }
  }

  void _onLost() {
    _teardown();
    _setState(LinkState.disconnected);
  }

  Future<void> _teardown() async {
    await _notify?.cancel();
    _notify = null;
    await _conn?.cancel(); // cancelling the connect stream disconnects
    _conn = null;
  }

  @override
  Future<void> disconnect() async {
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
}
