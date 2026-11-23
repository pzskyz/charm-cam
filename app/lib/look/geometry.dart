import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;
import 'package:image/image.dart' as img;
import 'develop.dart' show PreviewImage;

/// Rotation, mirror and crop of a photo. Applied in this order: mirror, then
/// rotate by [turns] x 90° clockwise, then crop. The crop rectangle is
/// normalised (0..1) in the *final* orientation, so it follows the picture when
/// the user rotates or mirrors after cropping.
class Geometry {
  const Geometry({this.angle = 0, this.turns = 0, this.flip = false, this.l = 0, this.t = 0, this.r = 1, this.b = 1});
  static const identity = Geometry();

  /// Straighten: degrees clockwise, applied first (in the photo's own frame) with
  /// the largest same-shape rectangle kept, so no empty corners appear.
  final double angle;
  final int turns; // 0..3
  final bool flip;
  final double l, t, r, b;

  bool get cropped => l > 0.0005 || t > 0.0005 || r < 0.9995 || b < 0.9995;
  bool get isIdentity => angle == 0 && turns == 0 && !flip && !cropped;
  Rect get cropRect => Rect.fromLTRB(l, t, r, b);

  Geometry withCrop(Rect c) => Geometry(
      angle: angle,
      turns: turns,
      flip: flip,
      l: c.left.clamp(0.0, 1.0),
      t: c.top.clamp(0.0, 1.0),
      r: c.right.clamp(0.0, 1.0),
      b: c.bottom.clamp(0.0, 1.0));

  /// What the user sees turning clockwise: the picture and the crop rotate together.
  Geometry rotateCw() => Geometry(angle: angle, turns: (turns + 1) % 4, flip: flip, l: 1 - b, t: l, r: 1 - t, b: r);
  Geometry rotateCcw() => Geometry(angle: angle, turns: (turns + 3) % 4, flip: flip, l: t, t: 1 - r, r: b, b: 1 - l);

  /// Mirror left-right in the current view. Mirroring a rotated picture equals
  /// mirroring first and rotating the other way.
  Geometry mirrored() => Geometry(angle: angle, turns: (4 - turns) % 4, flip: !flip, l: 1 - r, t: t, r: 1 - l, b: b);

  /// Mirror top-bottom in the current view (= turn 180° then mirror left-right).
  Geometry mirroredV() => rotateCw().rotateCw().mirrored();

  Geometry cropReset() => Geometry(angle: angle, turns: turns, flip: flip);

  /// New straighten angle; the frame changes, so the crop starts over.
  Geometry straightened(double a) => Geometry(angle: a.clamp(-45.0, 45.0), turns: turns, flip: flip);

  /// Largest sub-rectangle of the same shape that fits inside a w x h picture turned by [deg].
  static (int, int) straightenedSize(int w, int h, double deg) {
    if (deg == 0) return (w, h);
    final a = deg.abs() * math.pi / 180, c = math.cos(a), s = math.sin(a);
    final k = math.min(w / (w * c + h * s), h / (w * s + h * c));
    return (math.max(1, (w * k).floor()), math.max(1, (h * k).floor()));
  }

  /// Size of the picture after rotation, before the crop.
  (int, int) turnedSize(int w, int h) => turns.isOdd ? (h, w) : (w, h);

  img.Image apply(img.Image src) {
    if (isIdentity) return src;
    var o = src;
    if (angle != 0) {
      final (cw, ch) = straightenedSize(src.width, src.height, angle);
      o = img.copyRotate(o, angle: angle, interpolation: img.Interpolation.linear);
      o = img.copyCrop(o, x: (o.width - cw) ~/ 2, y: (o.height - ch) ~/ 2, width: cw, height: ch);
      if (flip) o = img.flipHorizontal(o);
    } else if (flip) {
      o = img.flipHorizontal(o.clone());
    }

    if (turns != 0) o = img.copyRotate(o, angle: 90.0 * turns);
    if (cropped) {
      final x = (l * o.width).round().clamp(0, o.width - 1);
      final y = (t * o.height).round().clamp(0, o.height - 1);
      final w = ((r - l) * o.width).round().clamp(1, o.width - x);
      final h = ((b - t) * o.height).round().clamp(1, o.height - y);
      o = img.copyCrop(o, x: x, y: y, width: w, height: h);
    }
    return o;
  }

  PreviewImage applyPreview(PreviewImage p) {
    if (isIdentity) return p;
    final im = img.Image.fromBytes(width: p.width, height: p.height, bytes: Uint8List.fromList(p.rgba).buffer, numChannels: 4);
    final o = apply(im).convert(numChannels: 4);
    return PreviewImage(Uint8List.fromList(o.toUint8List()), o.width, o.height);
  }

  @override
  bool operator ==(Object other) =>
      other is Geometry && other.angle == angle && other.turns == turns && other.flip == flip && other.l == l && other.t == t && other.r == r && other.b == b;
  @override
  int get hashCode => Object.hash(angle, turns, flip, l, t, r, b);
}
