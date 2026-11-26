/// Phone-side "develop" recipe of one film: everything the OV2640 cannot do.
/// Applied by film_engine.dart (preview and real develop use the same code).
library;

import 'dart:convert';

class Band {
  /// Hue shift -1..1 (±30°), saturation -1..1, luminance -1..1
  final double hue, sat, lum;
  const Band([this.hue = 0, this.sat = 0, this.lum = 0]);
  bool get isZero => hue == 0 && sat == 0 && lum == 0;
  List<double> toJson() => [hue, sat, lum];
  static Band fromJson(List<dynamic> j) => Band((j[0] as num).toDouble(), (j[1] as num).toDouble(), (j[2] as num).toDouble());
  @override
  bool operator ==(Object other) => other is Band && other.hue == hue && other.sat == sat && other.lum == lum;
  @override
  int get hashCode => Object.hash(hue, sat, lum);
}

/// Colour bands, in hue order (centres 0°, 30°, 60°, 120°, 180°, 240°, 270°, 300°).
const bandNames = ['Red', 'Orange', 'Yellow', 'Green', 'Aqua', 'Blue', 'Purple', 'Magenta'];
const bandCentres = [0.0, 30.0, 60.0, 120.0, 180.0, 240.0, 270.0, 300.0];
const bandSwatch = [0xE53935, 0xFB8C00, 0xFDD835, 0x43A047, 0x00ACC1, 0x1E88E5, 0x7E57C2, 0xD81B60];

class Pt {
  final double x, y;
  const Pt(this.x, this.y);
  @override
  bool operator ==(Object other) => other is Pt && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
}

class FilmLook {
  // Tone
  final double exposure; // stops, -1..1
  final double contrast; // -1..1
  final double highlights; // -1..1
  final double shadows; // -1..1
  final double fade; // 0..1 (lifted blacks)
  // Colour
  final double saturation; // -1..1
  final double vibrance; // -1..1
  final List<Band> bands; // 8
  // White balance shift, Fuji-style grid: temp -1 (blue) .. 1 (amber), tint -1 (green) .. 1 (magenta)
  final double temp, tint;
  // Split toning
  final int shadowTint, highlightTint; // 0xRRGGBB
  final double shadowAmt, highlightAmt; // 0..1
  final double balance; // -1..1, moves the shadow/highlight split
  // Black & white
  final bool mono;
  final double mixR, mixG, mixB;
  // Per-channel tone curves (empty = identity)
  final List<Pt> curveR, curveG, curveB;
  // Texture
  final double grain, grainSize; // 0..1, 0..1
  final double vignette; // 0..1
  // Film accidents: a light leak from one edge, dust specks and scratches (placed per photo)
  final double leak, dust; // 0..1

  const FilmLook({
    this.exposure = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.fade = 0,
    this.saturation = 0,
    this.vibrance = 0,
    this.bands = _zeroBands,
    this.temp = 0,
    this.tint = 0,
    this.shadowTint = 0x808080,
    this.shadowAmt = 0,
    this.highlightTint = 0x808080,
    this.highlightAmt = 0,
    this.balance = 0,
    this.mono = false,
    this.mixR = 0.30,
    this.mixG = 0.59,
    this.mixB = 0.11,
    this.curveR = const [],
    this.curveG = const [],
    this.curveB = const [],
    this.grain = 0,
    this.grainSize = 0.3,
    this.vignette = 0,
    this.leak = 0,
    this.dust = 0,
  });

  static const _zeroBands = [Band(), Band(), Band(), Band(), Band(), Band(), Band(), Band()];

  static const identity = FilmLook();

  bool get hasBands => bands.any((b) => !b.isZero);
  bool get hasCurves => curveR.isNotEmpty || curveG.isNotEmpty || curveB.isNotEmpty;

  FilmLook copyWith({
    double? exposure, double? contrast, double? highlights, double? shadows, double? fade,
    double? saturation, double? vibrance, List<Band>? bands, double? temp, double? tint,
    int? shadowTint, double? shadowAmt, int? highlightTint, double? highlightAmt, double? balance,
    bool? mono, double? mixR, double? mixG, double? mixB,
    List<Pt>? curveR, List<Pt>? curveG, List<Pt>? curveB,
    double? grain, double? grainSize, double? vignette, double? leak, double? dust,
  }) =>
      FilmLook(
        exposure: exposure ?? this.exposure, contrast: contrast ?? this.contrast,
        highlights: highlights ?? this.highlights, shadows: shadows ?? this.shadows, fade: fade ?? this.fade,
        saturation: saturation ?? this.saturation, vibrance: vibrance ?? this.vibrance,
        bands: bands ?? this.bands, temp: temp ?? this.temp, tint: tint ?? this.tint,
        shadowTint: shadowTint ?? this.shadowTint, shadowAmt: shadowAmt ?? this.shadowAmt,
        highlightTint: highlightTint ?? this.highlightTint, highlightAmt: highlightAmt ?? this.highlightAmt,
        balance: balance ?? this.balance, mono: mono ?? this.mono,
        mixR: mixR ?? this.mixR, mixG: mixG ?? this.mixG, mixB: mixB ?? this.mixB,
        curveR: curveR ?? this.curveR, curveG: curveG ?? this.curveG, curveB: curveB ?? this.curveB,
        grain: grain ?? this.grain, grainSize: grainSize ?? this.grainSize, vignette: vignette ?? this.vignette,
        leak: leak ?? this.leak, dust: dust ?? this.dust,
      );

  /// Blend of [a] (t = 0) and [b] (t = 1), for mixing two presets.
  static FilmLook lerp(FilmLook a, FilmLook b, double t) {
    double f(double x, double y) => t <= 0 ? x : (t >= 1 ? y : x + (y - x) * t);
    int c(int x, int y) {
      int ch(int sh) => (((x >> sh) & 255) + ((((y >> sh) & 255) - ((x >> sh) & 255)) * t)).round();
      return (ch(16) << 16) | (ch(8) << 8) | ch(0);
    }
    final near = t < 0.5 ? a : b;
    return FilmLook(
      exposure: f(a.exposure, b.exposure), contrast: f(a.contrast, b.contrast),
      highlights: f(a.highlights, b.highlights), shadows: f(a.shadows, b.shadows), fade: f(a.fade, b.fade),
      saturation: f(a.saturation, b.saturation), vibrance: f(a.vibrance, b.vibrance),
      bands: [for (var i = 0; i < 8; i++) Band(f(a.bands[i].hue, b.bands[i].hue), f(a.bands[i].sat, b.bands[i].sat), f(a.bands[i].lum, b.bands[i].lum))],
      temp: f(a.temp, b.temp), tint: f(a.tint, b.tint),
      shadowTint: c(a.shadowTint, b.shadowTint), shadowAmt: f(a.shadowAmt, b.shadowAmt),
      highlightTint: c(a.highlightTint, b.highlightTint), highlightAmt: f(a.highlightAmt, b.highlightAmt),
      balance: f(a.balance, b.balance), mono: near.mono,
      mixR: f(a.mixR, b.mixR), mixG: f(a.mixG, b.mixG), mixB: f(a.mixB, b.mixB),
      curveR: near.curveR, curveG: near.curveG, curveB: near.curveB,
      grain: f(a.grain, b.grain), grainSize: f(a.grainSize, b.grainSize), vignette: f(a.vignette, b.vignette),
      leak: f(a.leak, b.leak), dust: f(a.dust, b.dust),
    );
  }

  FilmLook withBand(int i, Band b) {
    final l = List<Band>.of(bands);
    l[i] = b;
    return copyWith(bands: l);
  }

  Map<String, dynamic> toMap() => {
        'ex': exposure, 'co': contrast, 'hi': highlights, 'sh': shadows, 'fa': fade,
        'sa': saturation, 'vi': vibrance, 'bands': [for (final b in bands) b.toJson()],
        'te': temp, 'ti': tint, 'st': shadowTint, 'sa2': shadowAmt, 'ht': highlightTint, 'ha': highlightAmt,
        'ba': balance, 'mo': mono, 'mx': [mixR, mixG, mixB],
        'cr': [for (final p in curveR) [p.x, p.y]], 'cg': [for (final p in curveG) [p.x, p.y]],
        'cb': [for (final p in curveB) [p.x, p.y]],
        'gr': grain, 'gs': grainSize, 'vg': vignette,
        if (leak != 0) 'lk': leak,
        if (dust != 0) 'du': dust,
      };

  String toJson() => jsonEncode(toMap());

  static double _d(Map<String, dynamic> m, String k, double def) => (m[k] as num?)?.toDouble() ?? def;
  static List<Pt> _pts(dynamic l) =>
      [for (final p in (l as List? ?? const [])) Pt((p[0] as num).toDouble(), (p[1] as num).toDouble())];

  static FilmLook fromMap(Map<String, dynamic> m) {
    final mx = (m['mx'] as List?)?.map((e) => (e as num).toDouble()).toList() ?? const [0.30, 0.59, 0.11];
    final bl = (m['bands'] as List?)?.map((e) => Band.fromJson(e as List)).toList();
    return FilmLook(
      exposure: _d(m, 'ex', 0), contrast: _d(m, 'co', 0), highlights: _d(m, 'hi', 0), shadows: _d(m, 'sh', 0),
      fade: _d(m, 'fa', 0), saturation: _d(m, 'sa', 0), vibrance: _d(m, 'vi', 0),
      bands: bl != null && bl.length == 8 ? bl : _zeroBands,
      temp: _d(m, 'te', 0), tint: _d(m, 'ti', 0),
      shadowTint: (m['st'] as int?) ?? 0x808080, shadowAmt: _d(m, 'sa2', 0),
      highlightTint: (m['ht'] as int?) ?? 0x808080, highlightAmt: _d(m, 'ha', 0), balance: _d(m, 'ba', 0),
      mono: (m['mo'] as bool?) ?? false, mixR: mx[0], mixG: mx[1], mixB: mx[2],
      curveR: _pts(m['cr']), curveG: _pts(m['cg']), curveB: _pts(m['cb']),
      grain: _d(m, 'gr', 0), grainSize: _d(m, 'gs', 0.3), vignette: _d(m, 'vg', 0),
      leak: _d(m, 'lk', 0), dust: _d(m, 'du', 0),
    );
  }

  /// Same look with every value forced into its valid range, for recipes that
  /// come from outside the app (store, imports).
  FilmLook sanitized() {
    double c(double v, double lo, double hi) => v.isNaN ? lo : v.clamp(lo, hi).toDouble();
    Band b(Band x) => Band(c(x.hue, -1, 1), c(x.sat, -1, 1), c(x.lum, -1, 1));
    List<Pt> pts(List<Pt> l) =>
        [for (final p in l.take(16)) Pt(c(p.x, 0, 1), c(p.y, 0, 1))];
    return FilmLook(
      exposure: c(exposure, -1, 1), contrast: c(contrast, -1, 1), highlights: c(highlights, -1, 1),
      shadows: c(shadows, -1, 1), fade: c(fade, 0, 1), saturation: c(saturation, -1, 1), vibrance: c(vibrance, -1, 1),
      bands: [for (final x in bands.take(8)) b(x)], temp: c(temp, -1, 1), tint: c(tint, -1, 1),
      shadowTint: shadowTint & 0xFFFFFF, shadowAmt: c(shadowAmt, 0, 1),
      highlightTint: highlightTint & 0xFFFFFF, highlightAmt: c(highlightAmt, 0, 1), balance: c(balance, -1, 1),
      mono: mono, mixR: c(mixR, -2, 2), mixG: c(mixG, -2, 2), mixB: c(mixB, -2, 2),
      curveR: pts(curveR), curveG: pts(curveG), curveB: pts(curveB),
      grain: c(grain, 0, 1), grainSize: c(grainSize, 0, 1), vignette: c(vignette, 0, 1),
      leak: c(leak, 0, 1), dust: c(dust, 0, 1),
    );
  }

  static FilmLook fromJson(String s) => fromMap(jsonDecode(s) as Map<String, dynamic>);

  @override
  bool operator ==(Object other) => other is FilmLook && other.toJson() == toJson();
  @override
  int get hashCode => toJson().hashCode;
}
