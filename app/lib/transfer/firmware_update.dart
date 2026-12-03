import 'dart:async';
import '../protocol.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../link/camera_link.dart';
import 'wifi_joiner.dart';

/// The firmware shipped inside the app (tools/bundle_firmware.sh), or none.
class FirmwareBundle {
  const FirmwareBundle(this.version, this.load);
  final String version;
  final Future<Uint8List> Function() load;

  /// Null when the app was built without a bundled firmware.
  static Future<FirmwareBundle?> fromAssets([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    try {
      final v = (await b.loadString('assets/firmware/version.txt')).trim();
      if (v.isEmpty) return null;
      await b.load('assets/firmware/charmcam.bin');   // present?
      return FirmwareBundle(v, () async => (await b.load('assets/firmware/charmcam.bin')).buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }
}

/// "1.3.0" vs "1.2.10": numeric, part by part. Unknown ('') is older than anything.
int compareVersions(String a, String b) {
  List<int> p(String v) => [for (final s in v.split('.')) int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0];
  if (a.isEmpty || b.isEmpty) return a.isEmpty ? (b.isEmpty ? 0 : -1) : 1;
  final x = p(a), y = p(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// Sends a firmware image to the camera's OTA endpoint (handlers.ino: POST /update, multipart).
abstract class FirmwareUploader {
  /// Throws when the camera does not answer 200.
  Future<void> upload(Uint8List bin, void Function(double) onProgress);
}

class HttpFirmwareUploader implements FirmwareUploader {
  HttpFirmwareUploader([this.base = 'http://192.168.4.1']);
  final String base;

  @override
  Future<void> upload(Uint8List bin, void Function(double) onProgress) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      const boundary = '----charmcam-fw-boundary';
      final head = 'Content-Disposition: form-data; name="update"; filename="charmcam.bin"\r\n'
          'Content-Type: application/octet-stream\r\n\r\n';
      final pre = '--$boundary\r\n$head'.codeUnits;
      final post = '\r\n--$boundary--\r\n'.codeUnits;
      final req = await client.postUrl(Uri.parse('$base/update'));
      req.headers.contentType = ContentType('multipart', 'form-data', parameters: {'boundary': boundary});
      req.contentLength = pre.length + bin.length + post.length;
      req.add(pre);
      const chunk = 16 * 1024;
      for (var i = 0; i < bin.length; i += chunk) {
        req.add(bin.sublist(i, i + chunk > bin.length ? bin.length : i + chunk));
        await req.flush();
        onProgress((i + chunk).clamp(0, bin.length) / bin.length);
      }
      req.add(post);
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(const SystemEncoding().decoder).join();
      if (res.statusCode != 200) throw 'Camera refused the update: ${body.trim()}';
    } finally {
      client.close(force: true);
    }
  }
}

enum FwPhase { idle, joining, uploading, rebooting, done, failed }

/// One firmware update: hotspot on, join it, upload, wait for the camera to come back on BLE
/// with the new version. The camera reboots by itself after a good upload.
class FirmwareUpdate extends ChangeNotifier {
  FirmwareUpdate({
    required this.link,
    required this.joiner,
    required this.bundle,
    FirmwareUploader? uploader,
    this.rebootTimeout = const Duration(seconds: 90),
  }) : uploader = uploader ?? HttpFirmwareUploader();

  final CameraLink link;
  final WifiJoiner joiner;
  final FirmwareBundle bundle;
  final FirmwareUploader uploader;
  final Duration rebootTimeout;

  FwPhase phase = FwPhase.idle;
  double progress = 0;
  String? error;

  void _set(FwPhase p, {String? err}) {
    phase = p;
    error = err;
    notifyListeners();
  }

  Future<void> run() async {
    if (phase != FwPhase.idle && phase != FwPhase.failed && phase != FwPhase.done) return;
    progress = 0;
    _set(FwPhase.joining);
    var joined = false;
    try {
      final bin = await bundle.load();
      await link.command('wifi:1');
      final refused = wifiRefusal(link.status);
      if (refused != null) throw refused;
      final creds = await link.readWifi();
      if (creds == null) throw 'The camera did not provide Wi-Fi credentials';
      await joiner.join(creds.ssid, creds.pass);
      joined = true;
      _set(FwPhase.uploading);
      await uploader.upload(bin, (p) {
        progress = p;
        notifyListeners();
      });
      _set(FwPhase.rebooting);
      await joiner.leave();
      joined = false;
      await _waitForVersion();
      _set(FwPhase.done);
    } catch (e) {
      if (joined) await joiner.leave();
      // The hotspot switches itself off after a while; ask now if the link is still up.
      if (link.state == LinkState.connected) {
        try {
          await link.command('wifi:0');
        } catch (_) {}
      }
      _set(FwPhase.failed, err: e.toString());
    }
  }

  /// The BLE link drops while the camera reboots and comes back by itself (auto-reconnect).
  Future<void> _waitForVersion() async {
    final until = DateTime.now().add(rebootTimeout);
    while (DateTime.now().isBefore(until)) {
      if (link.state == LinkState.connected && link.status.firmware == bundle.version) return;
      if (link.state == LinkState.disconnected) unawaited(link.autoConnect());
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (link.state == LinkState.connected && link.status.firmware.isNotEmpty) {
      // The new image did not prove itself and the bootloader went back (otaguard.ino).
      throw 'The camera came back with ${link.status.firmware}, not ${bundle.version}: it kept its previous firmware';
    }
    throw 'The camera did not come back with ${bundle.version} (it may still be restarting). '
        'If it never does: switch it off and on, it then starts its previous firmware';
  }
}
