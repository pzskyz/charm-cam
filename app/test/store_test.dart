import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/store/catalog.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Src implements CatalogSource {
  _Src(this.text);
  String? text;
  @override
  Future<String> fetch() async => text ?? (throw 'no network');
}

Map<String, dynamic> entry(String id, {String name = 'X', Map<String, dynamic>? look}) =>
    {'id': id, 'pack': 'P', 'name': name, 'author': 'a', 'desc': 'd', 'tags': ['Colour'], 'look': look ?? const FilmLook(fade: 0.2).toMap()};

String doc(List<Object?> presets, {String fmt = 'charmcam.catalog', int v = 1}) =>
    jsonEncode({'fmt': fmt, 'v': v, 'presets': presets});

void main() {
  test('the shipped catalog/catalog.json is valid', () {
    final c = parseCatalog(File('../catalog/catalog.json').readAsStringSync());
    expect(c.skipped, 0);
    expect(c.entries.length, greaterThanOrEqualTo(8));
    expect(c.entries.map((e) => e.id).toSet().length, c.entries.length);
  });

  test('parse: bad entries are skipped, values clamped, whole-file errors rejected', () {
    final huge = entry('huge', look: {...const FilmLook().toMap(), 'ex': 99, 'co': -40, 'gr': 7});
    final c = parseCatalog(doc([
      entry('ok-1'),
      huge,
      entry('ok-1'), // duplicate id
      entry('Bad Id!'),
      entry('noname', name: ''),
      {'id': 'broken', 'name': 'B', 'look': {'ex': 'oops', 'st': 'red'}},
      'string',
      null,
    ]));
    expect(c.entries.map((e) => e.id), ['ok-1', 'huge']);
    expect(c.skipped, 6);
    final l = c.entries.last.preset.look;
    expect(l.exposure, 1.0);
    expect(l.contrast, -1.0);
    expect(l.grain, 1.0);
    expect(() => parseCatalog('nope'), throwsFormatException);
    expect(() => parseCatalog(doc([], fmt: 'x')), throwsFormatException);
    expect(() => parseCatalog(doc([], v: 2)), throwsFormatException);
  });

  test('repo keeps the last good copy for offline use', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final src = _Src(doc([entry('a')]));
    final repo = CatalogRepo(src, prefs);
    expect((await repo.load()).fromCache, isFalse);
    src.text = null;
    final off = await repo.load();
    expect(off.fromCache, isTrue);
    expect(off.entries.single.id, 'a');
    expect(() => CatalogRepo(_Src(null), null).load(), throwsA(anything));
    src.text = 'garbage'; // server returns junk: still the saved list
    expect((await repo.load()).entries.length, 1);
  });

  testWidgets('store: browse, Get adds a copy to My presets, offline banner', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final src = _Src(doc([entry('one', name: 'Alpha'), entry('two', name: 'Beta')]));
    final looks = LookStore(prefs);
    final store = PresetStore(looks, prefs);
    await t.pumpWidget(CharmCamApp(
      link: MockCameraLink(latency: Duration.zero),
      transferFactory: (l) => TransferController(
          link: l, joiner: NoopWifiJoiner(), saver: _NoSave(), sourceFactory: MockPhotoSource.new),
      looks: looks,
      presets: store,
      catalog: CatalogRepo(src, prefs),
    ));
    await t.tap(find.byKey(const Key('tab-presets')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('open-store')));
    for (var i = 0; i < 30 && find.byKey(const Key('store-tile-one')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('store-tile-one')), findsOneWidget);
    await t.enterText(find.byKey(const Key('store-search')), 'beta');
    await t.pump();
    expect(find.byKey(const Key('store-tile-one')), findsNothing);
    await t.enterText(find.byKey(const Key('store-search')), '');
    await t.pump();
    await t.tap(find.byKey(const Key('store-get-one')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(store.list(filter: 'Mine').single.name, 'Alpha');
    expect(store.isInstalled('one'), isTrue);
    expect(find.byKey(const Key('store-get-one')), findsNothing); // now "Added"
    // the user's copy survives deleting nothing in the store, and a second Get is not offered
    expect(find.byKey(const Key('store-get-two')), findsOneWidget);
    // offline: banner and the saved list
    src.text = null;
    await t.tap(find.byKey(const Key('store-refresh')));
    for (var i = 0; i < 20 && find.byKey(const Key('store-offline')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('store-offline')), findsOneWidget);
  });
}

class _NoSave implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}
