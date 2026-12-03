import 'package:flutter/foundation.dart';
import '../protocol.dart';
import '../link/camera_link.dart';
import '../look/date_stamp.dart';
import '../look/develop.dart';
import '../look/film_look.dart';
import '../look/frame_text.dart';
import '../look/frames.dart';
import '../store/roll_journal.dart';
import '../look/contact_sheet.dart';
import 'download_log.dart';
import 'geotag.dart';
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
    this.downloaded,
    this.stamp,
    this.geotag,
    this.journal,
    this.frame,
  });

  /// A retro border baked into the saved photos (null: no such option).
  final FramePref? frame;

  /// Roll notes (into the EXIF description) and the lab wait (null: no such options).
  final RollJournal? journal;

  /// Add the phone's position to photos taken just now (null: no such option).
  final GeotagPref? geotag;

  /// Print the capture date on the saved photos (null: no such option).
  final DateStampPref? stamp;

  /// Which photos are already on the phone (optional).
  final DownloadLog? downloaded;

  /// What the session is doing right now (shown while connecting).
  String step = '';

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
  final _lists = <String, List<PhotoRef>>{};
  final _cache = <PhotoRef, Uint8List>{};
  Future<void> _queue = Future.value();

  /// The photos of one roll (loaded once).
  Future<List<PhotoRef>> photosOf(RollInfo r) async {
    final hit = _lists[r.dir];
    if (hit != null) return hit;
    final src = _src;
    if (src == null) throw 'Not connected to the camera';
    return _lists[r.dir] = await src.photos(r.dir);
  }

  /// One photo's bytes. Requests are queued one at a time (the camera is a tiny
  /// server) and kept, so a thumbnail that was already shown is not fetched again
  /// when the photo is downloaded.
  Future<Uint8List> preview(PhotoRef p) {
    final hit = _cache[p];
    if (hit != null) return Future.value(hit);
    final src = _src;
    if (src == null) return Future.error('Not connected to the camera');
    final r = _queue.then((_) async {
      final c = _cache[p];
      if (c != null) return c;
      final b = await src.fetch(p);
      _cache[p] = b;
      return b;
    });
    _queue = r.then((_) {}, onError: (_) {});
    return r;
  }

  void _set(TransferPhase p, {String? err}) {
    phase = p;
    error = err;
    if (!_closed) notifyListeners();
  }

  /// Starts the hotspot, joins it and loads the roll list.
  Future<void> start() async {
    step = 'Starting the camera hotspot…';
    _set(TransferPhase.joining);
    try {
      await link.command('wifi:1');
      final refused = wifiRefusal(link.status);
      if (refused != null) throw refused;
      final creds = await link.readWifi();
      if (creds == null) throw 'The camera did not provide Wi-Fi credentials';
      step = 'Joining ${creds.ssid}…';
      notifyListeners();
      await joiner.join(creds.ssid, creds.pass);
      step = 'Reading the photo list…';
      notifyListeners();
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
    if (_src == null || phase != TransferPhase.ready) return;
    _set(TransferPhase.downloading);
    try {
      final refs = <PhotoRef>[];
      for (final r in chosen) {
        refs.addAll(await photosOf(r));
      }
      await _save(refs);
    } catch (e) {
      _set(TransferPhase.failed, err: e.toString());
    }
  }

  /// Downloads just these photos.
  Future<void> downloadPhotos(List<PhotoRef> refs) async {
    if (_src == null || phase != TransferPhase.ready) return;
    _set(TransferPhase.downloading);
    try {
      await _save(refs);
    } catch (e) {
      _set(TransferPhase.failed, err: e.toString());
    }
  }

  Future<void> _save(List<PhotoRef> refs) async {
    failed.clear();
    developed = 0;
    done = 0;
    total = refs.length;
    notifyListeners();
    {
      for (final p in refs) {
        try {
          final bytes = await preview(p);
          final base = p.name.replaceAll(RegExp(r'\.jpe?g$', caseSensitive: false), '');
          var out = bytes;
          final film = _filmOf(p.dir);
          final look = develop && lookOf != null && film != null ? lookOf!(film) : null;
          final dated = stamp?.on ?? false;
          final note = journal?.note(p.dir) ?? '';
          var border = frame?.specFor(film ?? (p.dir.isEmpty && link.status.film.isNotEmpty ? link.status.film : null),
              number: frameNumberOf(p.name), caption: note.isEmpty ? null : note);
          if (border != null) border = await withRenderedCaption(border);
          if (look != null || dated || border != null) {
            // An undecodable photo (or one with nothing to do) is saved as it came, never lost.
            final d = await developJpeg(bytes, look, dateStamp: dated, frame: border);
            if (d != null) {
              out = d;
              if (look != null) developed++;
            }
          }
          if (geotag != null) out = await geotag!.apply(out);
          if (note.isNotEmpty) out = withDescription(out, note) ?? out;
          await saver.save(out, p.dir.isEmpty ? base : '${p.dir}_$base');
          await downloaded?.add(p, p.size ?? bytes.length);
        } catch (e) {
          failed.add('${p.dir}/${p.name}: $e');
        }
        done++;
        notifyListeners();
      }
      _set(TransferPhase.done);
    }
  }

  /// Builds the roll's contact sheet and saves it to the gallery as `<dir>_contact`. Frames come from
  /// the preview cache (fetched once). Returns the sheet.
  Future<Uint8List> contactSheet(RollInfo r, {void Function(int got, int total)? onProgress}) async {
    final refs = await photosOf(r);
    final frames = <Uint8List>[];
    for (final p in refs) {
      frames.add(await preview(p));
      onProgress?.call(frames.length, refs.length);
    }
    final sheet = await buildContactSheet(frames,
        film: r.film.isEmpty ? (_filmOf(r.dir) ?? 'film') : r.film, roll: r.title, note: journal?.note(r.dir) ?? '');
    await saver.save(sheet, '${r.dir}_contact');
    return sheet;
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
    _lists.clear();
    _cache.clear();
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
