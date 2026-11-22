import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/film_engine.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/look_match.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

PreviewImage load(String name, int w) {
  final d = img.decodeJpg(File('assets/samples/$name.jpg').readAsBytesSync())!;
  final s = img.copyResize(d, width: w).convert(numChannels: 4);
  return PreviewImage(Uint8List.fromList(s.toUint8List()), s.width, s.height);
}

double meanDiff(Uint8List a, Uint8List b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      s += (a[i + c] - b[i + c]).abs();
    }
  }
  return s / (a.length / 4 * 3);
}

void main() {
  test('match recovers a known grade on the same photo and lists its settings', () {
    final src = load('bright_2', 400);
    // a minty, faded, grainy look like the reference the user showed
    const truth = FilmLook(
        temp: -0.2, tint: -0.2, contrast: -0.15, saturation: -0.1, fade: 0.25, shadowTint: 0x2E7A6A, shadowAmt: 0.25,
        highlightTint: 0xCFF5E6, highlightAmt: 0.2, grain: 0.5);
    final refPx = Uint8List.fromList(src.rgba);
    applyFilmLook(refPx, src.width, src.height, truth);
    final ref = PreviewImage(refPx, src.width, src.height);

    final m = matchLook(ref, src);
    final out = Uint8List.fromList(src.rgba);
    applyFilmLook(out, src.width, src.height, m.look.copyWith(grain: 0));
    final truthNoGrain = Uint8List.fromList(src.rgba);
    applyFilmLook(truthNoGrain, src.width, src.height, truth.copyWith(grain: 0));
    final base = meanDiff(src.rgba, truthNoGrain), got = meanDiff(out, truthNoGrain);
    expect(got, lessThan(base * 0.6), reason: 'matched $got vs untouched $base');
    expect(m.look.fade, greaterThan(0.04)); // faded blacks found
    expect(m.look.temp, lessThan(0.0)); // cooler
    expect(m.look.grain, greaterThan(0.1)); // grain found
    expect(m.notes.any((n) => n.startsWith('Fade')), isTrue);
  });

  test('matching a photo against itself changes (almost) nothing', () {
    final src = load('neutral_1', 300);
    final m = matchLook(src, src);
    expect(m.look.fade, lessThan(0.1));
    expect(m.look.grain, 0);
    expect(m.notes.length, lessThan(4));
  });

  test('black & white reference gives a mono look', () {
    final src = load('bright_1', 300);
    final px = Uint8List.fromList(src.rgba);
    applyFilmLook(px, src.width, src.height, const FilmLook(mono: true, contrast: 0.3));
    final m = matchLook(PreviewImage(px, src.width, src.height), src);
    expect(m.look.mono, isTrue);
  });
}
