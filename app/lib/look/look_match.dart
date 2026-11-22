import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'develop.dart';
import 'film_engine.dart';
import 'film_look.dart';
import 'live_render.dart';

/// Removes frames and backgrounds around a photo (screenshots, polaroid
/// borders): edge rows / columns that are smooth (flat or a linear gradient).
PreviewImage trimBorders(PreviewImage p) {
  final w = p.width, h = p.height;
  double y(int x, int yy) {
    final i = (yy * w + x) * 4;
    return _luma(p.rgba[i], p.rgba[i + 1], p.rgba[i + 2]) * 255;
  }
  bool smoothRow(int yy, int x0, int x1) {
    if (x1 - x0 < 8) return false;
    var s = 0.0;
    for (var x = x0 + 1; x < x1 - 1; x++) {
      s += (y(x - 1, yy) - 2 * y(x, yy) + y(x + 1, yy)).abs();
    }
    return s / (x1 - x0 - 2) < 1.2;
  }
  bool smoothCol(int x, int y0, int y1) {
    if (y1 - y0 < 8) return false;
    var s = 0.0;
    for (var yy = y0 + 1; yy < y1 - 1; yy++) {
      s += (y(x, yy - 1) - 2 * y(x, yy) + y(x, yy + 1)).abs();
    }
    return s / (y1 - y0 - 2) < 1.2;
  }
  var x0 = 0, x1 = w, y0 = 0, y1 = h;
  for (var pass = 0; pass < 3; pass++) {
    while (y0 < y1 - 8 && smoothRow(y0, x0, x1)) {
      y0++;
    }
    while (y1 > y0 + 8 && smoothRow(y1 - 1, x0, x1)) {
      y1--;
    }
    while (x0 < x1 - 8 && smoothCol(x0, y0, y1)) {
      x0++;
    }
    while (x1 > x0 + 8 && smoothCol(x1 - 1, y0, y1)) {
      x1--;
    }
  }
  if ((x1 - x0) * (y1 - y0) < w * h * 0.1) return p; // nothing sensible left
  if (x0 == 0 && y0 == 0 && x1 == w && y1 == h) return p;
  final cw = x1 - x0, ch = y1 - y0;
  final out = Uint8List(cw * ch * 4);
  for (var yy = 0; yy < ch; yy++) {
    out.setRange(yy * cw * 4, (yy + 1) * cw * 4, p.rgba, ((y0 + yy) * w + x0) * 4);
  }
  return PreviewImage(out, cw, ch);
}

/// Builds a [FilmLook] that moves [src] towards the colour grade of a
/// reference photo, by fitting the develop sliders so that the photo's tone and
/// colour statistics match the reference. Global grade only: it cannot move
/// objects around or repaint a single object, and a reference with very
/// different content than [src] gives a rougher match.
class LookMatch {
  const LookMatch(this.look, this.notes, this.before, this.after);
  final FilmLook look;
  final List<String> notes; // human-readable list of what was changed
  final double before, after; // statistics distance (lower = closer)
  double get improvement => before <= 0 ? 0 : 1 - after / before;
}

class _Stats {
  _Stats(this.v);
  final List<double> v;
}

const _fitSide = 96;

PreviewImage _small(PreviewImage p) => downscale(p, _fitSide);

double _luma(int r, int g, int b) => (0.299 * r + 0.587 * g + 0.114 * b) / 255;

/// 7 luma percentiles, mean saturation, and the colour cast (R-L, G-L, B-L)
/// of the shadow, mid and highlight thirds.
_Stats _stats(Uint8List px) {
  final n = px.length ~/ 4;
  final ls = Float64List(n);
  var satSum = 0.0;
  for (var i = 0; i < n; i++) {
    final r = px[i * 4], g = px[i * 4 + 1], b = px[i * 4 + 2];
    ls[i] = _luma(r, g, b);
    final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    satSum += mx == 0 ? 0 : (mx - mn) / mx;
  }
  final sorted = Float64List.fromList(ls)..sort();
  double pct(double q) => sorted[(q * (n - 1)).round()];
  final p33 = pct(0.33), p66 = pct(0.66);
  final sum = List.filled(9, 0.0), cnt = List.filled(3, 0);
  for (var i = 0; i < n; i++) {
    final z = ls[i] < p33 ? 0 : (ls[i] < p66 ? 1 : 2);
    cnt[z]++;
    sum[z * 3] += px[i * 4] / 255 - ls[i];
    sum[z * 3 + 1] += px[i * 4 + 1] / 255 - ls[i];
    sum[z * 3 + 2] += px[i * 4 + 2] / 255 - ls[i];
  }
  return _Stats([
    pct(0.02), pct(0.10), pct(0.25), pct(0.50), pct(0.75), pct(0.90), pct(0.98),
    satSum / n,
    for (var z = 0; z < 3; z++)
      for (var c = 0; c < 3; c++) sum[z * 3 + c] / math.max(1, cnt[z]),
  ]);
}

double _dist(_Stats a, _Stats b) {
  var d = 0.0;
  // Black / white points and the spread matter most; mid-tones depend on the scene, so they weigh little.
  const w = [4.0, 3.0, 1.0, 0.5, 1.0, 1.5, 3.0];
  for (var i = 0; i < 7; i++) {
    final e = a.v[i] - b.v[i];
    d += e * e * w[i];
  }
  final es = a.v[7] - b.v[7];
  d += es * es * 3;
  for (var i = 8; i < 17; i++) {
    final e = a.v[i] - b.v[i];
    d += e * e * 6;
  }
  return d;
}

/// Mean absolute difference to the 3x3 neighbourhood, over the flattest half of
/// the picture: a simple noise / grain measure.
double _noise(PreviewImage p) {
  final w = p.width, h = p.height;
  if (w < 8 || h < 8) return 0;
  final ys = Float64List(w * h);
  for (var i = 0; i < w * h; i++) {
    ys[i] = _luma(p.rgba[i * 4], p.rgba[i * 4 + 1], p.rgba[i * 4 + 2]) * 255;
  }
  final diffs = <double>[], grads = <double>[];
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      var m = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx != 0 || dy != 0) m += ys[(y + dy) * w + x + dx];
        }
      }
      m /= 8;
      final c = ys[y * w + x];
      diffs.add((c - m).abs());
      grads.add((ys[y * w + x + 1] - ys[y * w + x - 1]).abs() + (ys[(y + 1) * w + x] - ys[(y - 1) * w + x]).abs());
    }
  }
  final order = List<int>.generate(diffs.length, (i) => i)..sort((a, b) => grads[a].compareTo(grads[b]));
  final keep = order.take(diffs.length ~/ 2);
  var s = 0.0;
  for (final i in keep) {
    s += diffs[i];
  }
  return s / math.max(1, keep.length);
}

/// Centre luma divided by corner luma.
double _vigRatio(PreviewImage p) {
  final w = p.width, h = p.height;
  double avg(int x0, int y0, int x1, int y1) {
    var s = 0.0, c = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * w + x) * 4;
        s += _luma(p.rgba[i], p.rgba[i + 1], p.rgba[i + 2]);
        c++;
      }
    }
    return c == 0 ? 0.5 : s / c;
  }
  final cw = w ~/ 6, ch = h ~/ 6;
  final corners = (avg(0, 0, cw, ch) + avg(w - cw, 0, w, ch) + avg(0, h - ch, cw, h) + avg(w - cw, h - ch, w, h)) / 4;
  final centre = avg(w ~/ 3, h ~/ 3, w * 2 ~/ 3, h * 2 ~/ 3);
  return centre / math.max(0.02, corners);
}

int _tintColour(double dr, double dg, double db) {
  final m = math.max(dr.abs(), math.max(dg.abs(), db.abs()));
  if (m < 1e-4) return 0x808080;
  int c(double d) => (128 + d / m * 110).round().clamp(0, 255);
  return (c(dr) << 16) | (c(dg) << 8) | c(db);
}

String _hueName(int rgb) {
  final r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
  final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
  if (mx - mn < 25) return 'neutral';
  double h;
  if (mx == r) {
    h = 60 * (((g - b) / (mx - mn)) % 6);
  } else if (mx == g) {
    h = 60 * ((b - r) / (mx - mn) + 2);
  } else {
    h = 60 * ((r - g) / (mx - mn) + 4);
  }
  const names = ['red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'magenta'];
  return names[((h + 22.5) % 360 ~/ 45).clamp(0, 7)];
}

class _Param {
  const _Param(this.name, this.lo, this.hi, this.get, this.set);
  final String name;
  final double lo, hi;
  final double Function(FilmLook) get;
  final FilmLook Function(FilmLook, double) set;
}

final _params = <_Param>[
  _Param('exposure', -0.35, 0.35, (l) => l.exposure, (l, v) => l.copyWith(exposure: v)),
  _Param('contrast', -1, 1, (l) => l.contrast, (l, v) => l.copyWith(contrast: v)),
  _Param('highlights', -1, 1, (l) => l.highlights, (l, v) => l.copyWith(highlights: v)),
  _Param('shadows', -1, 1, (l) => l.shadows, (l, v) => l.copyWith(shadows: v)),
  _Param('fade', 0, 1, (l) => l.fade, (l, v) => l.copyWith(fade: v)),
  _Param('saturation', -1, 1, (l) => l.saturation, (l, v) => l.copyWith(saturation: v)),
  _Param('vibrance', -1, 1, (l) => l.vibrance, (l, v) => l.copyWith(vibrance: v)),
  _Param('temp', -1, 1, (l) => l.temp, (l, v) => l.copyWith(temp: v)),
  _Param('tint', -1, 1, (l) => l.tint, (l, v) => l.copyWith(tint: v)),
  _Param('shadowAmt', 0, 1, (l) => l.shadowAmt, (l, v) => l.copyWith(shadowAmt: v)),
  _Param('highlightAmt', 0, 1, (l) => l.highlightAmt, (l, v) => l.copyWith(highlightAmt: v)),
];

/// Fits a look. [ref] and [src] are decoded photos (any size).
LookMatch matchLook(PreviewImage ref0, PreviewImage src) {
  final ref = trimBorders(downscale(ref0, 800));
  final r = _small(ref), s = _small(src);
  final rs = _stats(r.rgba);
  final s0 = _stats(s.rgba);
  final mono = rs.v[7] < 0.05;

  // Direction of the colour cast in the shadows / highlights, relative to the source.
  int tintOf(int z) => _tintColour(
      rs.v[8 + z * 3] - s0.v[8 + z * 3], rs.v[9 + z * 3] - s0.v[9 + z * 3], rs.v[10 + z * 3] - s0.v[10 + z * 3]);
  // Lifted blacks are the signature of a faded look: start from the black-point difference.
  final f0 = ((rs.v[0] - s0.v[0]) / 0.16).clamp(0.0, 0.8).toDouble();
  var look = FilmLook(mono: mono, fade: f0, shadowTint: tintOf(0), highlightTint: tintOf(2));

  double cost(FilmLook l) {
    final px = Uint8List.fromList(s.rgba);
    applyFilmLook(px, s.width, s.height, l);
    var reg = 0.0; // prefer the simpler explanation when several settings fit equally well
    for (final p in _params) {
      reg += p.get(l).abs();
    }
    return _dist(_stats(px), rs) + 0.012 * reg;
  }

  final before = cost(look);
  var best = before;
  var step = 0.25;
  for (var round = 0; round < 7; round++) {
    for (final p in _params) {
      if (mono && (p.name == 'saturation' || p.name == 'vibrance' || p.name == 'temp' || p.name == 'tint' || p.name.endsWith('Amt'))) {
        continue;
      }
      for (final dir in const [1.0, -1.0]) {
        final cur = p.get(look);
        final v = (cur + dir * step).clamp(p.lo, p.hi).toDouble();
        if (v == cur) continue;
        final cand = p.set(look, v);
        final c = cost(cand);
        if (c < best - 1e-6) {
          best = c;
          look = cand;
          break;
        }
      }
    }
    step *= 0.6;
  }

  // Texture: measured on the full-size photos, scaled by what the engine itself produces.
  final rn = _noise(downscale(ref, 640)), sn = _noise(downscale(src, 640));
  final flat = PreviewImage(Uint8List.fromList([for (var i = 0; i < 96 * 96; i++) ...[128, 128, 128, 255]]), 96, 96);
  final fpx = Uint8List.fromList(flat.rgba);
  applyFilmLook(fpx, 96, 96, const FilmLook(grain: 1, grainSize: 0.3));
  final unit = _noise(PreviewImage(fpx, 96, 96));
  final grain = unit <= 0 ? 0.0 : ((rn - sn) / unit).clamp(0.0, 1.0);
  if (grain > 0.05) look = look.copyWith(grain: (grain * 20).round() / 20);

  final vr = _vigRatio(r) - _vigRatio(s);
  final vpx = Uint8List.fromList([for (var i = 0; i < 96 * 96; i++) ...[180, 180, 180, 255]]);
  applyFilmLook(vpx, 96, 96, const FilmLook(vignette: 1));
  final unitV = _vigRatio(PreviewImage(vpx, 96, 96)) - 1;
  if (unitV > 0 && vr > 0.04) look = look.copyWith(vignette: ((vr / unitV).clamp(0.0, 1.0) * 20).round() / 20);

  // round for readable sliders
  double q(double v) => (v * 20).round() / 20;
  look = look.copyWith(
    exposure: q(look.exposure), contrast: q(look.contrast), highlights: q(look.highlights), shadows: q(look.shadows),
    fade: q(look.fade), saturation: q(look.saturation), vibrance: q(look.vibrance), temp: q(look.temp), tint: q(look.tint),
    shadowAmt: q(look.shadowAmt), highlightAmt: q(look.highlightAmt),
  );
  final after = cost(look);
  return LookMatch(look, describeLook(look), before, after);
}

String _sgn(double v) => '${v > 0 ? '+' : ''}${(v * 100).round()}';

/// Plain-language list of the settings that make up [l] (the suggestion list).
List<String> describeLook(FilmLook l) {
  final out = <String>[];
  if (l.mono) out.add('Black & white');
  if (l.exposure.abs() >= 0.05) out.add('Exposure ${_sgn(l.exposure)}: ${l.exposure > 0 ? 'brighter' : 'darker'} overall');
  if (l.contrast.abs() >= 0.05) out.add('Contrast ${_sgn(l.contrast)}: ${l.contrast > 0 ? 'punchier' : 'softer, flatter'}');
  if (l.highlights.abs() >= 0.05) out.add('Highlights ${_sgn(l.highlights)}');
  if (l.shadows.abs() >= 0.05) out.add('Shadows ${_sgn(l.shadows)}: ${l.shadows > 0 ? 'opened up' : 'deeper'}');
  if (l.fade >= 0.05) out.add('Fade ${_sgn(l.fade)}: lifts the blacks for a matte, film look');
  if (l.saturation.abs() >= 0.05) out.add('Saturation ${_sgn(l.saturation)}');
  if (l.vibrance.abs() >= 0.05) out.add('Vibrance ${_sgn(l.vibrance)}');
  if (l.temp.abs() >= 0.05) out.add('Temperature ${_sgn(l.temp)}: ${l.temp > 0 ? 'warmer' : 'cooler'}');
  if (l.tint.abs() >= 0.05) out.add('Tint ${_sgn(l.tint)}: ${l.tint > 0 ? 'towards magenta' : 'towards green'}');
  if (l.shadowAmt >= 0.05) out.add('Shadow tint ${_hueName(l.shadowTint)} ${_sgn(l.shadowAmt)}');
  if (l.highlightAmt >= 0.05) out.add('Highlight tint ${_hueName(l.highlightTint)} ${_sgn(l.highlightAmt)}');
  if (l.grain >= 0.05) out.add('Grain ${_sgn(l.grain)}');
  if (l.vignette >= 0.05) out.add('Vignette ${_sgn(l.vignette)}');
  return out;
}

LookMatch _matchSync(({Uint8List rr, int rw, int rh, Uint8List sr, int sw, int sh}) a) =>
    matchLook(PreviewImage(a.rr, a.rw, a.rh), PreviewImage(a.sr, a.sw, a.sh));

/// Off the UI thread.
Future<LookMatch> matchLookAsync(PreviewImage ref, PreviewImage src) =>
    compute(_matchSync, (rr: ref.rgba, rw: ref.width, rh: ref.height, sr: src.rgba, sw: src.width, sh: src.height));
