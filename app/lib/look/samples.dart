import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../protocol.dart';
import 'sensor_look.dart';

class Sample {
  final String id, name, asset;
  const Sample(this.id, this.name, this.asset);
}

const samples = <Sample>[
  Sample('landscape', 'Landscape', 'assets/samples/landscape.jpg'),
  Sample('portrait', 'Portrait', 'assets/samples/portrait.jpg'),
  Sample('night', 'Night', 'assets/samples/night.jpg'),
  Sample('chart', 'Colours', 'assets/samples/chart.jpg'),
];

/// Decoded sample photos (RGBA) at a few widths, rendered with a preset on demand.
class SampleLibrary {
  final _cache = <String, ({Uint8List rgba, int w, int h})>{};

  Future<({Uint8List rgba, int w, int h})> _load(Sample s, int width) async {
    final key = '${s.id}@$width';
    final hit = _cache[key];
    if (hit != null) return hit;
    final data = await rootBundle.load(s.asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: width);
    final img = (await codec.getNextFrame()).image;
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final r = (rgba: bytes.buffer.asUint8List(), w: img.width, h: img.height);
    img.dispose();
    return _cache[key] = r;
  }

  /// The sample as the camera would have produced it with [params].
  Future<ui.Image> render(Sample s, FilmParams params, {int width = 480}) async {
    final src = await _load(s, width);
    final px = Uint8List.fromList(src.rgba);
    applySensorLook(px, params);
    final done = await ImmutableBuffer.fromUint8List(px);
    final desc = ui.ImageDescriptor.raw(done,
        width: src.w, height: src.h, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }
}
