import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/develop/double_exposure_screen.dart';
import 'package:charm_cam_app/develop/photo_picker.dart';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/double_exposure.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/store/roll_journal.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class _Saver implements PhotoSaver {
  final saved = <String, Uint8List>{};
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved[name] = jpeg;
}

Uint8List _jpg(int r, int g, int b, {int w = 40, int h = 30}) =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)..clear(img.ColorRgb8(r, g, b)), quality: 100));

/// Real JPEGs for the transfer test (the stock mock source sends 4 marker bytes).
class _JpegSource extends MockPhotoSource {
  @override
  Future<Uint8List> fetch(PhotoRef p) async => _jpg(100, 120, 140);
}

class _Picker implements PhotoPicker {
  _Picker(this.paths);
  final List<String> paths;
  @override
  Future<String?> pick() async => paths.isEmpty ? null : paths.removeAt(0);
}

void main() {
  test('status: battery, roll count; older firmware has neither', () {
    final s = CamStatus.parse('{"v":3,"film":"kodak","mode":"analog","bat":76,"bmv":3920,"rn":2}'.codeUnits)!;
    expect((s.battery, s.batteryMv, s.rollCount), (76, 3920, 2));
    expect(batteryLine(s), 'Battery 76 % · 3.92 V');
    expect(CamStatus.parse(s.toJson().codeUnits)!.rollCount, 2);
    final old = CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!;
    expect((old.battery, old.rollCount, batteryLine(old)), (-1, null, ''));
  });

  test('low battery: the hotspot is refused with a clear reason', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    link.debugSetStatus(link.status.copyWith(battery: 8));
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new);
    await c.start();
    expect(c.error, contains('Battery too low'));
    expect(link.status.wifi, isFalse);
    link.debugSetStatus(link.status.copyWith(battery: 40));
    await c.start();
    expect(c.phase, TransferPhase.ready);
  });

  test('journal: notes and lab time persist; folder names match the camera', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(RollJournal.dirFor(3, 'kodak'), 'r03_kodak');
    expect(RollJournal.dirFor(12, 'velvia'), 'r12_velvia');
    final j = RollJournal(prefs);
    await j.setNote('r03_kodak', '  Đà Lạt, Tết  ');
    await j.setLab(60);
    final t0 = DateTime(2026, 11, 26, 10);
    await j.markDeveloped('r03_kodak', t0);
    final j2 = RollJournal(prefs);
    expect(j2.note('r03_kodak'), 'Đà Lạt, Tết');
    expect(j2.readyAt('r03_kodak', now: t0.add(const Duration(minutes: 30))), t0.add(const Duration(hours: 1)));
    expect(j2.inLab('r03_kodak', now: t0.add(const Duration(minutes: 61))), isFalse);
    expect(j2.inLab('r01_ilford', now: t0), isFalse);   // never seen developed: ready
    await j2.setNote('r03_kodak', '');
    expect(j2.note('r03_kodak'), '');
  });

  test('journal sees a roll being developed on the camera', () async {
    SharedPreferences.setMockInitialValues({});
    final j = RollJournal(await SharedPreferences.getInstance());
    await j.setLab(24 * 60);
    final link = MockCameraLink(latency: Duration.zero);
    j.attach(link);
    await link.connect();
    await link.command('film:kodak');
    await link.command('cap');
    await link.command('dev');
    expect(j.inLab('r01_kodak'), isTrue);
    expect(j.inLab('r02_kodak'), isFalse);
  });

  test('note goes into the EXIF description, picture untouched', () {
    final src = _jpg(10, 200, 30);
    final out = withDescription(src, 'Đà Lạt 2027')!;
    final e = img.decodeJpgExif(out)!;
    expect(utf8.decode(e.imageIfd[0x010E]!.toString().codeUnits), 'Đà Lạt 2027');
    expect(img.decodeJpg(out)!.getPixel(3, 3).g, img.decodeJpg(src)!.getPixel(3, 3).g);
    expect(() => withDescription(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]), 'x'), returnsNormally);
  });

  test('transfer: roll photos get the roll note', () async {
    SharedPreferences.setMockInitialValues({});
    final j = RollJournal(await SharedPreferences.getInstance());
    await j.setNote('r02_ilford', 'Hội An');
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final saver = _Saver();
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: saver, sourceFactory: _JpegSource.new, journal: j);
    await c.start();
    await c.download(c.rolls);
    final ilford = img.decodeJpgExif(saver.saved['r02_ilford_ilford_1']!)!;
    expect(utf8.decode(ilford.imageIfd[0x010E]!.toString().codeUnits), 'Hội An');
    expect(img.decodeJpgExif(saver.saved['r01_kodak_kodak_1']!)?.imageIfd[0x010E], isNull);
  });

  test('double exposure: screen adds light, lighten keeps the brighter, the second is fitted', () {
    final dark = _jpg(40, 40, 40), mid = _jpg(128, 0, 200, w: 80, h: 40);
    final s = img.decodeJpg(blendExposures(dark, mid, ExposureBlend.screen, 1)!)!;
    expect((s.width, s.height), (40, 30));
    final p = s.getPixel(20, 15);
    expect(p.r, closeTo(255 - (215 * 127 / 255), 6));   // 1-(1-a)(1-b)
    expect(p.b, greaterThan(200));
    final l = img.decodeJpg(blendExposures(dark, mid, ExposureBlend.lighten, 1)!)!.getPixel(20, 15);
    expect(l.r, closeTo(128, 6));
    expect(l.g, closeTo(40, 6));
    final half = img.decodeJpg(blendExposures(dark, mid, ExposureBlend.average, 0.5)!)!.getPixel(20, 15);
    expect(half.r, closeTo(84, 6));
    expect(blendExposures(dark, Uint8List(4), ExposureBlend.screen, 1), isNull);
    final small = img.decodeJpg(blendExposures(_jpg(1, 2, 3, w: 400, h: 300), mid, ExposureBlend.screen, 1, maxSide: 100)!)!;
    expect((small.width, small.height), (100, 75));
  });

  testWidgets('double exposure screen: pick two, preview, save', (t) async {
    final dir = Directory.systemTemp.createTempSync('dx');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = File('${dir.path}/a.jpg')..writeAsBytesSync(_jpg(40, 40, 40));
    final b = File('${dir.path}/b.jpg')..writeAsBytesSync(_jpg(200, 10, 10));
    final saver = _Saver();
    await t.pumpWidget(MaterialApp(
        home: DoubleExposureScreen(
      picker: _Picker([a.path, b.path]),
      saver: saver,
      blend: (x, y, m, mix, {int? maxSide}) async => blendExposures(x, y, m, mix, maxSide: maxSide),
    )));
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('dx-first')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const Key('dx-second')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pump();
    expect(find.byKey(const Key('dx-preview')), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('dx-save')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pump();
    expect(saver.saved.keys.single, startsWith('double_'));
  });

  testWidgets('camera tab (analog): battery line, roll note, lab time', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final j = RollJournal(await SharedPreferences.getInstance());
    final link = MockCameraLink(latency: Duration.zero);
    j.attach(link);
    await t.pumpWidget(CharmCamApp(
      link: link,
      journal: j,
      transferFactory: (l) => TransferController(link: l, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new),
    ));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    link.command('film:kodak');
    await t.pumpAndSettle();
    expect(find.textContaining('Battery 76 %'), findsOneWidget);
    await t.tap(find.byKey(const Key('roll-note')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('note-field')), 'Sài Gòn mưa');
    await t.tap(find.byKey(const Key('note-save')));
    await t.pumpAndSettle();
    expect(j.note('r01_kodak'), 'Sài Gòn mưa');
    expect(find.text('Sài Gòn mưa'), findsOneWidget);
    await t.tap(find.byKey(const Key('lab')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('lab-60')).last);
    await t.pumpAndSettle();
    expect(j.labMinutes, 60);
    link.debugSetStatus(link.status.copyWith(battery: 9));
    await t.pump();
    expect(find.byKey(const Key('battery-warning')), findsOneWidget);
  });
}
