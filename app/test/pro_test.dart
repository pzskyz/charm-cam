import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:image/image.dart' as img;
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/screens/camera_settings.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoSave implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

Future<MockCameraLink> _app(WidgetTester t, {bool digital = true}) async {
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final link = MockCameraLink(latency: Duration.zero);
  await t.pumpWidget(CharmCamApp(
      link: link,
      transferFactory: (l) =>
          TransferController(link: l, joiner: NoopWifiJoiner(), saver: _NoSave(), sourceFactory: MockPhotoSource.new)));
  await t.tap(find.byKey(const Key('connect')));
  await t.pumpAndSettle();
  if (digital) {
    await t.tap(find.byKey(const Key('mode')));
    await t.pumpAndSettle();
  }
  return link;
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

void main() {
  test('status: pro fields, and older firmware without them', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","ex":4000,"iso":400,"wb":1,"lck":2,"bkt":1,"q":2}'.codeUnits)!;
    expect((s.expUs, s.iso, s.wb, s.lock, s.bracket, s.quality), (4000, 400, 1, 2, true, 2));
    expect(proSummary(s), '1/250 · ISO 400 · WB Sunny · AE-L · Bracketing');
    expect(CamStatus.parse(s.toJson().codeUnits)!.toJson(), s.toJson());
    final old = CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!;
    expect((old.expUs, old.iso, old.wb, old.lock, old.bracket, old.quality), (null, 0, -1, 0, false, 0));
    expect(proSummary(old), '');
  });

  test('exposure of the newest photo: status line, older firmware says nothing', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","ex":0,"lex":8100,"liso":283}'.codeUnits)!;
    expect((s.lastExpUs, s.lastIso), (8100, 283));
    expect(lastShotLine(s), '1/120 s · ISO 283');
    expect(lastShotLine(s.copyWith(lastExpUs: 66000)), '1/15 s · ISO 283');
    expect(lastShotLine(s.copyWith(lastExpUs: 1000)), '1/1000 s · ISO 283');
    expect(CamStatus.parse(s.toJson().codeUnits)!.lastExpUs, 8100);
    expect(lastShotLine(CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!), '');
  });

  test('developing keeps shutter and ISO in the EXIF', () {
    final src = img.Image(width: 40, height: 20)..clear(img.ColorRgb8(90, 120, 150));
    src.exif.exifIfd['DateTimeOriginal'] = '2026:11:26 09:10:11';
    src.exif.exifIfd[0x829A] = img.IfdValueRational(1, 250);
    src.exif.exifIfd[0x8827] = img.IfdValueShort(400);
    final out = developJpegSync(Uint8List.fromList(img.encodeJpg(src)), const FilmLook(), maxSide: 64)!;
    final e = img.decodeJpgExif(out)!;
    final r = e.exifIfd[0x829A]!.toRational();
    expect((r.numerator, r.denominator), (1, 250));
    expect(e.exifIfd[0x8827]?.toInt(), 400);
    expect(e.exifIfd['DateTimeOriginal']?.toString(), '2026:11:26 09:10:11');
  });

  test('night mode: status, longer shutter choices', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","ex":250000,"nt":1}'.codeUnits)!;
    expect(s.night, 1);
    expect(proSummary(s), '1/4 · Night');
    expect(shutterChoices(0).last.label, '1/15');
    expect(shutterChoices(1).map((e) => e.label), containsAllInOrder(['1/15', '1/8', '1/4']));
    expect(shutterChoices(1).map((e) => e.label), isNot(contains('1/2')));
    expect(shutterChoices(2).last.label, '1/2');
    expect(lastShotLine(s.copyWith(lastExpUs: 480000, lastIso: 800)), '1/2 s · ISO 800');
  });

  testWidgets('night mode chips: longer shutters appear, analog refuses', (t) async {
    final link = await _app(t);
    await _tap(t, 'pro');
    expect(find.byKey(const Key('exp-250000')), findsNothing);
    await _tap(t, 'night-1');
    expect(link.status.night, 1);
    expect(find.byKey(const Key('night-hint')), findsOneWidget);
    await _tap(t, 'exp-250000');
    expect(link.status.expUs, 250000);
    await _tap(t, 'night-0');
    link.command('mode:analog');
    await t.pumpAndSettle();
    link.command('night:1');
    await t.pumpAndSettle();
    expect(link.status.res, CmdResult.blocked);
  });

  test('shutter labels', () {
    expect(shutterLabel(66667), '1/15');
    expect(shutterLabel(5000), '1/200');
    expect(shutterLabel(2000000), '2 s');
  });

  testWidgets('pro controls only in digital mode', (t) async {
    final link = await _app(t, digital: false);
    expect(find.byKey(const Key('pro')), findsNothing);
    await _tap(t, 'mode');
    expect(link.status.digital, isTrue);
    expect(find.byKey(const Key('pro')), findsOneWidget);
    // an older firmware without pro mode: no section
    link.debugSetStatus(const CamStatus(digital: true));
    await t.pump();
    expect(find.byKey(const Key('pro')), findsNothing);
  });

  testWidgets('manual shutter, ISO and white balance go to the camera', (t) async {
    final link = await _app(t);
    expect(find.text('All automatic'), findsOneWidget);
    await _tap(t, 'pro');
    await _tap(t, 'exp-4000');
    await _tap(t, 'iso-800');
    await _tap(t, 'wb-2');
    expect((link.status.expUs, link.status.iso, link.status.wb), (4000, 800, 2));
    expect(find.text('1/250 · ISO 800 · WB Cloudy (warm)'), findsOneWidget);
    await _tap(t, 'exp-0');
    await _tap(t, 'iso-0');
    await _tap(t, 'wb-film');
    expect(find.text('All automatic'), findsOneWidget);
  });

  testWidgets('AE lock settles, then locks; bracketing makes 3 photos', (t) async {
    final link = await _app(t);
    await _tap(t, 'pro');
    await _tap(t, 'lock');
    expect(link.status.lock, 2);
    expect(find.textContaining('AE-L'), findsOneWidget);
    await _tap(t, 'lock');
    expect(link.status.lock, 0);

    await _tap(t, 'bracket');
    expect(link.status.bracket, isTrue);
    final before = link.status.frames;
    await _tap(t, 'shutter');
    expect(link.status.frames, before + 3);
    // locked auto exposure cannot be stepped: one photo
    await _tap(t, 'lock');
    await _tap(t, 'shutter');
    expect(link.status.frames, before + 4);
    expect(find.text('Off while the auto exposure is locked'), findsOneWidget);
  });

  testWidgets('analog mode drops the lock and bracketing', (t) async {
    final link = await _app(t);
    // (fake time: a command only runs when the test pumps)
    for (final c in ['bkt:1', 'lock:1', 'mode:analog']) {
      link.command(c);
      await t.pumpAndSettle();
    }
    expect((link.status.lock, link.status.bracket), (0, false));
    link.command('bkt:1');
    await t.pumpAndSettle();
    expect(link.status.res, CmdResult.blocked);
  });

  testWidgets('JPEG quality in camera settings', (t) async {
    final link = await _app(t);
    await t.pumpWidget(MaterialApp(home: CameraSettingsScreen(link: link, firmware: Future.value(null))));
    await t.pumpAndSettle();
    expect(find.text('Fine: largest files, most detail'), findsOneWidget);
    await _tap(t, 'q-2');
    expect(link.status.quality, 2);
    expect(CameraSettingsScreen.summary(link.status), contains('Basic'));
  });
}
