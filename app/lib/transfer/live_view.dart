import 'dart:async';
import '../protocol.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../link/camera_link.dart';
import 'wifi_joiner.dart';

/// Splits the camera's MJPEG stream (stream.ino) into JPEG frames. Each part is
/// `--frame\r\nContent-Type: image/jpeg\r\nContent-Length: N\r\n\r\n<N bytes>\r\n`.
class MjpegParser {
  final _buf = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);

  /// Feeds bytes in; returns the frames completed by them (oldest first).
  List<Uint8List> add(List<int> chunk) {
    _buf.add(_pending);
    _buf.add(chunk);
    var data = _buf.takeBytes();
    final out = <Uint8List>[];
    var pos = 0;
    while (true) {
      final headEnd = _find(data, const [13, 10, 13, 10], pos);
      if (headEnd < 0) break;
      final head = String.fromCharCodes(data.sublist(pos, headEnd)).toLowerCase();
      final m = RegExp(r'content-length:\s*(\d+)').firstMatch(head);
      if (m == null) {
        pos = headEnd + 4;   // not a frame header (preamble): skip it
        continue;
      }
      final len = int.parse(m.group(1)!);
      final start = headEnd + 4;
      if (data.length < start + len) break;   // wait for the rest
      out.add(Uint8List.sublistView(data, start, start + len));
      pos = start + len;
    }
    _pending = Uint8List.fromList(data.sublist(pos));
    if (_pending.length > 4 << 20) _pending = Uint8List(0);   // garbage: start over
    return out;
  }

  static int _find(Uint8List d, List<int> pat, int from) {
    outer:
    for (var i = from; i <= d.length - pat.length; i++) {
      for (var j = 0; j < pat.length; j++) {
        if (d[i + j] != pat[j]) continue outer;
      }
      return i;
    }
    return -1;
  }
}

enum LivePhase { idle, joining, live, webcam, failed }

typedef StreamOpener = Future<Stream<List<int>>> Function(Uri url);

Future<Stream<List<int>>> _httpOpen(Uri url) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final req = await c.getUrl(url);
  final res = await req.close();
  if (res.statusCode != 200) {
    throw res.statusCode == 503 ? 'Someone else is watching the camera (one viewer at a time)' : 'Camera answered ${res.statusCode}';
  }
  return res;
}

/// Viewfinder over the camera hotspot: BLE `wifi:1` -> join -> MJPEG from port 81. "Webcam" mode
/// hands the stream over to a computer: the phone leaves, the hotspot stays on.
class LiveViewController extends ChangeNotifier {
  LiveViewController({required this.link, required this.joiner, StreamOpener? open, this.base = 'http://192.168.4.1:81'})
      : _open = open ?? _httpOpen;

  final CameraLink link;
  final WifiJoiner joiner;
  final StreamOpener _open;
  final String base;

  LivePhase phase = LivePhase.idle;
  String? error;
  String step = '';
  Uint8List? frame;
  double fps = 0;
  String ssid = '', pass = '';
  String size = 'vga';
  /// Pause between connection attempts.
  Duration retryDelay = const Duration(milliseconds: 800);

  static bool _older(String a, String b) {
    final x = a.split('.').map((e) => int.tryParse(e) ?? 0).toList(), y = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
      if (p != q) return p < q;
    }
    return false;
  }

  StreamSubscription<List<int>>? _sub;
  bool _joined = false, _closed = false;
  final _times = <DateTime>[];

  String get pageUrl => '$base/';
  String get streamUrl => '$base/stream';

  void _set(LivePhase p, {String? err}) {
    phase = p;
    error = err;
    if (!_closed) notifyListeners();
  }

  Future<void> start() async {
    if (phase == LivePhase.joining || phase == LivePhase.live) return;
    step = 'Starting the camera hotspot…';
    _set(LivePhase.joining);
    try {
      final fw = link.status.firmware;
      if (fw.isNotEmpty && _older(fw, '1.5.0')) {
        throw 'The camera runs firmware $fw: live view needs 1.5.0 or newer (Camera settings → Update)';
      }
      await link.command('wifi:1');
      final refused = wifiRefusal(link.status);
      if (refused != null) throw refused;
      final c = await link.readWifi();
      if (c == null) throw 'The camera did not provide Wi-Fi credentials';
      ssid = c.ssid;
      pass = c.pass;
      if (!_joined) {
        step = 'Joining ${c.ssid}…';
        notifyListeners();
        await joiner.join(c.ssid, c.pass);
        _joined = true;
      }
      await _watch();
    } catch (e) {
      await _leave(stopWifi: true);
      _set(LivePhase.failed, err: e.toString());
    }
  }

  Future<void> _watch() async {
    step = 'Opening the live view…';
    notifyListeners();
    await _sub?.cancel();
    final parser = MjpegParser();
    // Right after joining, Android may not route to the hotspot yet: try a few times.
    Stream<List<int>>? s;
    Object? last;
    for (var i = 0; i < 4 && s == null; i++) {
      try {
        s = await _open(Uri.parse('$streamUrl?size=$size'));
      } on SocketException catch (e) {
        last = e;
        await Future<void>.delayed(retryDelay);
      }
    }
    if (s == null) throw 'Could not reach the live view on the camera (port 81): $last';
    _set(LivePhase.live);
    _sub = s.listen((chunk) {
      final frames = parser.add(chunk);
      if (frames.isEmpty) return;
      frame = frames.last;
      final now = DateTime.now();
      _times.add(now);
      _times.removeWhere((t) => now.difference(t) > const Duration(seconds: 2));
      fps = _times.length / 2;
      if (!_closed) notifyListeners();
    }, onError: (Object e) {
      if (phase == LivePhase.live) _set(LivePhase.failed, err: 'Live view stopped: $e');
    }, onDone: () {
      if (phase == LivePhase.live) _set(LivePhase.failed, err: 'The camera ended the live view');
    });
  }

  /// Another size: the stream is reopened.
  Future<void> setSize(String id) async {
    size = id;
    if (phase != LivePhase.live) return;
    try {
      await _sub?.cancel();
      _sub = null;
      await _watch();
    } catch (e) {
      _set(LivePhase.failed, err: e.toString());
    }
  }

  /// Leaves the stream to a computer: the phone stops watching and leaves the hotspot, which stays on
  /// (it switches itself off 5 min after the last viewer).
  Future<void> handOver() async {
    await _sub?.cancel();
    _sub = null;
    frame = null;
    await _leave(stopWifi: false);
    _set(LivePhase.webcam);
  }

  Future<void> _leave({required bool stopWifi}) async {
    await _sub?.cancel();
    _sub = null;
    if (_joined) {
      await joiner.leave();
      _joined = false;
    }
    if (stopWifi) {
      try {
        await link.command('wifi:0');
      } catch (_) {}
    }
  }

  /// Closing the screen: stop watching and switch the hotspot off, unless it was handed to a computer.
  Future<void> close() async {
    await _leave(stopWifi: phase != LivePhase.webcam);
    _closed = true;
  }
}
