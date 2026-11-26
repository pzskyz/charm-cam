import 'dart:typed_data';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/film_engine.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _grey(int w, int h, [int v = 100]) => Uint8List.fromList([for (var i = 0; i < w * h; i++) ...[v, v, v, 255]]);

void main() {
  test('leak and dust round-trip, clamp, blend; old recipes read as none', () {
    const l = FilmLook(leak: 0.4, dust: 0.3);
    expect(FilmLook.fromJson(l.toJson()), l);
    expect(FilmLook.fromJson('{"ex":0.1}').leak, 0);
    expect(const FilmLook(leak: 3, dust: -1).sanitized().leak, 1);
    expect(FilmLook.lerp(const FilmLook(), l, 0.5).leak, closeTo(0.2, 1e-9));
    expect(const FilmLook().toMap().containsKey('lk'), isFalse);   // stored only when used
  });

  test('a leak warms one edge, not the centre; another seed puts it elsewhere', () {
    const w = 120, h = 90;
    List<int> edges(int seed) {
      final px = _grey(w, h);
      applyFilmLook(px, w, h, const FilmLook(leak: 1), accidentSeed: seed);
      int at(int x, int y) => px[(y * w + x) * 4];
      final e = [at(1, h ~/ 2), at(w - 2, h ~/ 2), at(w ~/ 2, 1), at(w ~/ 2, h - 2)];
      expect(at(w ~/ 2, h ~/ 2), lessThan(e.reduce((x, y) => x > y ? x : y) - 20));   // brightest at an edge
      return e;
    }
    final a = edges(1), b = edges(2);
    expect(a.reduce((x, y) => x > y ? x : y), greaterThan(140));   // some edge is lit up, red first
    expect(a, isNot(equals(b)));
  });

  test('dust is deterministic per seed and adds specks', () {
    const w = 300, h = 200;
    final p1 = _grey(w, h), p2 = _grey(w, h), p3 = _grey(w, h);
    applyDust(p1, w, h, 1, 5);
    applyDust(p2, w, h, 1, 5);
    applyDust(p3, w, h, 1, 6);
    expect(p1, p2);
    expect(p1, isNot(equals(p3)));
    var changed = 0;
    for (var i = 0; i < p1.length; i += 4) {
      if (p1[i] != 100) changed++;
    }
    expect(changed, greaterThan(50));
  });

  test('photo seed: same bytes same seed, different photos differ', () {
    final a = Uint8List.fromList(List.generate(5000, (i) => i * 7 & 255));
    final b = Uint8List.fromList(List.generate(5000, (i) => i * 11 & 255));
    expect(photoSeed(a), photoSeed(Uint8List.fromList(a)));
    expect(photoSeed(a), isNot(photoSeed(b)));
  });
}
