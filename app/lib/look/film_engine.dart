import 'dart:math' as math;
import 'dart:typed_data';
import 'film_look.dart';

/// Applies a [FilmLook] to RGBA pixels in place.
/// Stages: tone + white balance + channel curves (one LUT per channel) ->
/// black & white mix OR colour (saturation / vibrance / 8 colour bands) ->
/// split toning -> vignette -> grain.
/// [strength] 0..1 blends the result with the untouched photo (preset intensity).
/// [accidentSeed] places the light leak and the dust (default [seed]): give each photo its own so a
/// roll does not repeat the same leak.
void applyFilmLook(Uint8List px, int w, int h, FilmLook L, {int seed = 7, double strength = 1.0, int? accidentSeed}) {
  final k = strength.clamp(0.0, 1.0);
  if (k == 0) return;
  final leak = L.leak > 0 ? _Leak(accidentSeed ?? seed, L.leak) : null;
  final lutR = Uint8List(256), lutG = Uint8List(256), lutB = Uint8List(256);
  _buildLuts(L, lutR, lutG, lutB);

  final doColour = !L.mono && (L.saturation != 0 || L.vibrance != 0 || L.hasBands);
  final shadowC = _rgb(L.shadowTint), highC = _rgb(L.highlightTint);
  final splitS = L.shadowAmt > 0, splitH = L.highlightAmt > 0;
  final bandHue = [for (final b in L.bands) b.hue * 30.0];
  final bandSat = [for (final b in L.bands) b.sat];
  final bandLum = [for (final b in L.bands) b.lum];
  final cell = math.max(1, (L.grainSize * 3.0 * w / 640).round());
  final grainAmt = L.grain * 0.16;
  final vig = L.vignette;
  final invW = 1.0 / w, invH = 1.0 / h;
  final split = 0.5 + L.balance * 0.25;

  for (var y = 0; y < h; y++) {
    final ny = (y * invH - 0.5) * 2;
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final o0 = px[i], o1 = px[i + 1], o2 = px[i + 2];
      var r = lutR[px[i]] / 255.0, g = lutG[px[i + 1]] / 255.0, b = lutB[px[i + 2]] / 255.0;

      if (L.mono) {
        final gray = (L.mixR * r + L.mixG * g + L.mixB * b).clamp(0.0, 1.0);
        r = g = b = gray;
        if (splitS || splitH) {
          // duotone: gradient from the shadow tint to the highlight tint, blended by amount
          final amt = (L.shadowAmt * (1 - gray) + L.highlightAmt * gray).clamp(0.0, 1.0);
          final tr = shadowC[0] + (highC[0] - shadowC[0]) * gray;
          final tg = shadowC[1] + (highC[1] - shadowC[1]) * gray;
          final tb = shadowC[2] + (highC[2] - shadowC[2]) * gray;
          r += (tr - r) * amt; g += (tg - g) * amt; b += (tb - b) * amt;
        }
      } else if (doColour) {
        final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
        final d = mx - mn;
        if (d > 1e-5) {
          double hue;
          if (mx == r) {
            hue = ((g - b) / d) % 6;
          } else if (mx == g) {
            hue = (b - r) / d + 2;
          } else {
            hue = (r - g) / d + 4;
          }
          hue *= 60;
          if (hue < 0) hue += 360;
          var s = d / mx, v = mx;

          if (L.hasBands) {
            var k = 7;
            for (var c = 0; c < 7; c++) {
              if (hue < bandCentres[c + 1]) {
                k = c;
                break;
              }
            }
            final c0 = bandCentres[k], c1 = k == 7 ? 360.0 : bandCentres[k + 1];
            final t = (hue - c0) / (c1 - c0);
            final k1 = (k + 1) % 8;
            final w0 = 1 - t, w1 = t;
            hue += w0 * bandHue[k] + w1 * bandHue[k1];
            s *= 1 + w0 * bandSat[k] + w1 * bandSat[k1];
            v += (w0 * bandLum[k] + w1 * bandLum[k1]) * 0.18 * s;
          }
          s *= 1 + L.saturation;
          if (L.vibrance != 0) s *= 1 + L.vibrance * (1 - s);
          s = s < 0 ? 0 : (s > 1 ? 1 : s);
          v = v < 0 ? 0 : (v > 1 ? 1 : v);
          hue = hue % 360;
          if (hue < 0) hue += 360;

          // HSV -> RGB
          final c = v * s;
          final hp = hue / 60;
          final xx = c * (1 - ((hp % 2) - 1).abs());
          final m = v - c;
          double rr, gg, bb;
          if (hp < 1) {
            rr = c; gg = xx; bb = 0;
          } else if (hp < 2) {
            rr = xx; gg = c; bb = 0;
          } else if (hp < 3) {
            rr = 0; gg = c; bb = xx;
          } else if (hp < 4) {
            rr = 0; gg = xx; bb = c;
          } else if (hp < 5) {
            rr = xx; gg = 0; bb = c;
          } else {
            rr = c; gg = 0; bb = xx;
          }
          r = rr + m; g = gg + m; b = bb + m;
        } else if (L.hasBands || L.saturation != 0) {
          // neutral pixel: nothing to saturate
        }
      }

      if (!L.mono && (splitS || splitH)) {
        final yl = 0.299 * r + 0.587 * g + 0.114 * b;
        if (splitS) {
          var ws = (split - yl) / split;
          if (ws > 0) {
            ws = ws * ws * L.shadowAmt;
            r += (shadowC[0] - 0.5) * ws; g += (shadowC[1] - 0.5) * ws; b += (shadowC[2] - 0.5) * ws;
          }
        }
        if (splitH) {
          var wh = (yl - split) / (1 - split);
          if (wh > 0) {
            wh = wh * wh * L.highlightAmt;
            r += (highC[0] - 0.5) * wh; g += (highC[1] - 0.5) * wh; b += (highC[2] - 0.5) * wh;
          }
        }
      }

      if (vig > 0) {
        final nx = (x * invW - 0.5) * 2;
        final f = 1 - vig * (nx * nx + ny * ny) * 0.45;
        final ff = f < 0 ? 0.0 : f;
        r *= ff; g *= ff; b *= ff;
      }

      if (leak != null) {
        final a = leak.at(x * invW, y * invH);
        if (a > 0.002) {   // screen blend: light adds up
          r = 1 - (1 - r) * (1 - leak.r * a);
          g = 1 - (1 - g) * (1 - leak.g * a);
          b = 1 - (1 - b) * (1 - leak.b * a);
        }
      }

      if (grainAmt > 0) {
        final yl = 0.299 * r + 0.587 * g + 0.114 * b;
        final mid = 1 - (2 * yl - 1) * (2 * yl - 1) * 0.6;
        final n = _noise(x ~/ cell, y ~/ cell, seed) * grainAmt * mid;
        r += n; g += n; b += n;
      }

      if (k >= 1) {
        px[i] = _b8(r);
        px[i + 1] = _b8(g);
        px[i + 2] = _b8(b);
      } else {
        px[i] = (o0 + (_b8(r) - o0) * k).round();
        px[i + 1] = (o1 + (_b8(g) - o1) * k).round();
        px[i + 2] = (o2 + (_b8(b) - o2) * k).round();
      }
    }
  }
  if (L.dust > 0) applyDust(px, w, h, L.dust * k, accidentSeed ?? seed);
}

/// One light leak: a warm glow coming in from an edge of the frame.
class _Leak {
  _Leak(int seed, double amount) {
    final rnd = math.Random(seed * 7919 + 13);
    edge = rnd.nextInt(4);
    pos = 0.15 + rnd.nextDouble() * 0.7;
    spread = 0.18 + rnd.nextDouble() * 0.3;
    depth = 0.10 + rnd.nextDouble() * 0.18 + amount * 0.12;
    const palette = [
      [1.0, 0.42, 0.08], // orange
      [1.0, 0.18, 0.12], // red
      [1.0, 0.30, 0.50], // magenta
      [1.0, 0.68, 0.22], // amber
    ];
    final c = palette[rnd.nextInt(palette.length)];
    r = c[0];
    g = c[1];
    b = c[2];
    amt = amount * 0.95;
  }
  late final int edge;
  late final double pos, spread, depth, r, g, b, amt;

  /// Strength 0..1 at normalised (u, v).
  double at(double u, double v) {
    final (along, inward) = switch (edge) { 0 => (v, u), 1 => (v, 1 - u), 2 => (u, v), _ => (u, 1 - v) };
    final da = (along - pos) / spread;
    return amt * math.exp(-inward / depth) * math.exp(-0.5 * da * da);
  }
}

/// Dust specks (mostly light: dust on the negative prints white) and a few long scratches.
void applyDust(Uint8List px, int w, int h, double amount, int seed) {
  if (amount <= 0) return;
  final rnd = math.Random(seed * 104729 + 7);
  final scale = math.max(1.0, w / 900);
  final specks = (amount * 45 + amount * 60 * w * h / 1e6).round();
  for (var s = 0; s < specks; s++) {
    final cx = rnd.nextDouble() * w, cy = rnd.nextDouble() * h;
    final rad = scale * (0.5 + rnd.nextDouble() * rnd.nextDouble() * 3.0);
    final light = rnd.nextDouble() < 0.75;
    final a = (0.35 + rnd.nextDouble() * 0.5) * amount.clamp(0.3, 1.0);
    final r0 = rad.ceil() + 1;
    for (var y = (cy - r0).floor(); y <= cy + r0; y++) {
      if (y < 0 || y >= h) continue;
      for (var x = (cx - r0).floor(); x <= cx + r0; x++) {
        if (x < 0 || x >= w) continue;
        final d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
        final f = (1 - d / rad).clamp(0.0, 1.0) * a;
        if (f <= 0) continue;
        final i = (y * w + x) * 4;
        for (var c = 0; c < 3; c++) {
          final v = px[i + c];
          px[i + c] = light ? (v + (255 - v) * f).round() : (v * (1 - f * 0.8)).round();
        }
      }
    }
  }
  final scratches = (amount * 3.2).floor();
  for (var s = 0; s < scratches; s++) {
    var x = rnd.nextDouble() * w;
    final y0 = (rnd.nextDouble() * h * 0.5).floor();
    final y1 = math.min(h, y0 + (h * (0.3 + rnd.nextDouble() * 0.7)).floor());
    final drift = (rnd.nextDouble() - 0.5) * 0.15;
    final a = 0.18 + 0.22 * amount;
    for (var y = y0; y < y1; y++) {
      x += drift;
      final xi = x.floor();
      for (var dx = 0; dx < scale.ceil(); dx++) {
        final xx = xi + dx;
        if (xx < 0 || xx >= w) continue;
        final i = (y * w + xx) * 4;
        for (var c = 0; c < 3; c++) {
          final v = px[i + c];
          px[i + c] = (v + (255 - v) * a).round();
        }
      }
    }
  }
}

int _b8(double v) {
  final n = (v * 255 + 0.5).floor();
  return n < 0 ? 0 : (n > 255 ? 255 : n);
}

List<double> _rgb(int c) => [((c >> 16) & 255) / 255.0, ((c >> 8) & 255) / 255.0, (c & 255) / 255.0];

/// Deterministic value noise in -1..1 for an integer cell.
double _noise(int x, int y, int seed) {
  var h = (x * 374761393 + y * 668265263 + seed * 1274126177) & 0xFFFFFFFF;
  h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF;
  h = (h ^ (h >> 16)) & 0xFFFF;
  return h / 32767.5 - 1;
}

void _buildLuts(FilmLook L, Uint8List lr, Uint8List lg, Uint8List lb) {
  final gain = math.pow(2, L.exposure).toDouble();
  // White balance shift: temp (+ = amber), tint (+ = magenta)
  final wr = 1 + 0.16 * L.temp + 0.04 * L.tint;
  final wg = 1 - 0.10 * L.tint;
  final wb = 1 - 0.16 * L.temp + 0.04 * L.tint;
  for (var i = 0; i < 256; i++) {
    var v = i / 255.0 * gain;
    v = v < 0 ? 0 : (v > 1 ? 1 : v);
    // shadows / highlights
    v += 0.25 * L.shadows * (1 - v) * (1 - v) * (v < 0.5 ? 1 : 0.5);
    v += 0.25 * L.highlights * v * v;
    v = v < 0 ? 0 : (v > 1 ? 1 : v);
    // contrast: blend with a smooth S-curve (negative = flatten)
    final s = v * v * (3 - 2 * v);
    v += L.contrast * (s - v);
    // fade: lifted blacks, slightly dimmed whites
    if (L.fade > 0) v = L.fade * 0.16 + v * (1 - L.fade * 0.20);
    v = v < 0 ? 0 : (v > 1 ? 1 : v);
    lr[i] = _b8(_curve(L.curveR, v) * wr);
    lg[i] = _b8(_curve(L.curveG, v) * wg);
    lb[i] = _b8(_curve(L.curveB, v) * wb);
  }
}

/// Catmull-Rom style curve through [pts] (x ascending, endpoints implied at 0/1).
double _curve(List<Pt> pts, double x) {
  if (pts.isEmpty) return x;
  final p = <Pt>[if (pts.first.x > 0) const Pt(0, 0), ...pts, if (pts.last.x < 1) const Pt(1, 1)];
  if (x <= p.first.x) return p.first.y;
  for (var i = 0; i < p.length - 1; i++) {
    if (x <= p[i + 1].x) {
      final x0 = p[i].x, x1 = p[i + 1].x;
      final t = (x - x0) / (x1 - x0);
      double slope(int k) {
        final a = p[math.max(0, k - 1)], b = p[math.min(p.length - 1, k + 1)];
        return b.x == a.x ? 0 : (b.y - a.y) / (b.x - a.x);
      }
      final m0 = slope(i) * (x1 - x0), m1 = slope(i + 1) * (x1 - x0);
      final t2 = t * t, t3 = t2 * t;
      final y = (2 * t3 - 3 * t2 + 1) * p[i].y + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * p[i + 1].y + (t3 - t2) * m1;
      return y < 0 ? 0 : (y > 1 ? 1 : y);
    }
  }
  return p.last.y;
}
