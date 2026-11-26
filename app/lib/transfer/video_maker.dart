import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

/// Makes an MP4 from photos of the album and saves it there.
abstract class VideoMaker {
  /// [uris]: album photos in playing order. Returns the saved video's name.
  Future<String> make(List<String> uris, {int fps = 10});
}

/// MediaCodec H.264 in MainActivity.kt (channel charmcam/video), then into the "Charm-Cam" album.
class AndroidVideoMaker implements VideoMaker {
  static const _ch = MethodChannel('charmcam/video');

  @override
  Future<String> make(List<String> uris, {int fps = 10}) async {
    final String? path;
    try {
      path = await _ch.invokeMethod<String>('encode', {'uris': uris, 'fps': fps, 'long': 1280});
    } on PlatformException catch (e) {
      throw e.message ?? 'Could not make the video';
    }
    if (path == null) throw 'Could not make the video';
    if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) throw 'Gallery permission denied';
    await Gal.putVideo(path, album: 'Charm-Cam');
    return path.split('/').last;
  }
}
