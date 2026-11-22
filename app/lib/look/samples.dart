import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../protocol.dart';
import 'develop.dart';
import 'film_engine.dart';
import 'film_look.dart';
import 'sensor_look.dart';

class Sample {
  final String id, name, asset, group;
  final String? path; // a photo picked from the phone instead of a bundled asset
  const Sample(this.id, this.name, this.asset, this.group, {this.path});
  factory Sample.file(String path) => Sample('file:$path', 'My photo', '', 'Mine', path: path);
}

/// Real CC0 photos (see assets/samples/CREDITS.md), three per light level.
const sampleGroups = ['Bright', 'Neutral', 'Dark'];
const samples = <Sample>[
  Sample('bright_1', 'Beach', 'assets/samples/bright_1.jpg', 'Bright'),
  Sample('bright_2', 'Houses', 'assets/samples/bright_2.jpg', 'Bright'),
  Sample('bright_3', 'Tulips', 'assets/samples/bright_3.jpg', 'Bright'),
  Sample('neutral_1', 'Portrait', 'assets/samples/neutral_1.jpg', 'Neutral'),
  Sample('neutral_2', 'Forest', 'assets/samples/neutral_2.jpg', 'Neutral'),
  Sample('neutral_3', 'Arch', 'assets/samples/neutral_3.jpg', 'Neutral'),
  Sample('dark_1', 'Night street', 'assets/samples/dark_1.jpg', 'Dark'),
  Sample('dark_2', 'Dusk', 'assets/samples/dark_2.jpg', 'Dark'),
  Sample('dark_3', 'Sunset', 'assets/samples/dark_3.jpg', 'Dark'),
];

/// Decoded sample photos (RGBA) at a few widths, rendered with a preset on demand.
class SampleLibrary {
  final _cache = <String, ({Uint8List rgba, int w, int h})>{};

  Future<({Uint8List rgba, int w, int h})> _load(Sample s, int width) async {
    final key = '${s.id}@$width';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (s.path != null) {
      final p = await loadPreview(await File(s.path!).readAsBytes(), maxSide: width);
      if (p == null) throw 'Not a readable image';
      return _cache[key] = (rgba: p.rgba, w: p.width, h: p.height);
    }
    final data = await rootBundle.load(s.asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: width);
    final img = (await codec.getNextFrame()).image;
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final r = (rgba: bytes.buffer.asUint8List(), w: img.width, h: img.height);
    img.dispose();
    return _cache[key] = r;
  }

  /// Decoded sample pixels at [width] (cached), for off-thread rendering.
  Future<PreviewImage> pixels(Sample s, int width) async {
    final r = await _load(s, width);
    return PreviewImage(r.rgba, r.w, r.h);
  }

  /// The sample as the camera would have produced it with [params].
  Future<ui.Image> render(Sample s, FilmParams params, {FilmLook? look, int width = 480}) async {
    final src = await _load(s, width);
    final px = Uint8List.fromList(src.rgba);
    applySensorLook(px, params);
    if (look != null) applyFilmLook(px, src.w, src.h, look);
    final done = await ImmutableBuffer.fromUint8List(px);
    final desc = ui.ImageDescriptor.raw(done,
        width: src.w, height: src.h, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }
}
