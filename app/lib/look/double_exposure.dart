import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'develop.dart';

/// How the second exposure lands on the first.
///  * screen: light adds up like on film (dark areas of one let the other show through)
///  * lighten: the brighter of the two, per pixel (silhouettes, clean overlaps)
///  * average: a plain mix
enum ExposureBlend { screen, lighten, average }

/// Two photos on one frame, like winding back the film. [mix] is how strong the second one is
/// (0..1). The second photo is scaled and centre-cropped to the first. The first photo's capture
/// date stays in the EXIF. [maxSide] scales the result down (for previews).
Uint8List? blendExposures(Uint8List first, Uint8List second, ExposureBlend mode, double mix, {int? maxSide, int quality = 92}) {
  img.Image? dec(Uint8List d) {
    try {
      return img.decodeJpg(d);
    } catch (_) {
      return null;   // not a JPEG
    }
  }

  final a0 = dec(first), b0 = dec(second);
  if (a0 == null || b0 == null) return null;
  var a = img.bakeOrientation(a0);
  final b1 = img.bakeOrientation(b0);
  if (maxSide != null && (a.width > maxSide || a.height > maxSide)) {
    a = a.width >= a.height ? img.copyResize(a, width: maxSide) : img.copyResize(a, height: maxSide);
  }
  final w = a.width, h = a.height;
  // cover-scale the second photo, then crop its centre
  final s = (w / b1.width) > (h / b1.height) ? w / b1.width : h / b1.height;
  final bw = (b1.width * s).ceil(), bh = (b1.height * s).ceil();
  final bs = img.copyResize(b1, width: bw < w ? w : bw, height: bh < h ? h : bh);
  final b = img.copyCrop(bs, x: (bs.width - w) ~/ 2, y: (bs.height - h) ~/ 2, width: w, height: h);

  final pa = a.getBytes(order: img.ChannelOrder.rgb), pb = b.getBytes(order: img.ChannelOrder.rgb);
  final out = Uint8List(pa.length);
  final m = mix.clamp(0.0, 1.0);
  for (var i = 0; i < pa.length; i++) {
    final x = pa[i], y = pb[i];
    final double t = switch (mode) {
      ExposureBlend.screen => 255 - (255 - x) * (255 - y) / 255,
      ExposureBlend.lighten => (x > y ? x : y).toDouble(),
      ExposureBlend.average => y.toDouble(),
    };
    final v = x + (t - x) * m;
    out[i] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
  }
  final res = img.Image.fromBytes(width: w, height: h, bytes: out.buffer, numChannels: 3)
    ..exif = captureDateExif(a0.exif);
  return Uint8List.fromList(img.encodeJpg(res, quality: quality));
}

class _Job {
  _Job(this.a, this.b, this.mode, this.mix, this.maxSide);
  final Uint8List a, b;
  final ExposureBlend mode;
  final double mix;
  final int? maxSide;
}

Uint8List? _run(_Job j) => blendExposures(j.a, j.b, j.mode, j.mix, maxSide: j.maxSide);

/// [blendExposures] off the UI thread.
Future<Uint8List?> blendExposuresAsync(Uint8List a, Uint8List b, ExposureBlend mode, double mix, {int? maxSide}) =>
    compute(_run, _Job(a, b, mode, mix, maxSide));
