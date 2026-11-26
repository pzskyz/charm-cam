import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import '../link/camera_link.dart';

/// Analog extras kept on the phone, per roll (the camera's folder name, `r03_kodak`):
///  * a note ("Đà Lạt, Tết 2027"), written into the photos' EXIF description when they are saved;
///  * "wait to develop": a roll developed while the app watched stays "at the lab" for [labMinutes]
///    before it can be downloaded, like sending film away. Rolls the app did not see being developed
///    (older ones, or developed while it was away) are ready at once.
class RollJournal extends ChangeNotifier {
  RollJournal([this.prefs]) {
    final raw = prefs?.getString(_k);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        _notes.addAll((j['notes'] as Map? ?? {}).cast<String, String>());
        _dev.addAll((j['dev'] as Map? ?? {}).map((k, v) => MapEntry(k as String, v as int)));
      } catch (_) {}
    }
    labMinutes = prefs?.getInt(_kLab) ?? 0;
  }

  static const _k = 'rolls.journal', _kLab = 'rolls.lab';
  final SharedPreferences? prefs;
  final _notes = <String, String>{};
  final _dev = <String, int>{};   // roll -> developed at (ms since epoch)

  /// 0 = off.
  int labMinutes = 0;

  /// Lab time choices offered in the app.
  static const labChoices = [0, 60, 12 * 60, 24 * 60];

  /// Folder the camera gives roll number [n] of [film] when it is developed (storage.ino).
  static String dirFor(int n, String film) => 'r${n < 10 ? '0' : ''}${n}_$film';

  String note(String dir) => _notes[dir] ?? '';

  Future<void> setNote(String dir, String text) async {
    final t = text.trim();
    if (t.isEmpty) {
      _notes.remove(dir);
    } else {
      _notes[dir] = t;
    }
    await _save();
    notifyListeners();
  }

  Future<void> setLab(int minutes) async {
    labMinutes = minutes;
    await prefs?.setInt(_kLab, minutes);
    notifyListeners();
  }

  Future<void> markDeveloped(String dir, DateTime at) async {
    _dev[dir] = at.millisecondsSinceEpoch;
    await _save();
    notifyListeners();
  }

  /// When the roll can be downloaded; null = now.
  DateTime? readyAt(String dir, {DateTime? now}) {
    final d = _dev[dir];
    if (d == null || labMinutes <= 0) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(d).add(Duration(minutes: labMinutes));
    return at.isAfter(now ?? DateTime.now()) ? at : null;
  }

  bool inLab(String dir, {DateTime? now}) => readyAt(dir, now: now) != null;

  Future<void> _save() async => prefs?.setString(_k, jsonEncode({'notes': _notes, 'dev': _dev}));

  // ---- watching the camera: a roll count that goes up = a roll just developed ----
  CameraLink? _link;
  int? _lastRolls;

  void attach(CameraLink link) {
    _link?.removeListener(_onLink);
    _link = link..addListener(_onLink);
    _onLink();
  }

  void _onLink() {
    final l = _link!;
    if (l.state != LinkState.connected) {
      _lastRolls = null;
      return;
    }
    final n = l.status.rollCount;
    if (n == null) return;
    final last = _lastRolls;
    _lastRolls = n;
    if (last != null && n == last + 1 && l.status.film.isNotEmpty) {
      // develop reloads the same film, so the status film names the roll just developed
      markDeveloped(dirFor(n, l.status.film), DateTime.now());
    }
  }

  @override
  void dispose() {
    _link?.removeListener(_onLink);
    super.dispose();
  }
}

/// The roll note as the photo's EXIF ImageDescription, without re-encoding. UTF-8 bytes (most
/// galleries show them; strict EXIF readers want 7-bit ASCII).
Uint8List? withDescription(Uint8List jpeg, String text) {
  try {
    final exif = img.decodeJpgExif(jpeg) ?? img.ExifData();
    exif.imageIfd[0x010E] = img.IfdValueAscii(String.fromCharCodes(utf8.encode(text)));
    return img.injectJpgExif(jpeg, exif);
  } catch (_) {
    return null;   // not a JPEG we can edit: saved without the note
  }
}
