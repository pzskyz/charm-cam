import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class RollInfo {
  final String dir; // '' = loose photos (digital mode)
  final String film;
  final int count;
  const RollInfo(this.dir, this.film, this.count);
  String get title => dir.isEmpty ? 'Digital photos' : dir;
}

class PhotoRef {
  final String dir, name;
  final int? size; // bytes, when the camera lists it
  const PhotoRef(this.dir, this.name, [this.size]);
  @override
  bool operator ==(Object other) => other is PhotoRef && other.dir == dir && other.name == name;
  @override
  int get hashCode => Object.hash(dir, name);
}

/// The camera's HTTP API (handlers.ino): /rolls, /list, /photo.
abstract class PhotoSource {
  Future<List<RollInfo>> rolls();
  Future<List<PhotoRef>> photos(String dir);
  Future<Uint8List> fetch(PhotoRef p);
  void close();
}

class HttpPhotoSource implements PhotoSource {
  HttpPhotoSource([this.base = 'http://192.168.4.1']);
  final String base;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);

  Future<List<int>> _get(Uri u) async {
    final req = await _client.getUrl(u);
    final res = await req.close();
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw 'Camera answered ${res.statusCode}';
    }
    final b = BytesBuilder(copy: false);
    await for (final c in res) {
      b.add(c);
    }
    return b.takeBytes();
  }

  @override
  Future<List<RollInfo>> rolls() async {
    final j = jsonDecode(utf8.decode(await _get(Uri.parse('$base/rolls')))) as List;
    final rolls = [
      for (final r in j)
        RollInfo(r['dir'] as String, r['film'] as String? ?? '', r['count'] as int? ?? 0)
    ];
    // Digital-mode photos live directly in /photos and are not in /rolls.
    final loose = await photos('');
    if (loose.isNotEmpty) rolls.insert(0, RollInfo('', 'digital', loose.length));
    return rolls;
  }

  @override
  Future<List<PhotoRef>> photos(String dir) async {
    final u = Uri.parse('$base/list').replace(queryParameters: dir.isEmpty ? null : {'dir': dir});
    final j = jsonDecode(utf8.decode(await _get(u))) as List;
    return [for (final p in j) PhotoRef(dir, p['name'] as String, (p['size'] as num?)?.toInt())];
  }

  @override
  Future<Uint8List> fetch(PhotoRef p) async {
    final u = Uri.parse('$base/photo').replace(queryParameters: {
      'name': p.name,
      if (p.dir.isNotEmpty) 'dir': p.dir,
    });
    return Uint8List.fromList(await _get(u));
  }

  @override
  void close() => _client.close(force: true);
}

/// Fake camera storage for the simulator and tests.
class MockPhotoSource implements PhotoSource {
  MockPhotoSource({this.failOn});
  final PhotoRef? failOn;
  static const _data = {
    'r01_kodak': ['kodak_1.jpg', 'kodak_2.jpg', 'kodak_3.jpg'],
    'r02_ilford': ['ilford_1.jpg', 'ilford_2.jpg'],
  };

  @override
  Future<List<RollInfo>> rolls() async => [
        for (final e in _data.entries)
          RollInfo(e.key, e.key.split('_').last, e.value.length)
      ];
  @override
  Future<List<PhotoRef>> photos(String dir) async =>
      [for (final n in _data[dir] ?? const <String>[]) PhotoRef(dir, n, 4)];
  @override
  Future<Uint8List> fetch(PhotoRef p) async {
    if (p == failOn) throw 'Camera answered 404';
    return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]); // minimal JPEG markers
  }

  @override
  void close() {}
}
