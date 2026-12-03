import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import '../films_data.dart';
import 'develop.dart' show PreviewImage;

/// Retro borders added to a developed photo: a 35 mm strip, instant-film cards, a light-struck
/// edge, a darkroom print from a filed carrier and a slide mount. Pure Dart (package:image), so it
/// runs in a background isolate. Everything random is seeded per photo, so a roll varies but the
/// same photo always comes out the same.
enum FrameKind { none, strip, instantMini, instantSquare, instantWide, burnt, darkroom, slide }

const frameNames = <FrameKind, String>{
  FrameKind.none: 'None',
  FrameKind.strip: '35mm strip',
  FrameKind.instantMini: 'Instant mini',
  FrameKind.instantSquare: 'Instant square',
  FrameKind.instantWide: 'Instant wide',
  FrameKind.burnt: 'Light-struck',
  FrameKind.darkroom: 'Darkroom print',
  FrameKind.slide: 'Slide mount',
};

/// The frame that suits a film (for "Match the film"): instant film gets the instant card, black
/// and white and toned films a darkroom print, slide films a slide mount, the wild ones a burnt
/// edge, colour negative a 35 mm strip.
FrameKind suggestedFrame(String? film) => switch (film) {
      'polaroid' => FrameKind.instantSquare,
      'faded' => FrameKind.instantMini,
      'ilford' || 'hp5' || 'trix' || 'noir' || 'highkey' || 'sepia' || 'sepiasoft' || 'cyano' => FrameKind.darkroom,
      'velvia' || 'astia' || 'chrome' || 'xpro' => FrameKind.slide,
      'redscale' || 'lomo' => FrameKind.burnt,
      _ => FrameKind.strip,
    };

/// Display name of a film id (its own id when it is not a factory film).
String filmDisplayName(String? id) {
  if (id == null || id.isEmpty) return 'Charm';
  for (final f in factoryFilms) {
    if (f.id == id) return f.name;
  }
  return id;
}

/// Text drawn by Flutter (any script, accents included) as an alpha mask, for the isolate that
/// cannot use dart:ui. See frame_text.dart.
@immutable
class TextMask {
  const TextMask(this.alpha, this.width, this.height);
  final Uint8List alpha;
  final int width, height;
}

/// What to print around one photo.
@immutable
class FrameSpec {
  const FrameSpec(this.kind, {this.film = '', this.number, this.caption, this.date, this.seed = 1, this.captionMask});
  final FrameKind kind;
  final String film; // display name, printed on the strip / mount
  final int? number; // frame number
  final String? caption; // instant cards: the handwritten line (default: the date)
  final DateTime? date;
  final int seed;
  final TextMask? captionMask; // [caption] rendered by Flutter (when it is not plain ASCII)

  FrameSpec copyWith({DateTime? date, int? seed, TextMask? captionMask}) => FrameSpec(kind,
      film: film,
      number: number,
      caption: caption,
      date: date ?? this.date,
      seed: seed ?? this.seed,
      captionMask: captionMask ?? this.captionMask);
}

/// The user's choice for photos saved from the camera: off, the film's own frame, or always one.
/// Baked into the saved photo (like a real print: no undo).
class FramePref extends ChangeNotifier {
  FramePref([this._prefs]) : _mode = _prefs?.getString(_k) ?? 'off';
  static const _k = 'frame.mode';
  final SharedPreferences? _prefs;
  String _mode;

  /// 'off', 'film' or a [FrameKind] name.
  String get mode => _mode;
  set mode(String v) {
    if (v == _mode) return;
    _mode = v;
    _prefs?.setString(_k, v);
    notifyListeners();
  }

  /// The frame for a photo of [film], or null for none.
  FrameKind? kindFor(String? film) {
    if (_mode == 'off') return null;
    if (_mode == 'film') return suggestedFrame(film);
    final k = FrameKind.values.where((k) => k.name == _mode).firstOrNull;
    return k == null || k == FrameKind.none ? null : k;
  }

  /// A spec for one photo, or null for none.
  FrameSpec? specFor(String? film, {int? number, String? caption}) {
    final k = kindFor(film);
    return k == null ? null : FrameSpec(k, film: filmDisplayName(film), number: number, caption: caption);
  }
}

/// The number at the end of a photo name ("digital_12.jpg", "portra_7.jpg"), or null.
int? frameNumberOf(String name) {
  final m = RegExp(r'(\d+)\.jpe?g$', caseSensitive: false).firstMatch(name) ?? RegExp(r'(\d+)$').firstMatch(name);
  return m == null ? null : int.tryParse(m.group(1)!);
}

// ---------------------------------------------------------------------------------------------

/// Step 1, before the date stamp: instant cards crop to their window, light-struck burns the edge.
img.Image framePre(img.Image src, FrameSpec f) {
  switch (f.kind) {
    case FrameKind.instantMini:
    case FrameKind.instantSquare:
    case FrameKind.instantWide:
      final a = _instant[f.kind]!;
      return _cropTo(src, a.pw / a.ph);
    case FrameKind.burnt:
      final out = _rgba(src);
      _burn(out, f.seed);
      return out;
    default:
      return src;
  }
}

/// Step 2, after the date stamp: the border around the picture.
img.Image framePost(img.Image src, FrameSpec f) => switch (f.kind) {
      FrameKind.strip => _strip(_rgba(src), f),
      FrameKind.instantMini || FrameKind.instantSquare || FrameKind.instantWide => _instantCard(_rgba(src), f),
      FrameKind.darkroom => _darkroom(_rgba(src), f),
      FrameKind.slide => _slide(_rgba(src), f),
      _ => src,
    };

/// Both steps (no date stamp in between).
img.Image applyFrame(img.Image src, FrameSpec f) => framePost(framePre(src, f), f);

PreviewImage _previewSync(({Uint8List rgba, int w, int h, FrameSpec spec}) a) {
  final src = img.Image.fromBytes(width: a.w, height: a.h, bytes: Uint8List.fromList(a.rgba).buffer, numChannels: 4);
  final out = _rgba(applyFrame(src, a.spec));
  return PreviewImage(Uint8List.fromList(out.toUint8List()), out.width, out.height);
}

/// [applyFrame] on preview pixels, off the UI thread.
Future<PreviewImage> framePreview(PreviewImage p, FrameSpec spec) =>
    compute(_previewSync, (rgba: p.rgba, w: p.width, h: p.height, spec: spec));

// ---- helpers ---------------------------------------------------------------------------------

img.Image _rgba(img.Image im) => im.numChannels == 4 && im.format == img.Format.uint8
    ? im
    : im.convert(numChannels: 4, format: img.Format.uint8, alpha: 255);

Uint8List _px(img.Image im) => im.buffer.asUint8List(0, im.width * im.height * 4);

img.ColorRgba8 _c(int rgb, [int a = 255]) => img.ColorRgba8((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255, a);

img.Image _cropTo(img.Image src, double aspect) {
  final w = src.width, h = src.height;
  if ((w / h - aspect).abs() < 0.01) return src;
  if (w / h > aspect) {
    final nw = (h * aspect).round();
    return img.copyCrop(src, x: (w - nw) ~/ 2, y: 0, width: nw, height: h);
  }
  final nh = (w / aspect).round();
  return img.copyCrop(src, x: 0, y: (h - nh) ~/ 2, width: w, height: nh);
}

/// A canvas of [rgb] with a little grain (paper, film base, card).
img.Image _canvas(int w, int h, int rgb, int seed, {int grain = 6}) {
  final im = img.Image(width: w, height: h, numChannels: 4);
  final px = _px(im);
  final r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
  final rnd = math.Random(seed);
  for (var i = 0; i < px.length; i += 4) {
    final n = grain == 0 ? 0 : rnd.nextInt(grain * 2 + 1) - grain;
    px[i] = (r + n).clamp(0, 255);
    px[i + 1] = (g + n).clamp(0, 255);
    px[i + 2] = (b + n).clamp(0, 255);
    px[i + 3] = 255;
  }
  return im;
}

void _paste(img.Image dst, img.Image src, int x, int y) {
  final d = _px(dst), s = _px(src);
  for (var row = 0; row < src.height; row++) {
    final dy = y + row;
    if (dy < 0 || dy >= dst.height) continue;
    final x0 = math.max(0, -x), x1 = math.min(src.width, dst.width - x);
    if (x1 <= x0) continue;
    d.setRange((dy * dst.width + x + x0) * 4, (dy * dst.width + x + x1) * 4, s, (row * src.width + x0) * 4);
  }
}

/// Only what package:image's fonts can draw: Vietnamese and other accents are dropped to plain letters.
String asciiText(String s) {
  const from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
  const to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final lower = ch.toLowerCase();
    final i = from.indexOf(lower);
    if (i >= 0) {
      b.write(ch == lower ? to[i] : to[i].toUpperCase());
    } else if (r >= 32 && r < 127) {
      b.write(ch);
    }
  }
  return b.toString();
}

/// Width of [_text] output without drawing it.
int _textWidth(String s, int h) {
  s = asciiText(s);
  if (s.isEmpty || h < 4) return 0;
  final font = img.arial48;
  var tw = 0;
  for (final r in s.runes) {
    tw += font.characters[r]?.xAdvance ?? font.size ~/ 2;
  }
  return ((tw + 4) * h / (font.lineHeight + 4)).round();
}

/// Text [h] px tall at (x, y): top-left, or the middle of the top edge with [center].
void _text(img.Image dst, String s, {required int x, required int y, required int h, required int rgb, bool center = false}) {
  s = asciiText(s);
  if (s.isEmpty || h < 4) return;
  final font = img.arial48;
  var tw = 0;
  for (final r in s.runes) {
    tw += font.characters[r]?.xAdvance ?? font.size ~/ 2;
  }
  final tmp = img.Image(width: tw + 4, height: font.lineHeight + 4, numChannels: 4);
  img.drawString(tmp, s, font: font, x: 2, y: 2, color: _c(rgb));
  final t = img.copyResize(tmp, height: h, interpolation: img.Interpolation.average);
  img.compositeImage(dst, t, dstX: center ? x - t.width ~/ 2 : x, dstY: y);
}

/// A Flutter-rendered [TextMask] in [rgb], [h] px tall (narrower if wider than [maxW]), centred on x.
void _maskText(img.Image dst, TextMask m, {required int x, required int y, required int h, required int rgb, required int maxW}) {
  if (m.width == 0 || m.height == 0 || h < 4) return;
  var scale = h / m.height;
  if (m.width * scale > maxW) scale = maxW / m.width;
  final tw = math.max(1, (m.width * scale).round()), th = math.max(1, (m.height * scale).round());
  final x0 = x - tw ~/ 2, y0 = y + (h - th) ~/ 2;
  final px = _px(dst);
  final r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
  for (var ty = 0; ty < th; ty++) {
    final dy = y0 + ty;
    if (dy < 0 || dy >= dst.height) continue;
    final sy = math.min(m.height - 1, (ty / scale).floor());
    for (var tx = 0; tx < tw; tx++) {
      final dx = x0 + tx;
      if (dx < 0 || dx >= dst.width) continue;
      final a = m.alpha[sy * m.width + math.min(m.width - 1, (tx / scale).floor())];
      if (a == 0) continue;
      final i = (dy * dst.width + dx) * 4;
      px[i] = (px[i] + (r - px[i]) * a ~/ 255);
      px[i + 1] = (px[i + 1] + (g - px[i + 1]) * a ~/ 255);
      px[i + 2] = (px[i + 2] + (b - px[i + 2]) * a ~/ 255);
    }
  }
}

String _two(int v) => v.toString().padLeft(2, '0');
String _dateLine(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

/// Smooth 1-D noise in -1..1 along [n] samples: a few seeded sines plus a little jitter.
Float32List _wobble(int n, math.Random r, {double jitter = 0.15, List<double> freqs = const [1.7, 4.3, 9.1, 23.0]}) {
  final ph = [for (final _ in freqs) r.nextDouble() * math.pi * 2];
  final amp = [for (var i = 0; i < freqs.length; i++) 1.0 / (i + 1)];
  final sum = amp.fold<double>(0, (a, b) => a + b) + jitter;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final u = i / math.max(1, n - 1);
    var v = 0.0;
    for (var k = 0; k < freqs.length; k++) {
      v += amp[k] * math.sin(u * freqs[k] * math.pi * 2 + ph[k]);
    }
    out[i] = (v + (r.nextDouble() * 2 - 1) * jitter) / sum;
  }
  return out;
}

// ---- 35 mm strip -----------------------------------------------------------------------------

img.Image _strip(img.Image src0, FrameSpec f) {
  // The film runs along the long side: a portrait photo is laid on its side and turned back.
  final portrait = src0.height > src0.width;
  final src = portrait ? img.copyRotate(src0, angle: -90) : src0;
  final w = src.width, h = src.height;
  final u = h / 24.0; // 1 mm of film
  final reb = (5.5 * u).round(), mar = (1.6 * u).round();
  final out = _canvas(w + 2 * mar, h + 2 * reb, 0x15120F, f.seed);
  _paste(out, src, mar, reb);
  // sprocket holes: 2.8 x 2.0 mm every 4.75 mm, 2 mm from each edge; light shines through them
  final hw = 2.8 * u, hh = 1.98 * u, pitch = 4.75 * u;
  final start = math.Random(f.seed).nextDouble() * pitch;
  for (var x = start - pitch; x < out.width; x += pitch) {
    for (final y in [2.0 * u, out.height - 2.0 * u - hh]) {
      img.fillRect(out,
          x1: x.round(), y1: y.round(), x2: (x + hw).round(), y2: (y + hh).round(), color: _c(0xEDEBE4), radius: 0.45 * u);
    }
  }
  // edge print in the outer 2 mm: film name above, frame numbers below
  const ink = 0xE9A13B;
  final th = (1.25 * u).round(), ty = (0.38 * u).round();
  final name = '${f.film.toUpperCase()}   CHARM-CAM';
  _text(out, name, x: mar + (0.08 * w).round(), y: ty, h: th, rgb: ink);
  _text(out, name, x: mar + (0.58 * w).round(), y: ty, h: th, rgb: ink);
  final n = f.number;
  if (n != null) {
    final by = out.height - ty - th;
    _text(out, '$n', x: mar + (0.12 * w).round(), y: by, h: th, rgb: ink);
    final ax = mar + (0.55 * w).round();
    img.fillPolygon(out, vertices: [
      img.Point(ax, by + th * 0.15),
      img.Point(ax, by + th * 0.85),
      img.Point(ax + th * 0.6, by + th * 0.5),
    ], color: _c(ink));
    _text(out, '${n}A', x: ax + (th * 0.9).round(), y: by, h: th, rgb: ink);
  }
  return portrait ? img.copyRotate(out, angle: 90) : out;
}

// ---- instant film ----------------------------------------------------------------------------

typedef _Card = ({double pw, double ph, double side, double top, double bottom});
const _instant = <FrameKind, _Card>{
  FrameKind.instantMini: (pw: 46, ph: 62, side: 4, top: 6, bottom: 18),
  FrameKind.instantSquare: (pw: 62, ph: 62, side: 5, top: 6, bottom: 18),
  FrameKind.instantWide: (pw: 99, ph: 62, side: 4.5, top: 6, bottom: 18),
};

img.Image _instantCard(img.Image src0, FrameSpec f) {
  final a = _instant[f.kind]!;
  final src = _cropTo(src0, a.pw / a.ph);
  final u = src.width / a.pw;
  final side = (a.side * u).round(), top = (a.top * u).round(), bottom = (a.bottom * u).round();
  final out = _canvas(src.width + 2 * side, src.height + top + bottom, 0xF4F1EA, f.seed, grain: 4);
  // the picture sits a little below the card surface: a faint shadow line around it
  img.fillRect(out, x1: side - 2, y1: top - 2, x2: side + src.width + 1, y2: top + src.height + 1, color: _c(0x000000, 40));
  _paste(out, src, side, top);
  final caption = f.caption ?? (f.date == null ? '' : _dateLine(f.date!));
  if (caption.isNotEmpty) {
    final th = (bottom * 0.24).round(), ty = top + src.height + (bottom - th) ~/ 2;
    final mask = f.caption != null ? f.captionMask : null;
    if (mask != null) {
      _maskText(out, mask, x: out.width ~/ 2, y: ty, h: th, rgb: 0x2E3B6E, maxW: (out.width * 0.9).round());
    } else {
      _text(out, caption, x: out.width ~/ 2, y: ty, h: th, rgb: 0x2E3B6E, center: true);
    }
  }
  return out;
}

// ---- light-struck edge -----------------------------------------------------------------------

void _burn(img.Image im, int seed) {
  final r = math.Random(seed ^ 0x5bd1);
  final w = im.width, h = im.height, px = _px(im);
  final side = r.nextInt(5); // 0,1 left, 2,3 right, 4 top
  final alongN = side == 4 ? w : h, across = side == 4 ? h : w;
  final depth0 = across * (0.18 + r.nextDouble() * 0.16);
  final wob = _wobble(alongN, r, jitter: 0.04);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final d = switch (side) { 0 || 1 => x, 2 || 3 => w - 1 - x, _ => y };
      final along = side == 4 ? x : y;
      final t = 1 - d / (depth0 * (1 + 0.35 * wob[along]));
      if (t <= 0) continue;
      // red at the fringe, orange, then nearly white where the light came straight in
      double cr, cg, cb;
      if (t < 0.4) {
        final k = t / 0.4;
        cr = 150 + 80 * k;
        cg = 20 + 40 * k;
        cb = 10 + 5 * k;
      } else if (t < 0.75) {
        final k = (t - 0.4) / 0.35;
        cr = 230 + 25 * k;
        cg = 60 + 80 * k;
        cb = 15 + 20 * k;
      } else {
        final k = ((t - 0.75) / 0.25).clamp(0.0, 1.0);
        cr = 255;
        cg = 140 + 105 * k;
        cb = 35 + 185 * k;
      }
      final s = t < 0.3 ? t / 0.3 : 1.0;
      final alpha = s * s * (3 - 2 * s) * 0.95;
      final i = (y * w + x) * 4;
      for (var c = 0; c < 3; c++) {
        final p = px[i + c].toDouble(), q = c == 0 ? cr : (c == 1 ? cg : cb);
        final screen = 255 - (255 - p) * (255 - q) / 255;
        px[i + c] = (p + (screen - p) * alpha).round().clamp(0, 255);
      }
    }
  }
}

// ---- darkroom print (filed negative carrier) ------------------------------------------------

img.Image _darkroom(img.Image src, FrameSpec f) {
  final r = math.Random(f.seed ^ 0x2c3);
  final w = src.width, h = src.height, s = math.min(w, h);
  final b = (s * 0.04).round(), m = (s * 0.08).round();
  final out = _canvas(w + 2 * (b + m), h + 2 * (b + m), 0xF5F3EE, f.seed, grain: 3);
  final ox = m + b, oy = m + b;
  _paste(out, src, ox, oy);
  final px = _px(out), ow = out.width, oh = out.height;
  final rough = s * 0.012;
  // per edge: how far the black eats into the picture (inner) and spills onto the paper (outer)
  final inL = _wobble(oh, r), inR = _wobble(oh, r), inT = _wobble(ow, r), inB = _wobble(ow, r);
  final outL = _wobble(oh, r, jitter: 0.5), outR = _wobble(oh, r, jitter: 0.5);
  final outT = _wobble(ow, r, jitter: 0.5), outB = _wobble(ow, r, jitter: 0.5);
  // the filed notch: a small bite on one side, as filed carriers have
  final notchSide = r.nextInt(4), notchAt = 0.2 + r.nextDouble() * 0.6, notchLen = s * 0.05, notchDepth = b * 0.6;
  final g = math.Random(f.seed);
  for (var y = 0; y < oh; y++) {
    final il = ox + rough * (1 + inL[y]), ir = ox + w - rough * (1 + inR[y]);
    var l = m - rough * 0.6 * (1 + outL[y]), rr = ow - m + rough * 0.6 * (1 + outR[y]);
    if (notchSide == 0 && (y - oh * notchAt).abs() < notchLen) l -= notchDepth;
    if (notchSide == 1 && (y - oh * notchAt).abs() < notchLen) rr += notchDepth;
    for (var x = 0; x < ow; x++) {
      if (x < l || x >= rr) continue;
      var t = m - rough * 0.6 * (1 + outT[x]), bb = oh - m + rough * 0.6 * (1 + outB[x]);
      if (notchSide == 2 && (x - ow * notchAt).abs() < notchLen) t -= notchDepth;
      if (notchSide == 3 && (x - ow * notchAt).abs() < notchLen) bb += notchDepth;
      if (y < t || y >= bb) continue;
      final it = oy + rough * (1 + inT[x]), ib = oy + h - rough * (1 + inB[x]);
      if (x >= il && x < ir && y >= it && y < ib) continue; // the picture
      final i = (y * ow + x) * 4, v = 10 + g.nextInt(7);
      px[i] = v;
      px[i + 1] = v;
      px[i + 2] = v - 1;
    }
  }
  return out;
}

// ---- slide mount -----------------------------------------------------------------------------

img.Image _slide(img.Image src, FrameSpec f) {
  final w = src.width, h = src.height;
  final side = (math.max(w, h) * 50 / 36).round();
  final out = _canvas(side, side, 0xE4D8BF, f.seed, grain: 5);
  final ox = (side - w) ~/ 2, oy = (side - h) ~/ 2;
  // a pressed bevel around the window
  final bev = math.max(2, (side * 0.006).round());
  img.fillRect(out, x1: ox - bev * 2, y1: oy - bev * 2, x2: ox + w + bev * 2, y2: oy + h + bev * 2, color: _c(0xFFFFFF, 60), radius: bev * 4);
  img.fillRect(out, x1: ox - bev, y1: oy - bev, x2: ox + w + bev, y2: oy + h + bev, color: _c(0x000000, 70), radius: bev * 3);
  // the picture through a window with rounded corners
  final rad = math.min(w, h) * 0.035;
  final d = _px(out), s = _px(src);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final cx = x < rad ? rad - x : (x > w - 1 - rad ? x - (w - 1 - rad) : 0.0);
      final cy = y < rad ? rad - y : (y > h - 1 - rad ? y - (h - 1 - rad) : 0.0);
      if (cx > 0 && cy > 0 && cx * cx + cy * cy > rad * rad) continue;
      final si = (y * w + x) * 4, di = ((oy + y) * side + ox + x) * 4;
      d[di] = s[si];
      d[di + 1] = s[si + 1];
      d[di + 2] = s[si + 2];
    }
  }
  const ink = 0x6A4A3A;
  final th = (side * 0.032).round();
  _text(out, f.film.toUpperCase(), x: side ~/ 2, y: (oy - th) ~/ 2, h: th, rgb: ink, center: true);
  final by = oy + h + (oy - th) ~/ 2;
  if (f.number != null) _text(out, '${f.number}', x: ox + (w * 0.04).round(), y: by, h: th, rgb: ink);
  final date = f.date;
  if (date != null) {
    final t = '${_months[date.month - 1]} ${date.year}';
    _text(out, t, x: ox + w - _textWidth(t, th) - (w * 0.04).round(), y: by, h: th, rgb: ink);
  }
  return out;
}
