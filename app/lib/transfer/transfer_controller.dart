import 'package:flutter/foundation.dart';
import '../link/camera_link.dart';
import '../look/develop.dart';
import '../look/film_look.dart';
import 'photo_saver.dart';
import 'photo_source.dart';
import 'wifi_joiner.dart';

enum TransferPhase { idle, joining, ready, downloading, done, failed }

/// Orchestrates one transfer session:
/// BLE `wifi:1` -> read one-time password -> join hotspot -> list -> download -> `wifi:0`.
class TransferController extends ChangeNotifier {
  TransferController({
    required this.link,
    required this.joiner,
    required this.saver,
    required this.sourceFactory,
    this.lookOf,
  });

  final CameraLink link;
  final WifiJoiner joiner;
  final PhotoSaver saver;
  final PhotoSource Function() sourceFactory;

  /// Develop recipe for a film id; null = save photos untouched.
  final FilmLook Function(String film)? lookOf;

  /// User switch: apply the phone look while downloading.
  bool develop = true;
  int developed = 0;

  TransferPhase phase = TransferPhase.idle;
  String? error;
  List<RollInfo> rolls = const [];
  int total = 0, done = 0;
  final List<String> failed = [];
  PhotoSource? _src;
  bool _closed = false;

  void _set(TransferPhase p, {String? err}) {
    phase = p;
    error = err;
    if (!_closed) notifyListeners();
  }

  /// Starts the hotspot, joins it and loads the roll list.
  Future<void> start() async {
    _set(TransferPhase.joining);
    try {
      await link.command('wifi:1');
      final creds = await link.readWifi();
      if (creds == null) throw 'The camera did not provide Wi-Fi credentials';
      await joiner.join(creds.ssid, creds.pass);
      _src = sourceFactory();
      rolls = await _src!.rolls();
      _set(TransferPhase.ready);
    } catch (e) {
      await _shutdown();
      _set(TransferPhase.failed, err: e.toString());
    }
  }

  /// Downloads every photo of the chosen rolls into the gallery. One failed
  /// photo does not stop the rest; failures are listed in [failed].
  Future<void> download(List<RollInfo> chosen) async {
    final src = _src;
    if (src == null || phase != TransferPhase.ready) return;
    failed.clear();
    developed = 0;
    done = 0;
    total = 0;
    _set(TransferPhase.downloading);
    try {
      final refs = <PhotoRef>[];
      for (final r in chosen) {
        refs.addAll(await src.photos(r.dir));
      }
      total = refs.length;
      notifyListeners();
      for (final p in refs) {
        try {
          final bytes = await src.fetch(p);
          final base = p.name.replaceAll(RegExp(r'\.jpe?g$', caseSensitive: false), '');
          var out = bytes;
          final film = _filmOf(p.dir);
          if (develop && lookOf != null && film != null) {
            // An undecodable photo is saved as it came, never lost.
            final d = await developJpeg(bytes, lookOf!(film));
            if (d != null) {
              out = d;
              developed++;
            }
          }
          await saver.save(out, p.dir.isEmpty ? base : '${p.dir}_$base');
        } catch (e) {
          failed.add('${p.dir}/${p.name}: $e');
        }
        done++;
        notifyListeners();
      }
      _set(TransferPhase.done);
    } catch (e) {
      _set(TransferPhase.failed, err: e.toString());
    }
  }

  /// 'r01_ilford' -> 'ilford'; loose digital photos have no film.
  static String? _filmOf(String dir) {
    final i = dir.indexOf('_');
    return dir.isEmpty || i < 0 ? null : dir.substring(i + 1);
  }

  /// Leaves the hotspot and tells the camera to switch it off.
  Future<void> finish() async {
    await _shutdown();
    if (phase != TransferPhase.failed) _set(TransferPhase.idle);
  }

  Future<void> _shutdown() async {
    _src?.close();
    _src = null;
    await joiner.leave();
    try {
      await link.command('wifi:0');
    } catch (_) {/* camera also times out by itself */}
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
