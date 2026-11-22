import 'dart:typed_data';
import 'package:gal/gal.dart';

abstract class PhotoSaver {
  /// Throws if the photo could not be stored.
  Future<void> save(Uint8List jpeg, String name);
}

/// Saves into the phone gallery, album "Charm-Cam".
class GallerySaver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {
    if (!await Gal.hasAccess(toAlbum: true)) {
      if (!await Gal.requestAccess(toAlbum: true)) throw 'Gallery permission denied';
    }
    await Gal.putImageBytes(jpeg, album: 'Charm-Cam', name: name);
  }
}
