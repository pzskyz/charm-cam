import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/develop/export_history.dart';
import 'package:charm_cam_app/develop/photo_edit_screen.dart';
import 'package:charm_cam_app/look/geometry.dart';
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

/// 40x20: left half red, right half blue; a green dot in the top-left corner.
img.Image sample() {
  final i = img.Image(width: 40, height: 20);
  for (var y = 0; y < 20; y++) {
    for (var x = 0; x < 40; x++) {
      i.setPixelRgb(x, y, x < 20 ? 255 : 0, 0, x < 20 ? 0 : 255);
    }
  }
  i.setPixelRgb(1, 1, 0, 255, 0);
  return i;
}

void main() {
  test('rotate clockwise moves the top-left corner to the top-right', () {
    final o = const Geometry().rotateCw().apply(sample());
    expect([o.width, o.height], [20, 40]);
    expect(o.getPixel(18, 1).g, 255); // was (1,1)
  });

  test('four turns and double mirror are the identity', () {
    var g = const Geometry();
    for (var i = 0; i < 4; i++) {
      g = g.rotateCw();
    }
    expect(g, Geometry.identity);
    expect(const Geometry().mirrored().mirrored(), Geometry.identity);
    expect(const Geometry().rotateCw().rotateCcw(), Geometry.identity);
  });

  test('mirror swaps left and right', () {
    final o = const Geometry().mirrored().apply(sample());
    expect(o.getPixel(2, 10).b, 255);
    expect(o.getPixel(38, 10).r, 255);
  });

  test('crop follows rotation and mirror (composed in any order)', () {
    // keep the left (red) half, then rotate and mirror: red must stay the picture's content
    final orders = <Geometry Function(Geometry)>[
      (g) => g.rotateCw().mirrored(),
      (g) => g.mirrored().rotateCcw(),
      (g) => g.rotateCw().rotateCw().mirrored().rotateCcw(),
    ];
    for (final f in orders) {
      final g = f(const Geometry().withCrop(const Rect.fromLTRB(0, 0, 0.5, 1)));
      final o = g.apply(sample());
      final px = [for (var y = 0; y < o.height; y += 3) for (var x = 0; x < o.width; x += 3) o.getPixel(x, y)];
      final reds = px.where((p) => p.r > 200 && p.b < 60).length;
      final blues = px.where((p) => p.b > 200 && p.r < 60).length;
      expect(blues, 0, reason: '$g');
      expect(reds, greaterThan(px.length ~/ 2), reason: '$g');
    }
  });

  test('crop size', () {
    final o = const Geometry().withCrop(const Rect.fromLTRB(0.25, 0, 0.75, 0.5)).apply(sample());
    expect([o.width, o.height], [20, 10]);
    expect(const Geometry().cropReset().isIdentity, isTrue);
  });

  testWidgets('develop screen: rotate, crop with an aspect, export keeps the geometry', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final saver = _Saver();
    final dir = Directory.systemTemp.createTempSync('geo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final big = img.Image(width: 160, height: 80)..clear(img.ColorRgb8(200, 150, 100));
    final jpg = Uint8List.fromList(img.encodeJpg(big));
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(
            path: '/fake.jpg', bytes: jpg, presets: PresetStore(LookStore()), saver: saver, history: ExportHistory(dir))));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-rot-r')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(find.byKey(const Key('pe-geo-reset')), findsNothing);
    await t.tap(find.byKey(const Key('pe-rot-r')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    expect(find.byKey(const Key('pe-geo-reset')), findsOneWidget);

    await t.tap(find.byKey(const Key('pe-crop')));
    for (var i = 0; i < 30 && find.byKey(const Key('crop-area')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byKey(const Key('crop-1:1')));
    await t.pump();
    // drag the area: the square crop moves, shape stays
    await t.drag(find.byKey(const Key('crop-area')), const Offset(0, 40));
    await t.pump();
    await t.tap(find.byKey(const Key('crop-done')));
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();

    await t.tap(find.byKey(const Key('export')));
    for (var i = 0; i < 50 && saver.saved.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    final out = img.decodeJpg(saver.saved.single)!;
    // 160x80 rotated = 80x160, square crop = 80x80
    expect([out.width, out.height], [80, 80]);
  });

  testWidgets('zoom viewer opens and double-tap zooms', (t) async {
    final big = img.Image(width: 64, height: 48)..clear(img.ColorRgb8(10, 120, 200));
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(
            path: '/fake.jpg', bytes: Uint8List.fromList(img.encodeJpg(big)), presets: PresetStore(LookStore()), saver: _Saver())));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-zoom')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    await t.tap(find.byKey(const Key('pe-zoom')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('zoom-viewer')), findsOneWidget);
    for (var i = 0; i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    final area = find.byKey(const Key('zoom-area'));
    final c = t.getCenter(area);
    final g1 = await t.startGesture(c);
    await g1.up();
    await t.pump(const Duration(milliseconds: 50));
    final g2 = await t.startGesture(c);
    await g2.up();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final viewer = t.widget<InteractiveViewer>(find.byKey(const Key('zoom-viewer')));
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), closeTo(3, 0.01));
  });
}
