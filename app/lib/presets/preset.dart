import 'dart:convert';
import '../look/film_look.dart';

/// A named develop recipe. Built-in ones ship with the app; user presets are
/// created from any look and can be shared as JSON (the format a future preset
/// marketplace would use).
class Preset {
  const Preset({
    required this.id,
    required this.name,
    required this.tags,
    required this.look,
    this.desc = '',
    this.author = '',
    this.builtin = false,
    this.created = 0,
    this.cameraFilm,
  });

  final String id;
  final String name;
  final Set<String> tags; // brand / style tags used by the filters
  final FilmLook look;
  final String desc, author;
  final bool builtin;
  final int created; // ms since epoch, user presets
  /// Built-in presets that mirror one of the camera's film slots (their look
  /// follows the camera film's look, see LookStore).
  final String? cameraFilm;

  Preset copyWith({String? name, Set<String>? tags, FilmLook? look, String? desc}) => Preset(
        id: id,
        name: name ?? this.name,
        tags: tags ?? this.tags,
        look: look ?? this.look,
        desc: desc ?? this.desc,
        author: author,
        builtin: builtin,
        created: created,
        cameraFilm: cameraFilm,
      );

  static const format = 'charmcam.preset';

  Map<String, dynamic> toMap() => {
        'fmt': format,
        'v': 1,
        'id': id,
        'name': name,
        'author': author,
        'desc': desc,
        'tags': tags.toList()..sort(),
        'created': created,
        'look': look.toMap(),
      };

  String toJson() => jsonEncode(toMap());

  /// Parses a shared preset. Throws [FormatException] for anything else.
  /// Imported presets always become user presets with a fresh [id].
  static Preset fromJson(String s, {required String newId}) {
    final Object? j;
    try {
      j = jsonDecode(s);
    } catch (_) {
      throw const FormatException('Not a preset (invalid JSON)');
    }
    if (j is! Map || j['fmt'] != format) throw const FormatException('Not a Charm-Cam preset');
    final v = j['v'];
    if (v is! int || v > 1) throw const FormatException('This preset needs a newer app version');
    final name = (j['name'] as String? ?? '').trim();
    if (name.isEmpty || name.length > 60) throw const FormatException('Preset has no valid name');
    final look = j['look'];
    if (look is! Map<String, dynamic>) throw const FormatException('Preset has no look');
    final FilmLook parsed;
    try {
      parsed = FilmLook.fromMap(look).sanitized();
    } catch (_) {
      throw const FormatException('Preset look is damaged');
    }
    return Preset(
      id: newId,
      name: name,
      author: (j['author'] as String? ?? '').trim(),
      desc: (j['desc'] as String? ?? '').trim(),
      tags: {for (final t in (j['tags'] as List? ?? const [])) if (t is String && t.length <= 24) t}.take(8).toSet(),
      look: parsed,
      created: DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Fixed filter chips of the library.
const presetFilters = [
  'Favourites',
  'Li',
  'Ka',
  'Kodak',
  'Fujifilm',
  'Ilford',
  'Agfa',
  'Cinema',
  'B&W',
  'Vintage',
  'Instant',
  'Creative',
  'Mine',
];
