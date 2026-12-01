import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/develop/export_history.dart';
import 'package:charm_cam_app/develop/photo_edit_screen.dart';
import 'package:charm_cam_app/develop/photo_picker.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Saver implements PhotoSaver {
  final saved = <Uint8List>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved.add(jpeg);
}

void main() {
  testWidgets('develop screen: open photo, pick a film, export a developed JPEG', (t) async {
    final saver = _Saver();
    final dir = Directory.systemTemp.createTempSync('hist');
    addTearDown(() => dir.deleteSync(recursive: true));
    final history = ExportHistory(dir);
    final store = PresetStore(LookStore());
    final src = img.Image(width: 64, height: 48)..clear(img.ColorRgb8(200, 150, 100));
    final jpg = Uint8List.fromList(img.encodeJpg(src));
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(path: '/fake.jpg', bytes: jpg, presets: store, saver: saver, history: history)));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-film-cyano')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(find.text('This file could not be opened as a photo.'), findsNothing);
    await t.tap(find.byKey(const Key('pe-film-cyano')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await t.pump();
    // dragging the picture changes the intensity live
    expect(store.strengthOf('cyano'), 1.0);
    await t.drag(find.byKey(const Key('pe-image')), const Offset(-200, 0));
    await t.pump();
    expect(find.byKey(const Key('pe-strength-label')), findsOneWidget);
    expect(find.textContaining('Intensity 1'), findsNothing); // no longer 100%
    final k = store.strengthOf('cyano');
    expect(k, lessThan(1.0));
    await t.tap(find.byKey(const Key('export')));
    for (var i = 0; i < 50 && history.entries.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(saver.saved.length, 1);
    expect(history.entries.single.preset, 'Cyanotype');
    expect(history.entries.single.strength, closeTo(k, 1e-9));
    expect(File(history.photoPath(history.entries.single)).existsSync(), isTrue);
    expect(File(history.thumbPath(history.entries.single)).existsSync(), isTrue);
    expect(ExportHistory(dir, null).entries, isEmpty); // not persisted without prefs
    final out = img.decodeJpg(saver.saved.single)!;
    expect([out.width, out.height], [64, 48]);
    final p = out.getPixel(10, 10);
    expect(p.b, greaterThan(p.r - 40)); // cyanotype shifts toward blue, softened by intensity
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('match the vibe of a reference photo, then save it as a preset', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('ref');
    addTearDown(() => dir.deleteSync(recursive: true));
    // reference: a faded, minty version of a gradient photo
    final ref = img.Image(width: 120, height: 90);
    for (var y = 0; y < 90; y++) {
      for (var x = 0; x < 120; x++) {
        final v = 70 + (x * 110 ~/ 120);
        ref.setPixelRgb(x, y, v ~/ 2 + 90, v ~/ 2 + 125, v ~/ 2 + 110);
      }
    }
    final refFile = File('${dir.path}/ref.jpg')..writeAsBytesSync(img.encodeJpg(ref));
    final src = img.Image(width: 64, height: 48);
    for (var y = 0; y < 48; y++) {
      for (var x = 0; x < 64; x++) {
        src.setPixelRgb(x, y, 30 + x * 3, 40 + x * 2 + y, 60 + x);
      }
    }
    final store = PresetStore(LookStore());
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(
            path: '/fake.jpg', bytes: Uint8List.fromList(img.encodeJpg(src)), presets: store, saver: _Saver(), picker: _FixedPicker(refFile.path))));
    for (var i = 0; i < 50 && find.byKey(const Key('match-ref')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    await t.tap(find.byKey(const Key('match-ref')));
    for (var i = 0; i < 50 && find.byKey(const Key('match-notes')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(find.byKey(const Key('match-notes')), findsOneWidget);
    expect(find.textContaining('Suggested settings'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('save-new-preset')), 400,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await t.tap(find.byKey(const Key('save-new-preset')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(find.byKey(const Key('name-field')), 'Summer mint');
    await t.tap(find.byKey(const Key('name-ok')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final mine = store.list(filter: 'Mine');
    expect(mine.single.name, 'Summer mint');
    expect(mine.single.look.hasCurves || mine.single.look != const FilmLook(), isTrue);
  });
}

class _FixedPicker implements PhotoPicker {
  _FixedPicker(this.path);
  final String path;
  @override
  Future<String?> pick() async => path;
}
