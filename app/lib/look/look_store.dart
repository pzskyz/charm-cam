import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'film_look.dart';
import 'looks_data.dart';

/// The user's develop recipes per film id. Only edited films are stored;
/// the rest fall back to [defaultLooks].
class LookStore extends ChangeNotifier {
  LookStore([SharedPreferences? prefs]) : _prefs = prefs {
    final p = prefs;
    if (p != null) {
      for (final k in p.getKeys().where((k) => k.startsWith(_prefix))) {
        try {
          _custom[k.substring(_prefix.length)] = FilmLook.fromJson(p.getString(k)!);
        } catch (_) {/* corrupt entry: ignore, default is used */}
      }
    }
  }

  static const _prefix = 'look.';
  final SharedPreferences? _prefs;
  final _custom = <String, FilmLook>{};

  FilmLook lookOf(String id) => _custom[id] ?? lookFor(id);
  bool isCustom(String id) => _custom.containsKey(id);
  Map<String, FilmLook> get custom => Map.unmodifiable(_custom);

  Future<void> set(String id, FilmLook look) async {
    if (look == lookFor(id)) {
      await reset(id);
      return;
    }
    _custom[id] = look;
    notifyListeners();
    await _prefs?.setString('$_prefix$id', look.toJson());
  }

  Future<void> reset(String id) async {
    _custom.remove(id);
    notifyListeners();
    await _prefs?.remove('$_prefix$id');
  }
}
