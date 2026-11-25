import 'dart:math' as math;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

/// The user's switch: print the capture date on synced / downloaded photos. Off by default.
class DateStampPref extends ChangeNotifier {
  DateStampPref([this._prefs]) : _on = _prefs?.getBool(_k) ?? false;
  static const _k = 'stamp.on';
  final SharedPreferences? _prefs;
  bool _on;
  bool get on => _on;
  set on(bool v) {
    if (v == _on) return;
    _on = v;
    _prefs?.setBool(_k, v);
    notifyListeners();
  }
}

/// When the photo was taken, from its EXIF (DateTimeOriginal, else DateTime). Null if absent or junk.
DateTime? captureDate(img.ExifData exif) {
  String? raw;
  if (exif.containsKey('ifd0') && exif.imageIfd.sub.containsKey('exif')) raw = exif.exifIfd[0x9003]?.toString();
  raw ??= exif.containsKey('ifd0') ? exif.imageIfd[0x0132]?.toString() : null;
  final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})').firstMatch(raw?.trim() ?? '');
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  if (v[0] < 1990 || v[1] < 1 || v[1] > 12 || v[2] < 1 || v[2] > 31) return null;
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}

/// The text a '90s date back prints: two-digit year with an apostrophe, month and day unpadded.
String stampText(DateTime d) => "'${(d.year % 100).toString().padLeft(2, '0')} ${d.month} ${d.day}";

// Seven segments in a unit cell 0.56 wide, 1 tall: (x, y, w, h). a b c d e f g.
const _seg = <List<double>>[
  [0.08, 0.00, 0.40, 0.12], // a top
  [0.44, 0.06, 0.12, 0.42], // b top right
  [0.44, 0.52, 0.12, 0.42], // c bottom right
  [0.08, 0.88, 0.40, 0.12], // d bottom
  [0.00, 0.52, 0.12, 0.42], // e bottom left
  [0.00, 0.06, 0.12, 0.42], // f top left
  [0.08, 0.44, 0.40, 0.12], // g middle
];
const _digits = <int>[0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F]; // bit 0 = a

/// Draws [stampText] of [d] in the bottom-right corner of an RGBA buffer, as glowing orange
/// seven-segment digits (light added to the picture, like the LEDs of a film date back).
void drawDateStamp(Uint8List rgba, int w, int h, DateTime d) {
  final text = stampText(d);
  final hPx = math.max(12, (math.min(w, h) * 0.045).round());
  final cellW = hPx * 0.56, gap = hPx * 0.22, tickW = hPx * 0.25, spaceW = hPx * 0.35;
  // Rectangles in pixels, relative to the text origin (top-left).
  final rects = <List<double>>[];
  var x = 0.0;
  for (final ch in text.split('')) {
    if (ch == "'") {
      rects.add([x + tickW * 0.3, 0, tickW * 0.45, hPx * 0.3]);
      x += tickW;
    } else if (ch == ' ') {
      x += spaceW;
    } else {
      final bits = _digits[int.parse(ch)];
      for (var s = 0; s < 7; s++) {
        if (bits & (1 << s) == 0) continue;
        final r = _seg[s];
        rects.add([x + r[0] * hPx, r[1] * hPx, r[2] * hPx, r[3] * hPx]);
      }
      x += cellW + gap;
    }
  }
  final textW = x - gap;
  final pad = (hPx * 0.6).ceil();
  final rw = textW.ceil() + 2 * pad, rh = hPx + 2 * pad;
  final ox = w - (w * 0.05).round() - rw + pad, oy = h - (h * 0.05).round() - rh + pad;   // text origin in the image
  const slant = 0.12;   // italic, like the real thing

  // Coverage of the segments, 3x3 samples per pixel.
  final core = Float32List(rw * rh);
  for (var py = 0; py < rh; py++) {
    for (var px = 0; px < rw; px++) {
      var hit = 0;
      for (var sy = 0; sy < 3; sy++) {
        for (var sx = 0; sx < 3; sx++) {
          final ty = py - pad + (sy + 0.5) / 3;
          final tx = px - pad + (sx + 0.5) / 3 + (ty - hPx) * slant;   // undo the slant
          for (final r in rects) {
            if (tx >= r[0] && tx < r[0] + r[2] && ty >= r[1] && ty < r[1] + r[3]) {
              hit++;
              break;
            }
          }
        }
      }
      core[py * rw + px] = hit / 9;
    }
  }
  final glow = _blur(_blur(core, rw, rh, math.max(1, (hPx * 0.12).round())), rw, rh, math.max(1, (hPx * 0.12).round()));

  for (var py = 0; py < rh; py++) {
    final iy = oy - pad + py;
    if (iy < 0 || iy >= h) continue;
    for (var px = 0; px < rw; px++) {
      final ix = ox - pad + px;
      if (ix < 0 || ix >= w) continue;
      final c = core[py * rw + px], g = glow[py * rw + px];
      if (c == 0 && g < 0.01) continue;
      final i = (iy * w + ix) * 4;
      // Orange light added to the picture, the centre of each stroke burnt a little toward yellow-white.
      final a = c * 0.95 + g * 0.6;
      // On a bright background the light can only clip, so pull green/blue down there to stay orange.
      final under = 1 - c * 0.45;
      final r = rgba[i] + a * 255, gg = rgba[i + 1] * under + a * 75 + c * 25, b = rgba[i + 2] * (1 - c * 0.8) + a * 8;
      rgba[i] = r > 255 ? 255 : r.round();
      rgba[i + 1] = gg > 255 ? 255 : gg.round();
      rgba[i + 2] = b > 255 ? 255 : b.round();
    }
  }
}

Float32List _blur(Float32List src, int w, int h, int r) {
  final tmp = Float32List(w * h), out = Float32List(w * h);
  final n = 2 * r + 1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s = 0.0;
      for (var k = -r; k <= r; k++) {
        final xx = x + k;
        if (xx >= 0 && xx < w) s += src[y * w + xx];
      }
      tmp[y * w + x] = s / n;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s = 0.0;
      for (var k = -r; k <= r; k++) {
        final yy = y + k;
        if (yy >= 0 && yy < h) s += tmp[yy * w + x];
      }
      out[y * w + x] = s / n;
    }
  }
  return out;
}
