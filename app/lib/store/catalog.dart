import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import '../presets/preset.dart';

/// Where the public catalog lives. It is a plain JSON file in the project repo
/// (`catalog/catalog.json`): anyone can propose a preset with a pull request.
const catalogUrl = 'https://raw.githubusercontent.com/pzskyz/charm-cam/main/catalog/catalog.json';

class CatalogEntry {
  const CatalogEntry(this.id, this.pack, this.preset);
  final String id; // stable id inside the catalog
  final String pack; // group name, may be empty
  final Preset preset;
}

class Catalog {
  const Catalog(this.entries, this.skipped, {this.fromCache = false});
  final List<CatalogEntry> entries;
  final int skipped; // entries that were damaged and ignored
  final bool fromCache;
  List<String> get packs => {for (final e in entries) if (e.pack.isNotEmpty) e.pack}.toList();
}

final _idRe = RegExp(r'^[a-z0-9_-]{1,40}$');

/// Parses catalog text (`charmcam.catalog` v1). The file is untrusted: bad
/// entries are skipped, values are clamped, nothing is executed.
/// Throws [FormatException] when the file as a whole is not a catalog.
Catalog parseCatalog(String text, {bool fromCache = false}) {
  final Object? j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    throw const FormatException('Catalog is not valid JSON');
  }
  if (j is! Map || j['fmt'] != 'charmcam.catalog') throw const FormatException('Not a Charm-Cam catalog');
  final v = j['v'];
  if (v is! int || v > 1) throw const FormatException('Catalog needs a newer app version');
  final list = j['presets'];
  if (list is! List) throw const FormatException('Catalog has no presets');
  final out = <CatalogEntry>[];
  final seen = <String>{};
  var skipped = 0;
  for (final m in list.take(2000)) {
    try {
      if (m is! Map<String, dynamic>) throw const FormatException('entry');
      final id = m['id'];
      if (id is! String || !_idRe.hasMatch(id) || !seen.add(id)) throw const FormatException('id');
      final pack = (m['pack'] as String? ?? '').trim();
      out.add(CatalogEntry(id, pack.length > 30 ? pack.substring(0, 30) : pack,
          Preset.fromJson(jsonEncode({...m, 'fmt': Preset.format, 'v': 1}), newId: 'c:$id')));
    } catch (_) {
      skipped++;
    }
  }
  return Catalog(out, skipped, fromCache: fromCache);
}

abstract class CatalogSource {
  Future<String> fetch();
}

class HttpCatalogSource implements CatalogSource {
  HttpCatalogSource([this.url = catalogUrl]);
  final String url;

  @override
  Future<String> fetch() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final r = await (await c.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw 'Server answered ${r.statusCode}';
      final b = BytesBuilder();
      await for (final chunk in r) {
        b.add(chunk);
        if (b.length > 4 * 1024 * 1024) throw 'Catalog is too large';
      }
      return utf8.decode(b.takeBytes());
    } finally {
      c.close(force: true);
    }
  }
}

/// Fetches the catalog and keeps the last good copy for offline use.
class CatalogRepo {
  CatalogRepo(this.source, [this._prefs]);
  final CatalogSource source;
  final SharedPreferences? _prefs;
  static const _key = 'store.catalog';

  Catalog? cached() {
    final t = _prefs?.getString(_key);
    if (t == null) return null;
    try {
      return parseCatalog(t, fromCache: true);
    } catch (_) {
      return null;
    }
  }

  /// Newest catalog; falls back to the saved copy when offline. Throws when
  /// there is neither.
  Future<Catalog> load() async {
    try {
      final text = await source.fetch();
      final c = parseCatalog(text);
      await _prefs?.setString(_key, text);
      return c;
    } catch (e) {
      final c = cached();
      if (c != null) return c;
      rethrow;
    }
  }
}
