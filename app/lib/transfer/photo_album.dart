import 'package:flutter/services.dart';
import 'photo_saver.dart';

/// One photo of the phone's "Charm-Cam" album.
class AlbumPhoto {
  const AlbumPhoto({required this.id, required this.name, required this.size, required this.added, this.width = 0, this.height = 0});
  final String id; // Android content URI
  final String name; // 'digital_14.jpg'
  final int size;
  final DateTime added;
  final int width, height;

  String get base => name.replaceAll(RegExp(r'\.jpe?g$', caseSensitive: false), '');
}

/// The gallery album the app saves into, read back for the Gallery tab.
abstract class PhotoAlbum {
  /// Newest first.
  Future<List<AlbumPhoto>> list();

  /// A small JPEG for the grid.
  Future<Uint8List> thumb(AlbumPhoto p, {int px = 256});

  /// A file path the editor can open.
  Future<String> localPath(AlbumPhoto p);
}

class AndroidPhotoAlbum implements PhotoAlbum {
  static const _ch = MethodChannel('charmcam/album');
  final _thumbs = <String, Uint8List>{};

  @override
  Future<List<AlbumPhoto>> list() async {
    final r = await _ch.invokeListMethod<Map<Object?, Object?>>('list') ?? const [];
    return [
      for (final m in r)
        AlbumPhoto(
          id: m['uri'] as String,
          name: m['name'] as String,
          size: (m['size'] as num).toInt(),
          added: DateTime.fromMillisecondsSinceEpoch((m['added'] as num).toInt()),
          width: (m['w'] as num?)?.toInt() ?? 0,
          height: (m['h'] as num?)?.toInt() ?? 0,
        )
    ];
  }

  @override
  Future<Uint8List> thumb(AlbumPhoto p, {int px = 256}) async {
    final hit = _thumbs[p.id];
    if (hit != null) return hit;
    final b = await _ch.invokeMethod<Uint8List>('thumb', {'uri': p.id, 'px': px});
    if (b == null) throw 'No thumbnail';
    if (_thumbs.length > 400) _thumbs.remove(_thumbs.keys.first);
    return _thumbs[p.id] = b;
  }

  @override
  Future<String> localPath(AlbumPhoto p) async {
    final r = await _ch.invokeMethod<String>('copy', {'uri': p.id});
    if (r == null) throw 'Could not open the photo';
    return r;
  }
}

/// In memory: for the mock camera and tests. Also a [PhotoSaver], so what is saved shows up.
class MemoryAlbum implements PhotoAlbum, PhotoSaver {
  final photos = <(String, Uint8List, DateTime)>[];

  @override
  Future<void> save(Uint8List jpeg, String name) async => photos.insert(0, ('$name.jpg', jpeg, DateTime.now()));

  @override
  Future<List<AlbumPhoto>> list() async =>
      [for (var i = 0; i < photos.length; i++) AlbumPhoto(id: '$i:${photos[i].$1}', name: photos[i].$1, size: photos[i].$2.length, added: photos[i].$3)];

  @override
  Future<Uint8List> thumb(AlbumPhoto p, {int px = 256}) async => photos.firstWhere((e) => e.$1 == p.name).$2;

  @override
  Future<String> localPath(AlbumPhoto p) async => throw UnsupportedError('memory album');
}
