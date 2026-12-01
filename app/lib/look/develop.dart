import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'date_stamp.dart';
import 'film_engine.dart';
import 'film_look.dart';
import 'frames.dart';
import 'geometry.dart';

/// Applies [look] to a camera JPEG (honours the EXIF rotation and bakes it in)
/// and returns a new JPEG. Returns null when the bytes are not a decodable JPEG.
/// [look] null: no film look, only the date stamp; then null also when there is nothing to stamp
/// (no capture date), so the caller keeps the original bytes instead of a re-encode.
/// [dateStamp]: print the capture date (EXIF) in the corner; photos without one are left unstamped.
Uint8List? developJpegSync(Uint8List jpeg, FilmLook? look,
    {int quality = 92,
    int seed = 7,
    int maxSide = 4096,
    double strength = 1.0,
    Geometry geometry = Geometry.identity,
    bool dateStamp = false,
    int? accidentSeed,
    FrameSpec? frame}) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(jpeg);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final when = dateStamp ? captureDate(decoded.exif) : null;
  if (frame?.kind == FrameKind.none) frame = null;
  if (look == null && when == null && frame == null) return null;
  var upright = geometry.apply(img.bakeOrientation(decoded));
  if (upright.width > maxSide || upright.height > maxSide) {
    upright = upright.width >= upright.height
        ? img.copyResize(upright, width: maxSide)
        : img.copyResize(upright, height: maxSide);
  }
  upright = upright.convert(numChannels: 4);
  final px = Uint8List.fromList(upright.toUint8List());
  if (look != null) applyFilmLook(px, upright.width, upright.height, look, seed: seed, strength: strength, accidentSeed: accidentSeed);
  var out = img.Image.fromBytes(width: upright.width, height: upright.height, bytes: px.buffer, numChannels: 4);
  // A frame: crop / burn first, then the date (on the picture), then the border around it.
  final f = frame?.copyWith(date: captureDate(decoded.exif), seed: accidentSeed ?? frame.seed);
  if (f != null) out = framePre(out, f);
  if (when != null) drawDateStamp(out.buffer.asUint8List(0, out.width * out.height * 4), out.width, out.height, when);
  if (f != null) out = framePost(out, f);
  out.exif = captureDateExif(decoded.exif);
  return Uint8List.fromList(img.encodeJpg(out, quality: quality));
}

/// Only the capture date/time (the phone gallery sorts by it) and the exposure (shutter, ISO) survive
/// a develop. The rest of the source EXIF is dropped (orientation is baked into the pixels; maker
/// notes may not re-encode).
img.ExifData captureDateExif(img.ExifData src) {
  final out = img.ExifData();
  final dt = src.imageIfd[0x0132];
  if (dt != null) out.imageIfd[0x0132] = dt;
  if (src.containsKey('ifd0') && src.imageIfd.sub.containsKey('exif')) {
    // ExposureTime, ISO, DateTimeOriginal/Digitized, OffsetTime(Original)
    for (final tag in const [0x829A, 0x8827, 0x9003, 0x9004, 0x9010, 0x9011]) {
      final v = src.exifIfd[tag];
      if (v != null) out.exifIfd[tag] = v;
    }
  }
  return out;
}

class _Job {
  _Job(this.jpeg, this.look, this.seed, this.dateStamp, this.frame);
  final Uint8List jpeg;
  final FilmLook? look;
  final int seed;
  final bool dateStamp;
  final FrameSpec? frame;
}

// Batch develop (sync, Wi-Fi transfer): each photo gets its own light leak / dust placement.
Uint8List? _run(_Job j) =>
    developJpegSync(j.jpeg, j.look, seed: j.seed, dateStamp: j.dateStamp, accidentSeed: photoSeed(j.jpeg), frame: j.frame);

/// A cheap fingerprint of a JPEG, stable for the same file.
int photoSeed(Uint8List b) {
  var h = b.length;
  for (var i = 0; i < b.length; i += math.max(1, b.length ~/ 64)) {
    h = (h * 31 + b[i]) & 0x3FFFFFFF;
  }
  return h;
}

/// Same as [developJpegSync] but off the UI thread.
/// [frame]: a retro border (null: none); baked in, the photo is saved with it.
Future<Uint8List?> developJpeg(Uint8List jpeg, FilmLook? look, {int seed = 7, bool dateStamp = false, FrameSpec? frame}) =>
    compute(_run, _Job(jpeg, look, seed, dateStamp, frame));

/// A photo decoded, upright and scaled down, ready for on-screen previews.
class PreviewImage {
  PreviewImage(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width, height;
}

PreviewImage? _loadPreviewSync(({Uint8List bytes, int maxSide}) a) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(a.bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  var im = img.bakeOrientation(decoded);
  if (im.width >= im.height ? im.width > a.maxSide : im.height > a.maxSide) {
    im = im.width >= im.height ? img.copyResize(im, width: a.maxSide) : img.copyResize(im, height: a.maxSide);
  }
  im = im.convert(numChannels: 4);
  return PreviewImage(Uint8List.fromList(im.toUint8List()), im.width, im.height);
}

Future<PreviewImage?> loadPreview(Uint8List bytes, {int maxSide = 960}) =>
    compute(_loadPreviewSync, (bytes: bytes, maxSide: maxSide));

Uint8List _renderSync(({Uint8List rgba, int w, int h, FilmLook look, double strength}) a) {
  final px = Uint8List.fromList(a.rgba);
  applyFilmLook(px, a.w, a.h, a.look, strength: a.strength);
  return px;
}

/// Applies [look] to a copy of the preview pixels, off the UI thread.
Future<Uint8List> renderLook(PreviewImage src, FilmLook look, {double strength = 1.0}) =>
    compute(_renderSync, (rgba: src.rgba, w: src.width, h: src.height, look: look, strength: strength));

Map<String, Uint8List> _thumbsSync(({Uint8List rgba, int w, int h, Map<String, FilmLook> looks}) a) => {
      for (final e in a.looks.entries) e.key: _renderSync((rgba: a.rgba, w: a.w, h: a.h, look: e.value, strength: 1.0))
    };

/// One small render per look (film strip thumbnails of the user's own photo).
Future<Map<String, Uint8List>> renderThumbs(PreviewImage small, Map<String, FilmLook> looks) =>
    compute(_thumbsSync, (rgba: small.rgba, w: small.width, h: small.height, looks: looks));

Uint8List? _developSync(({Uint8List bytes, FilmLook look, double strength, Geometry geometry, bool dateStamp, FrameSpec? frame}) a) =>
    developJpegSync(a.bytes, a.look,
        strength: a.strength, geometry: a.geometry, dateStamp: a.dateStamp, frame: a.frame);

/// Full-size export of any photo, off the UI thread. Null if it cannot be decoded.
Future<Uint8List?> developImage(Uint8List bytes, FilmLook look,
        {double strength = 1.0, Geometry geometry = Geometry.identity, bool dateStamp = false, FrameSpec? frame}) =>
    compute(_developSync, (bytes: bytes, look: look, strength: strength, geometry: geometry, dateStamp: dateStamp, frame: frame));
