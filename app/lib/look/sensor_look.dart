import 'dart:math' as math;
import 'dart:typed_data';
import '../protocol.dart';

/// Approximation of what the OV2640 ISP does for a [FilmParams] preset, applied
/// to RGBA pixels in place. Numbers follow the register tables of the
/// esp32-camera driver (ov2640_settings.h):
///  * contrast  : Y gain 0x18..0x28 around 0x20 (0.75 .. 1.25)
///  * brightness: Y offset 16 levels per step
///  * saturation: U/V gain 0x28..0x68 around 0x48 (0.55 .. 1.44)
///  * effects   : fixed U/V (Cb/Cr) pairs: grey 80/80, red 40/C0, green 40/40,
///                blue A0/40, sepia 40/A6; negative inverts
///  * wb / ae / gain: simple channel gains, exposure stops, noise
/// It is a preview, not a calibrated model of the sensor.
const _satGain = [0x28, 0x38, 0x48, 0x58, 0x68];

// Cb, Cr (0..255) of the fixed-colour effects, index = effect (0 none, 1 neg, 2 gray, 3 red, 4 green, 5 blue, 6 sepia)
const _tint = <int, List<int>>{
  2: [0x80, 0x80],
  3: [0x40, 0xC0],
  4: [0x40, 0x40],
  5: [0xA0, 0x40],
  6: [0x40, 0xA6],
};

// White-balance presets: R, G, B gains (cloudy warms the picture, home cools it)
const _wbGain = <List<double>>[
  [1.0, 1.0, 1.0], // auto
  [1.0, 1.0, 1.0], // sunny (reference light)
  [1.10, 1.0, 0.88], // cloudy -> warmer
  [0.96, 1.04, 0.98], // office (fluorescent green bias)
  [0.88, 1.0, 1.14], // home (tungsten) -> cooler
];

void applySensorLook(Uint8List rgba, FilmParams f, {int seed = 1}) {
  final wb = _wbGain[f.wb.clamp(0, 4)];
  final exposure = math.pow(2, f.ae * 0.25).toDouble();
  final cGain = 1.0 + 0.125 * f.contrast;
  final bOff = 16.0 * f.brightness;
  final sat = _satGain[(f.saturation + 2).clamp(0, 4)] / 0x48;
  final tint = _tint[f.effect];
  final negative = f.effect == 1;
  // High AGC ceilings in the dark mean noise; -1 = sensor default (≈ 8x)
  final g = f.gain < 0 ? 2 : f.gain;
  final noise = (g - 2) * 3.0;
  final rnd = math.Random(seed);

  for (var i = 0; i < rgba.length; i += 4) {
    var r = rgba[i] * wb[0] * exposure;
    var gr = rgba[i + 1] * wb[1] * exposure;
    var b = rgba[i + 2] * wb[2] * exposure;
    if (noise > 0) {
      final n = (rnd.nextDouble() - 0.5) * 2 * noise;
      r += n;
      gr += n;
      b += n;
    }
    var y = 0.299 * r + 0.587 * gr + 0.114 * b;
    var cb = -0.168736 * r - 0.331264 * gr + 0.5 * b; // centred (-128..127)
    var cr = 0.5 * r - 0.418688 * gr - 0.081312 * b;

    y = (y - 128) * cGain + 128 + bOff;
    cb *= sat;
    cr *= sat;
    if (tint != null) {
      cb = (tint[0] - 128).toDouble();
      cr = (tint[1] - 128).toDouble();
      // fixed-colour effects are monochrome: the saturation gain does not apply
    }
    if (negative) {
      y = 255 - y;
      cb = -cb;
      cr = -cr;
    }
    final or = y + 1.402 * cr;
    final og = y - 0.344136 * cb - 0.714136 * cr;
    final ob = y + 1.772 * cb;
    rgba[i] = or < 0 ? 0 : (or > 255 ? 255 : or.round());
    rgba[i + 1] = og < 0 ? 0 : (og > 255 ? 255 : og.round());
    rgba[i + 2] = ob < 0 ? 0 : (ob > 255 ? 255 : ob.round());
  }
}
