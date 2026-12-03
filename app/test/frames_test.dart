import 'dart:typed_data';
import 'package:charm_cam_app/develop/photo_edit_screen.dart';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/frame_text.dart';
import 'package:charm_cam_app/look/frames.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/transfer/download_log.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class _Saver implements PhotoSaver {
  final saved = <Uint8List>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved.add(jpeg);
}

/// 400 x 300, mid grey with a darker left half.
img.Image _photo({int w = 400, int h = 300}) {
  final i = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = x < w ~/ 2 ? 70 : 140;
      i.setPixelRgb(x, y, v, v, v);
    }
  }
  return i;
}

double _lum(img.Image im, int x, int y) => im.getPixel(x, y).luminance.toDouble();

void main() {
  const spec = FrameSpec(FrameKind.strip, film: 'Portra', number: 12, seed: 3);

  test('35mm strip: rebates above and below, holes let light through, portrait runs sideways', () {
    final out = applyFrame(_photo(), spec);
    expect(out.width, greaterThan(400));
    expect(out.height, closeTo(300 * 35 / 24, 4)); // 24 mm picture on 35 mm film
    // film base is dark, a sprocket hole is light, somewhere along the top rebate
    final row = (300 / 24 * 2.9).round();
    final lums = [for (var x = 0; x < out.width; x++) _lum(out, x, row)];
    expect(lums.reduce((a, b) => a < b ? a : b), lessThan(40));
    expect(lums.reduce((a, b) => a > b ? a : b), greaterThan(200));
    final p = applyFrame(_photo(w: 300, h: 400), spec);
    expect(p.width, closeTo(300 * 35 / 24, 4));
    expect(p.height, greaterThan(400));
  });

  test('instant cards crop to their window and leave a thick bottom', () {
    final sq = applyFrame(_photo(), const FrameSpec(FrameKind.instantSquare, caption: 'Đà Lạt'));
    expect(sq.width / sq.height, closeTo(72 / 86, 0.01));
    expect(_lum(sq, sq.width ~/ 2, sq.height - 3), greaterThan(220)); // card
    final mini = applyFrame(_photo(), const FrameSpec(FrameKind.instantMini));
    expect(mini.width / mini.height, closeTo(54 / 86, 0.01));
    final wide = applyFrame(_photo(), const FrameSpec(FrameKind.instantWide));
    expect(wide.width / wide.height, closeTo(108 / 86, 0.01));
  });

  test('light-struck keeps the size and only brightens; seeded per photo', () {
    final src = _photo();
    final a = applyFrame(src, const FrameSpec(FrameKind.burnt, seed: 5));
    expect([a.width, a.height], [400, 300]);
    var brighter = 0;
    for (var y = 0; y < 300; y += 10) {
      for (var x = 0; x < 400; x += 10) {
        final d = _lum(a, x, y) - _lum(src, x, y);
        expect(d, greaterThanOrEqualTo(-2));
        if (d > 30) brighter++;
      }
    }
    expect(brighter, greaterThan(50));
    final again = applyFrame(src, const FrameSpec(FrameKind.burnt, seed: 5));
    expect(again.toUint8List(), a.toUint8List());
  });

  test('darkroom print: black rough border on white paper; slide mount is square', () {
    final d = applyFrame(_photo(), const FrameSpec(FrameKind.darkroom));
    expect(d.width, greaterThan(400));
    expect(_lum(d, 2, 2), greaterThan(220)); // paper
    final m = (300 * 0.08).round(), b = (300 * 0.04).round();
    expect(_lum(d, d.width ~/ 2 + 37, m + b ~/ 2), lessThan(30)); // the black border
    final s = applyFrame(_photo(), const FrameSpec(FrameKind.slide, film: 'Velvia', number: 4));
    expect(s.width, s.height);
    expect(s.width, (400 * 50 / 36).round());
  });

  test('preference: off, match the film, or always one; stored', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final p = FramePref(prefs);
    expect(p.specFor('polaroid'), isNull);
    p.mode = 'film';
    expect(p.kindFor('polaroid'), FrameKind.instantSquare);
    expect(p.kindFor('trix'), FrameKind.darkroom);
    expect(p.kindFor('velvia'), FrameKind.slide);
    expect(p.kindFor(null), FrameKind.strip);
    expect(p.specFor('portra', number: 3)!.film, 'Portra');
    p.mode = 'burnt';
    expect(FramePref(prefs).kindFor('polaroid'), FrameKind.burnt);
    expect(frameNumberOf('digital_27.jpg'), 27);
    expect(asciiText('Đà Lạt ✓'), 'Da Lat ');
  });

  test('develop: the frame goes around the picture, after the date stamp', () {
    final jpg = Uint8List.fromList(img.encodeJpg(_photo()));
    final out = img.decodeJpg(developJpegSync(jpg, null, frame: const FrameSpec(FrameKind.instantSquare))!)!;
    expect(out.width / out.height, closeTo(72 / 86, 0.01));
    expect(developJpegSync(jpg, null, frame: const FrameSpec(FrameKind.none)), isNull);
  });

  test('auto-sync prints the film frame into each saved photo', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero);
    final saver = _Saver();
    final frame = FramePref(prefs)..mode = 'slide';
    final sync = SyncController(link: link, saver: saver, log: DownloadLog(prefs), prefs: prefs, retryDelay: Duration.zero, frame: frame)
      ..start();
    await link.connect();
    await link.command('mode:digital');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await link.command('cap');
    for (var i = 0; i < 50 && saver.saved.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final out = img.decodeJpg(saver.saved.single)!;
    expect(out.width, out.height); // slide mount
    sync.dispose();
    link.disconnect();
  });

  testWidgets('photo editor: pick a frame, see it, export with it', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final saver = _Saver();
    final jpg = Uint8List.fromList(img.encodeJpg(_photo(w: 160, h: 120)));
    await t.pumpWidget(MaterialApp(
        home: PhotoEditScreen(path: '/x/digital_7.jpg', bytes: jpg, presets: PresetStore(LookStore()), saver: saver)));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-frame-instantWide')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    await t.tap(find.byKey(const Key('pe-frame-instantWide')));
    await t.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 50 && find.byKey(const Key('pe-frame-preview')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const Key('pe-frame-preview')), findsOneWidget);
    await t.tap(find.byKey(const Key('export')));
    for (var i = 0; i < 50 && saver.saved.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    final out = img.decodeJpg(saver.saved.single)!;
    expect(out.width / out.height, closeTo(108 / 86, 0.02));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a Vietnamese caption is drawn by Flutter and printed on the instant card', (t) async {
    await t.runAsync(() async {
      const plain = FrameSpec(FrameKind.instantSquare, caption: 'Hanoi');
      expect(identical(await withRenderedCaption(plain), plain), isTrue); // ASCII: bitmap font
      final f = await withRenderedCaption(const FrameSpec(FrameKind.instantSquare, caption: 'Đà Lạt mùa đông'));
      final m = f.captionMask!;
      expect(m.alpha.any((a) => a > 200), isTrue);
      final card = applyFrame(_photo(), f);
      // ink in the thick bottom border
      var ink = 0;
      for (var y = card.height - (card.height * 0.2).round(); y < card.height; y++) {
        for (var x = 0; x < card.width; x++) {
          if (_lum(card, x, y) < 150) ink++;
        }
      }
      expect(ink, greaterThan(50));
    });
  });
}
