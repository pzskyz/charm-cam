import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// One exported (developed) photo kept inside the app so it can be listed again.
class ExportEntry {
  const ExportEntry({
    required this.id,
    required this.preset,
    required this.strength,
    required this.date,
    required this.edited,
  });
  final String id; // file stem
  final String preset; // preset name at export time ("Original" if none)
  final double strength;
  final int date; // ms since epoch
  final bool edited; // fine-tuned beyond the preset

  Map<String, Object> toMap() => {'id': id, 'preset': preset, 'strength': strength, 'date': date, 'edited': edited};
  static ExportEntry fromMap(Map<String, dynamic> m) => ExportEntry(
      id: m['id'] as String,
      preset: m['preset'] as String,
      strength: (m['strength'] as num).toDouble(),
      date: (m['date'] as num).toInt(),
      edited: m['edited'] == true);
}

Uint8List? _thumbSync(Uint8List jpeg) {
  try {
    final d = img.decodeJpg(jpeg);
    if (d == null) return null;
    final t = d.width >= d.height ? img.copyResize(d, width: 360) : img.copyResize(d, height: 360);
    return Uint8List.fromList(img.encodeJpg(t, quality: 80));
  } catch (_) {
    return null;
  }
}

/// Log of everything exported from the Develop screen, newest first. The
/// developed JPEG and a thumbnail live in [dir]; the metadata in preferences.
class ExportHistory extends ChangeNotifier {
  ExportHistory(this.dir, [this._prefs]) {
    final raw = _prefs?.getString(_key);
    if (raw != null) {
      try {
        for (final m in jsonDecode(raw) as List) {
          final e = ExportEntry.fromMap(m as Map<String, dynamic>);
          if (File(photoPath(e)).existsSync()) entries.add(e); // the OS may have cleared the files
        }
      } catch (_) {}
    }
  }

  static const _key = 'exports.v1';
  final Directory dir;
  final SharedPreferences? _prefs;
  final entries = <ExportEntry>[];

  String photoPath(ExportEntry e) => '${dir.path}/${e.id}.jpg';
  String thumbPath(ExportEntry e) => '${dir.path}/${e.id}_t.jpg';

  Future<void> _persist() async => _prefs?.setString(_key, jsonEncode([for (final e in entries) e.toMap()]));

  Future<ExportEntry> add(Uint8List jpeg, {required String preset, required double strength, required bool edited}) async {
    await dir.create(recursive: true);
    final now = DateTime.now().millisecondsSinceEpoch;
    var id = 'x$now';
    while (entries.any((e) => e.id == id)) {
      id += 'a';
    }
    final e = ExportEntry(id: id, preset: preset, strength: strength, date: now, edited: edited);
    await File(photoPath(e)).writeAsBytes(jpeg, flush: true);
    final th = await compute(_thumbSync, jpeg);
    await File(thumbPath(e)).writeAsBytes(th ?? jpeg);
    entries.insert(0, e);
    notifyListeners();
    await _persist();
    return e;
  }

  Future<void> remove(ExportEntry e) async {
    entries.removeWhere((x) => x.id == e.id);
    for (final p in [photoPath(e), thumbPath(e)]) {
      try {
        await File(p).delete();
      } catch (_) {}
    }
    notifyListeners();
    await _persist();
  }
}
