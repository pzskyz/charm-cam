import 'package:flutter/foundation.dart';
import '../link/camera_link.dart';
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
  });

  final CameraLink link;
  final WifiJoiner joiner;
  final PhotoSaver saver;
  final PhotoSource Function() sourceFactory;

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
          await saver.save(bytes, p.dir.isEmpty ? base : '${p.dir}_$base');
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
