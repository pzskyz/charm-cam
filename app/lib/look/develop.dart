import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'film_engine.dart';
import 'film_look.dart';

/// Applies [look] to a camera JPEG (honours the EXIF rotation and bakes it in)
/// and returns a new JPEG. Returns null when the bytes are not a decodable JPEG.
Uint8List? developJpegSync(Uint8List jpeg, FilmLook look, {int quality = 92, int seed = 7}) {
  final img.Image? decoded;
  try {
    decoded = img.decodeJpg(jpeg);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final upright = img.bakeOrientation(decoded).convert(numChannels: 4);
  final px = Uint8List.fromList(upright.toUint8List());
  applyFilmLook(px, upright.width, upright.height, look, seed: seed);
  final out = img.Image.fromBytes(width: upright.width, height: upright.height, bytes: px.buffer, numChannels: 4);
  return Uint8List.fromList(img.encodeJpg(out, quality: quality));
}

class _Job {
  _Job(this.jpeg, this.look, this.seed);
  final Uint8List jpeg;
  final FilmLook look;
  final int seed;
}

Uint8List? _run(_Job j) => developJpegSync(j.jpeg, j.look, seed: j.seed);

/// Same as [developJpegSync] but off the UI thread.
Future<Uint8List?> developJpeg(Uint8List jpeg, FilmLook look, {int seed = 7}) =>
    compute(_run, _Job(jpeg, look, seed));
