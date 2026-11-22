import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../look/film_look.dart';
import '../look/look_store.dart';
import 'library.dart';
import 'preset.dart';

enum PresetSort { priority, name, newest }

class PresetStat {
  const PresetStat({this.uses = 0, this.last = 0, this.fav = false, this.strength = 1.0});
  final int uses, last; // use count, last used (ms since epoch)
  final bool fav;
  final double strength; // last intensity, 0..1

  PresetStat copyWith({int? uses, int? last, bool? fav, double? strength}) => PresetStat(
      uses: uses ?? this.uses, last: last ?? this.last, fav: fav ?? this.fav, strength: strength ?? this.strength);

  List<Object> toJson() => [uses, last, fav ? 1 : 0, strength];
  static PresetStat fromJson(List<dynamic> j) => PresetStat(
      uses: (j[0] as num).toInt(),
      last: (j[1] as num).toInt(),
      fav: j[2] == 1,
      strength: ((j[3] as num).toDouble()).clamp(0.0, 1.0));
}

/// The preset library: built-in presets, the user's own presets, favourites,
/// usage history and the last intensity used with each preset.
class PresetStore extends ChangeNotifier {
  PresetStore(this._looks, [this._prefs]) {
    _looks.addListener(notifyListeners); // camera film looks feed the built-in presets
    final p = _prefs;
    if (p == null) return;
    for (final s in p.getStringList(_userKey) ?? const <String>[]) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        _user.add(_fromStored(m));
      } catch (_) {/* skip a corrupt entry */}
    }
    try {
      final ins = jsonDecode(p.getString(_installedKey) ?? '{}') as Map<String, dynamic>;
      for (final e in ins.entries) {
        _installed[e.key] = e.value as String;
      }
    } catch (_) {}
    try {
      final st = jsonDecode(p.getString(_statsKey) ?? '{}') as Map<String, dynamic>;
      for (final e in st.entries) {
        _stats[e.key] = PresetStat.fromJson(e.value as List);
      }
    } catch (_) {}
  }

  static const _userKey = 'presets.user';
  static const _statsKey = 'presets.stats';
  static const _installedKey = 'presets.installed';
  final _installed = <String, String>{}; // store id -> user preset id
  final LookStore _looks;
  final SharedPreferences? _prefs;
  final _user = <Preset>[];
  final _stats = <String, PresetStat>{};

  @override
  void dispose() {
    _looks.removeListener(notifyListeners);
    super.dispose();
  }

  Preset _fromStored(Map<String, dynamic> m) => Preset(
        id: m['id'] as String,
        name: m['name'] as String,
        author: m['author'] as String? ?? '',
        desc: m['desc'] as String? ?? '',
        tags: {for (final t in (m['tags'] as List? ?? const [])) t as String},
        look: FilmLook.fromMap(m['look'] as Map<String, dynamic>),
        created: (m['created'] as num?)?.toInt() ?? 0,
      );

  List<Preset> get builtin => builtinPresets(_looks.lookOf);
  List<Preset> get all => [...builtin, ..._user];
  Preset? byId(String id) => all.where((p) => p.id == id).firstOrNull;
  PresetStat stat(String id) => _stats[id] ?? const PresetStat();
  double strengthOf(String id) => stat(id).strength;
  bool isFav(String id) => stat(id).fav;

  // ---- user presets --------------------------------------------

  Future<void> _saveUser() async => _prefs?.setStringList(_userKey, [for (final p in _user) p.toJson()]);
  Future<void> _saveStats() async =>
      _prefs?.setString(_statsKey, jsonEncode({for (final e in _stats.entries) e.key: e.value.toJson()}));

  int _lastId = 0;
  String _newId() {
    var t = DateTime.now().millisecondsSinceEpoch;
    if (t <= _lastId) t = _lastId + 1;
    _lastId = t;
    return 'u:$t';
  }

  /// Adds a new user preset; never touches a built-in one.
  Future<Preset> create({required String name, required FilmLook look, Set<String> tags = const {}, String desc = '', String author = ''}) async {
    final p = Preset(
      id: _newId(),
      author: author,
      name: name.trim().isEmpty ? 'My preset' : name.trim(),
      tags: tags.where((t) => t != 'Mine').toSet(),
      look: look,
      desc: desc,
      created: DateTime.now().millisecondsSinceEpoch,
    );
    _user.add(p);
    notifyListeners();
    await _saveUser();
    return p;
  }

  Future<void> update(String id, {String? name, FilmLook? look}) async {
    final i = _user.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _user[i] = _user[i].copyWith(name: name?.trim().isEmpty ?? true ? null : name!.trim(), look: look);
    notifyListeners();
    await _saveUser();
  }

  Future<void> delete(String id) async {
    if (_user.indexWhere((p) => p.id == id) < 0) return;
    _user.removeWhere((p) => p.id == id);
    _stats.remove(id);
    notifyListeners();
    await _saveUser();
    await _saveStats();
  }

  /// Imports a shared preset (JSON). Throws [FormatException] with a readable message.
  Future<Preset> importJson(String json) async {
    final p = Preset.fromJson(json, newId: _newId());
    _user.add(p);
    notifyListeners();
    await _saveUser();
    return p;
  }

  /// True while the copy of a store preset still exists on this phone.
  bool isInstalled(String storeId) => _installed[storeId] != null && byId(_installed[storeId]!) != null;

  /// Adds a store preset to the user's own presets (a copy; the store is never touched).
  Future<Preset> install(Preset p, String storeId) async {
    final c = await create(name: p.name, look: p.look, tags: p.tags, desc: p.desc, author: p.author);
    _installed[storeId] = c.id;
    await _prefs?.setString(_installedKey, jsonEncode(_installed));
    return c;
  }

  static const bundleFormat = 'charmcam.presets';

  /// Everything the user owns as one JSON text: own presets plus favourites,
  /// last intensities and use counts (of any preset, built-in included).
  String exportAll() => jsonEncode({
        'fmt': bundleFormat,
        'v': 1,
        'presets': [for (final p in _user) p.toMap()],
        'stats': {for (final e in _stats.entries) e.key: e.value.toJson()},
      });

  /// Restores an [exportAll] backup. Presets are added as new ones (fresh ids,
  /// nothing is overwritten); their stats follow. Returns how many were added.
  Future<int> importAll(String json) async {
    final Object? j;
    try {
      j = jsonDecode(json);
    } catch (_) {
      throw const FormatException('Not a backup (invalid JSON)');
    }
    if (j is! Map || j['fmt'] != bundleFormat) throw const FormatException('Not a Charm-Cam backup');
    final v = j['v'];
    if (v is! int || v > 1) throw const FormatException('This backup needs a newer app version');
    final stats = j['stats'] is Map ? j['stats'] as Map : const {};
    var n = 0;
    for (final m in (j['presets'] as List? ?? const [])) {
      if (m is! Map<String, dynamic>) continue;
      final oldId = m['id'];
      final Preset p;
      try {
        p = Preset.fromJson(jsonEncode(m), newId: _newId());
      } on FormatException {
        continue;
      }
      _user.add(p);
      if (oldId is String && stats[oldId] is List) {
        try {
          _stats[p.id] = PresetStat.fromJson(stats[oldId] as List);
        } catch (_) {}
      }
      n++;
    }
    // stats of built-in presets: keep the larger use count, adopt favourites
    for (final e in stats.entries) {
      final id = e.key;
      if (id is String && !id.startsWith('u:') && byId(id) != null && e.value is List) {
        try {
          final st = PresetStat.fromJson(e.value as List), cur = stat(id);
          _stats[id] = cur.copyWith(
              uses: st.uses > cur.uses ? st.uses : cur.uses,
              last: st.last > cur.last ? st.last : cur.last,
              fav: cur.fav || st.fav,
              strength: cur.uses == 0 ? st.strength : cur.strength);
        } catch (_) {}
      }
    }
    notifyListeners();
    await _saveUser();
    await _saveStats();
    return n;
  }

  // ---- usage ----------------------------------------------------

  /// Records that [id] was used (exported, loaded on the camera, ...).
  Future<void> recordUse(String id, {double? strength}) async {
    final s = stat(id);
    _stats[id] = s.copyWith(uses: s.uses + 1, last: DateTime.now().millisecondsSinceEpoch, strength: strength);
    notifyListeners();
    await _saveStats();
  }

  Future<void> toggleFav(String id) async {
    _stats[id] = stat(id).copyWith(fav: !stat(id).fav);
    notifyListeners();
    await _saveStats();
  }

  Future<void> setStrength(String id, double v) async {
    _stats[id] = stat(id).copyWith(strength: v.clamp(0.0, 1.0));
    notifyListeners();
    await _saveStats();
  }

  // ---- listing ---------------------------------------------------

  /// Filter by chip ('Favourites', 'Mine' or a tag) and free text, then sort.
  List<Preset> list({String? filter, String query = '', PresetSort sort = PresetSort.priority}) {
    final all = this.all;
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    final q = query.trim().toLowerCase();
    final out = all.where((p) {
      if (filter == 'Favourites' && !isFav(p.id)) return false;
      if (filter == 'Mine' && p.builtin) return false;
      if (filter != null && filter != 'Favourites' && filter != 'Mine' && !p.tags.contains(filter)) return false;
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !p.desc.toLowerCase().contains(q) &&
          !p.tags.any((t) => t.toLowerCase().contains(q))) {
        return false;
      }
      return true;
    }).toList();
    switch (sort) {
      case PresetSort.name:
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case PresetSort.newest:
        out.sort((a, b) => b.created != a.created ? b.created.compareTo(a.created) : order[a.id]!.compareTo(order[b.id]!));
      case PresetSort.priority:
        out.sort((a, b) {
          final sa = stat(a.id), sb = stat(b.id);
          if (sa.fav != sb.fav) return sa.fav ? -1 : 1;
          if (sa.uses != sb.uses) return sb.uses.compareTo(sa.uses);
          if (sa.last != sb.last) return sb.last.compareTo(sa.last);
          return order[a.id]!.compareTo(order[b.id]!);
        });
    }
    return out;
  }
}
