import 'dart:convert';
import 'dart:io';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/presets/preset.dart';
import 'package:flutter_test/flutter_test.dart';

// Regenerates ../catalog/catalog.json: `CATALOG_OUT=../catalog/catalog.json flutter test test/gen_catalog_test.dart`
// (the catalog itself is plain JSON and can also be edited by hand).

const _z = Band();
List<Band> _b(Map<int, Band> m) => [for (var i = 0; i < 8; i++) m[i] ?? _z];

Map<String, dynamic> _e(String id, String pack, String name, String desc, Set<String> tags, FilmLook look) => {
      'id': id,
      'pack': pack,
      'name': name,
      'author': 'Charm-Cam',
      'desc': desc,
      'tags': tags.toList()..sort(),
      'look': look.toMap(),
    };

void main() {
  test('generate catalog', () {
    final out = Platform.environment['CATALOG_OUT'];
    if (out == null) return;
    final entries = [
      _e('summer-mint', 'Vietnam', 'Summer Mint', 'Mint sky, warm tiled roofs, matte', {'Colour', 'Soft'},
          FilmLook(temp: -0.15, tint: -0.22, contrast: -0.05, saturation: -0.1, fade: 0.22, exposure: 0.05,
              bands: _b({1: const Band(0, 0.15), 0: const Band(0, 0.1), 4: const Band(0.1, 0.1)}),
              shadowTint: 0x2E8A78, shadowAmt: 0.22, highlightTint: 0xD2F5E4, highlightAmt: 0.22, grain: 0.3, vignette: 0.08)),
      _e('old-quarter-night', 'Vietnam', 'Old Quarter Night', 'Neon, wet streets, teal and amber', {'Colour', 'Night'},
          const FilmLook(exposure: -0.1, contrast: 0.28, temp: -0.12, tint: 0.08, shadowTint: 0x0C2A4A, shadowAmt: 0.34,
              highlightTint: 0xFFA050, highlightAmt: 0.26, grain: 0.5, vignette: 0.3)),
      _e('cyclo-gold', 'Vietnam', 'Cyclo Gold', 'Late afternoon, honey light', {'Colour', 'Warm'},
          const FilmLook(temp: 0.34, tint: 0.05, contrast: 0.1, saturation: 0.06, fade: 0.1, highlightTint: 0xFFC060, highlightAmt: 0.3,
              shadowTint: 0x5A3418, shadowAmt: 0.14, grain: 0.3, vignette: 0.16)),
      _e('lotus-pond', 'Vietnam', 'Lotus Pond', 'Fresh greens with a pink lift', {'Colour', 'Soft'},
          FilmLook(temp: 0.04, tint: 0.06, vibrance: 0.2, contrast: -0.05, fade: 0.1, exposure: 0.06,
              bands: _b({3: const Band(-0.1, 0.15, 0.08), 7: const Band(0, 0.2)}), highlightTint: 0xFFD8E4, highlightAmt: 0.2, grain: 0.2)),
      _e('rainy-cafe', 'Moods', 'Rainy Cafe', 'Cool, quiet, low contrast', {'Colour', 'Moody'},
          const FilmLook(temp: -0.18, contrast: -0.1, saturation: -0.3, fade: 0.2, exposure: -0.05,
              shadowTint: 0x2A3A4A, shadowAmt: 0.2, highlightTint: 0xE0ECF4, highlightAmt: 0.14, grain: 0.35, vignette: 0.22)),
      _e('paper-print', 'Moods', 'Paper Print', 'Warm black and white like an old print', {'B&W', 'Vintage'},
          const FilmLook(mono: true, contrast: 0.12, fade: 0.2, shadowTint: 0x3A2A1C, shadowAmt: 0.4, highlightTint: 0xF2E2C4, highlightAmt: 0.4,
              grain: 0.4, vignette: 0.2)),
      _e('pastel-street', 'Moods', 'Pastel Street', 'Light, airy pastels', {'Colour', 'Soft'},
          const FilmLook(exposure: 0.12, contrast: -0.15, saturation: -0.05, vibrance: 0.2, fade: 0.14, temp: 0.04, tint: 0.1,
              highlightTint: 0xFFE4F0, highlightAmt: 0.18, shadowTint: 0x7A8AB0, shadowAmt: 0.1)),
      _e('ember', 'Moods', 'Ember', 'Deep warm shadows, glowing highlights', {'Colour', 'Warm'},
          const FilmLook(exposure: -0.08, contrast: 0.22, temp: 0.3, tint: 0.1, saturation: 0.05, shadowTint: 0x4A1A10, shadowAmt: 0.26,
              highlightTint: 0xFFA860, highlightAmt: 0.28, grain: 0.34, vignette: 0.28)),
    ];
    final doc = {'fmt': 'charmcam.catalog', 'v': 1, 'updated': DateTime.now().toIso8601String().substring(0, 10), 'presets': entries};
    File(out).writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(doc)}\n');
    expect(entries.length, 8);
    expect(Preset.format, 'charmcam.preset');
  });
}
