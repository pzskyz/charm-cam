import 'dart:typed_data';
import 'package:charm_cam_app/develop/photo_edit_screen.dart';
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
    final src = img.Image(width: 64, height: 48)..clear(img.ColorRgb8(200, 150, 100));
    final jpg = Uint8List.fromList(img.encodeJpg(src));
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(path: '/fake.jpg', bytes: jpg, presets: PresetStore(LookStore()), saver: saver)));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-film-cyano')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(find.text('This file could not be opened as a photo.'), findsNothing);
    await t.tap(find.byKey(const Key('pe-film-cyano')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await t.pump();
    await t.tap(find.byKey(const Key('export')));
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await t.pump();
    expect(saver.saved.length, 1);
    final out = img.decodeJpg(saver.saved.single)!;
    expect([out.width, out.height], [64, 48]);
    final p = out.getPixel(10, 10);
    expect(p.b, greaterThan(p.r)); // cyanotype was applied
  });
}
