import 'package:shared_preferences/shared_preferences.dart';
import 'photo_source.dart';

/// Remembers which camera photos were already saved to the phone, so the list can
/// say so and "Select new" skips them. A photo counts as the same one when its
/// roll, name and size match (a fresh roll reuses names, rarely sizes).
class DownloadLog {
  DownloadLog([this._prefs]) {
    _keys.addAll(_prefs?.getStringList(_k) ?? const []);
  }
  static const _k = 'downloads.v1';
  static const _max = 5000;
  final SharedPreferences? _prefs;
  final _keys = <String>{};

  static String keyOf(PhotoRef p, int size) => '${p.dir}/${p.name}:$size';

  /// Needs the size (older firmware does not list it): unknown size = not known as saved.
  bool has(PhotoRef p) => p.size != null && _keys.contains(keyOf(p, p.size!));

  Future<void> add(PhotoRef p, int size) async {
    if (!_keys.add(keyOf(p, size))) return;
    while (_keys.length > _max) {
      _keys.remove(_keys.first);
    }
    await _prefs?.setStringList(_k, _keys.toList());
  }

  int get count => _keys.length;
}
