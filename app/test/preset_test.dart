import 'dart:typed_data';
import 'package:charm_cam_app/look/film_engine.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/presets/preset.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  packTests();
  backupTests();
  test('library is large, ids unique, every look valid', () async {
    final s = PresetStore(LookStore());
    final all = s.all;
    expect(all.length, greaterThanOrEqualTo(60));
    expect(all.map((p) => p.id).toSet().length, all.length);
    for (final p in all) {
      expect(FilmLook.fromJson(p.look.toJson()), p.look, reason: p.id);
      expect(p.tags, isNotEmpty, reason: p.id);
    }
    for (final f in presetFilters.where((f) => f != 'Favourites' && f != 'Mine')) {
      expect(s.list(filter: f), isNotEmpty, reason: f);
    }
  });

  test('strength blends with the original photo', () {
    final src = Uint8List.fromList(List.generate(16 * 4, (i) => i % 4 == 3 ? 255 : 100 + (i % 7) * 20));
    final look = const FilmLook(mono: true, contrast: 0.5);
    Uint8List run(double k) {
      final px = Uint8List.fromList(src);
      applyFilmLook(px, 4, 4, look, strength: k);
      return px;
    }
    expect(run(0), src);
    final full = run(1), half = run(0.5);
    for (var i = 0; i < src.length; i += 4) {
      for (var c = 0; c < 3; c++) {
        final want = (src[i + c] + (full[i + c] - src[i + c]) * 0.5).round();
        expect((half[i + c] - want).abs(), lessThanOrEqualTo(1));
      }
    }
  });

  test('custom preset is added, never overwrites; persists; import/export', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final looks = LookStore(prefs);
    final s = PresetStore(looks, prefs);
    final base = s.byId('kodak')!;
    final mine = await s.create(name: 'Kodak, my way', look: base.look.copyWith(grain: 0.9), tags: base.tags);
    expect(s.byId('kodak')!.look, base.look); // the built-in is untouched
    expect(s.list(filter: 'Mine').single.id, mine.id);

    final again = PresetStore(looks, prefs); // app restart
    expect(again.byId(mine.id)!.name, 'Kodak, my way');
    expect(again.byId(mine.id)!.look.grain, 0.9);

    final shared = Preset.fromJson(mine.toJson(), newId: 'x');
    expect(shared.look, mine.look);
    expect(() => Preset.fromJson('{"a":1}', newId: 'x'), throwsFormatException);
    expect(() => Preset.fromJson('nope', newId: 'x'), throwsFormatException);
    final imported = await again.importJson(mine.toJson());
    expect(imported.id, isNot(mine.id));
    await again.delete(imported.id);
    expect(again.byId(imported.id), isNull);
  });

  test('usage and favourites drive the priority order', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = PresetStore(LookStore(prefs), prefs);
    final before = s.list().map((p) => p.id).toList();
    expect(before.first, 'natural'); // library order when nothing was used
    await s.recordUse('lib:kodachrome', strength: 0.6);
    await s.recordUse('lib:kodachrome');
    await s.recordUse('velvia');
    expect(s.list().first.id, 'lib:kodachrome');
    expect(s.list().elementAt(1).id, 'velvia');
    await s.toggleFav('hp5');
    expect(s.list().first.id, 'hp5'); // favourites outrank usage
    expect(s.list(filter: 'Favourites').single.id, 'hp5');
    expect(s.list(sort: PresetSort.name).first.name.toLowerCase().compareTo('b'), lessThan(0));
    await s.setStrength('hp5', 0.35);
    final again = PresetStore(LookStore(prefs), prefs);
    expect(again.strengthOf('hp5'), closeTo(0.35, 1e-9));
    expect(again.stat('lib:kodachrome').uses, 2);
    expect(s.list(query: 'teal').isNotEmpty, isTrue);
  });
}

void packTests() {
  test('Li and Ka packs: 21 + 28 fixed presets with the agreed names, all distinct', () {
    final s = PresetStore(LookStore());
    final li = s.list(filter: 'Li'), ka = s.list(filter: 'Ka');
    expect(li.length, 21);
    expect(ka.length, 28);
    expect(li.map((p) => p.name).toSet(), {for (var i = 1; i <= 21; i++) 'Li${i.toString().padLeft(2, '0')}'});
    expect(ka.map((p) => p.name).toSet(), {for (var i = 1; i <= 27; i++) 'Ka${i.toString().padLeft(2, '0')}', 'Ka200'});
    final all = [...li, ...ka];
    expect(all.every((p) => p.builtin), isTrue);
    final looks = all.map((p) => p.look).toSet();
    expect(looks.length, all.length); // no two identical recipes
    for (final p in all) {
      expect(p.look, isNot(FilmLook.identity), reason: p.name);
    }
  });

  test('lerp: endpoints are the inputs, middle is between', () {
    const a = FilmLook(contrast: -0.2, shadowTint: 0x000000, shadowAmt: 0.0, grain: 0.0);
    const b = FilmLook(contrast: 0.4, shadowTint: 0xFF8040, shadowAmt: 0.6, grain: 0.8, mono: true);
    expect(FilmLook.lerp(a, b, 0).contrast, a.contrast);
    expect(FilmLook.lerp(a, b, 1).contrast, b.contrast);
    final m = FilmLook.lerp(a, b, 0.5);
    expect(m.contrast, closeTo(0.1, 1e-9));
    expect(m.grain, closeTo(0.4, 1e-9));
    expect(m.shadowTint, 0x804020);
    expect(m.mono, isTrue);
  });
}

void backupTests() {
  test('backup restores own presets, favourites and intensities, never overwrites', () async {
    SharedPreferences.setMockInitialValues({});
    final a = PresetStore(LookStore(await SharedPreferences.getInstance()), await SharedPreferences.getInstance());
    final mine = await a.create(name: 'Summer mint', look: const FilmLook(fade: 0.3, temp: -0.2), tags: {'Creative'});
    await a.setStrength(mine.id, 0.6);
    await a.recordUse('ka200');
    await a.toggleFav('li02');
    final backup = a.exportAll();

    SharedPreferences.setMockInitialValues({}); // a fresh phone
    final prefs = await SharedPreferences.getInstance();
    final b = PresetStore(LookStore(prefs), prefs);
    expect(await b.importAll(backup), 1);
    final got = b.list(filter: 'Mine').single;
    expect(got.name, 'Summer mint');
    expect(got.look.fade, 0.3);
    expect(b.strengthOf(got.id), closeTo(0.6, 1e-9));
    expect(b.isFav('li02'), isTrue);
    expect(b.stat('ka200').uses, 1);
    expect(await b.importAll(backup), 1); // importing twice adds a copy, nothing is lost
    expect(b.list(filter: 'Mine').length, 2);
    expect(() => b.importAll('{"fmt":"x"}'), throwsFormatException);
    expect(() => b.importAll('nope'), throwsFormatException);
  });
}
