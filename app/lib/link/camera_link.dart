import 'package:flutter/foundation.dart';
import '../protocol.dart';
import '../transfer/photo_source.dart';

enum LinkState { disconnected, connecting, connected }

class WifiCreds {
  final String ssid, pass;
  const WifiCreds(this.ssid, this.pass);
}

/// Transport-independent view of one camera. The UI only talks to this;
/// [MockCameraLink] simulates the firmware, a BLE implementation will follow
/// the same contract (docs/ble-protocol.md).
abstract class CameraLink extends ChangeNotifier {
  LinkState get state;
  CamStatus get status;
  List<String> get films;
  List<FilmParams> get presets;

  /// True while the link is being re-established after an unexpected drop
  /// ([state] is then `connecting`). The UI keeps its screens and drafts.
  bool get reconnecting => false;

  /// Why the last connect attempt failed, if it did.
  String? get lastError => null;

  Future<void> connect();

  /// Reconnect to the camera used before, if any (app start / back to foreground).
  Future<void> autoConnect() async {}
  Future<void> disconnect();

  /// Writes a text command (`cap`, `film:kodak`, …). The outcome shows up in
  /// [status].res.
  Future<void> command(String cmd);

  /// Writes the whole preset table. Returns false if the camera rejected it.
  Future<bool> writePresets(List<FilmParams> p);

  /// Reads the Wi-Fi characteristic (valid after `wifi:1`).
  Future<WifiCreds?> readWifi();

  /// Loose (digital-mode) photos on the camera with their sizes, over BLE.
  /// Throws if the camera or the link does not support it.
  Future<List<PhotoRef>> listPhotos() => throw UnsupportedError('No photo transfer over this link');

  /// One photo over BLE, checked (length + CRC). [onProgress] gets bytes so far / total.
  Future<Uint8List> fetchPhoto(String name, {void Function(int got, int? total)? onProgress}) =>
      throw UnsupportedError('No photo transfer over this link');

  /// The camera's recent log lines (firmware 1.7.2+), oldest first.
  Future<String> fetchLog() => throw UnsupportedError('This camera cannot send its log');
}
