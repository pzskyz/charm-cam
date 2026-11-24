import 'package:charm_cam_app/link/camera_link.dart';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/films_data.dart';
import 'package:charm_cam_app/look/sensor_look.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tall test screen: the bottom navigation bar must not cover the controls.
void tallScreen(WidgetTester t) {
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

MockCameraLink fast() => MockCameraLink(latency: Duration.zero);

class MemSaver implements PhotoSaver {
  final saved = <String>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved.add(name);
}

class RecJoiner implements WifiJoiner {
  final log = <String>[];
  @override
  Future<void> join(String ssid, String pass) async => log.add('join $ssid');
  @override
  Future<void> leave() async => log.add('leave');
}

TransferController ctl(CameraLink l, MemSaver s, RecJoiner j, {PhotoRef? failOn}) =>
    TransferController(
        link: l, joiner: j, saver: s, sourceFactory: () => MockPhotoSource(failOn: failOn));

void main() {
  lookTests();
  test('status JSON round-trip and hint', () {
    const s = CamStatus(film: 'kodak', frames: 12, bonds: 1, res: CmdResult.blocked);
    final p = CamStatus.parse(s.toJson().codeUnits)!;
    expect(p.film, 'kodak');
    expect(p.frames, 12);
    expect(p.res, CmdResult.blocked);
    expect(CamStatus.parse('{"u":1}'.codeUnits), isNull);
  });

  test('presets wire format round-trip, negatives survive', () {
    const p = [FilmParams(-2, 2, -1, 6, 4, -2, 6), FilmParams(0, 0, 0, 0, 0, 0, -1)];
    final bytes = encodePresets(p);
    expect(bytes.length, 2 * presetStride);
    expect(decodePresets(bytes), p);
  });

  test('film table: 24 films, all valid, unique ids', () {
    expect(factoryFilms.length, 24);
    expect(factoryFilms.map((f) => f.id).toSet().length, 24);
    expect(factoryFilms.every((f) => FilmParams.valid(f.factory)), isTrue);
    expect(factoryFilms.every((f) => f.name.isNotEmpty), isTrue);
    expect(encodePresets([for (final f in factoryFilms) f.factory]).length, 24 * 8);
  });

  test('mock follows firmware rules', () async {
    final c = fast();
    await c.connect();
    await c.command('cap');
    expect(c.status.res, CmdResult.blocked); // no film loaded
    await c.command('film:kodak');
    await c.command('cap');
    expect(c.status.frames, 1);
    await c.command('film:ilford');
    expect(c.status.res, CmdResult.blocked); // roll in progress
    await c.command('dev');
    expect(c.status.frames, 0);
    await c.command('film:nope');
    expect(c.status.res, CmdResult.bad);
    await c.command('mode:digital');
    await c.command('film:ilford');
    expect(c.status.res, CmdResult.ok); // digital: just picks the look
    expect(c.status.film, 'ilford');
  });

  test('presets validation and reset', () async {
    final c = fast();
    await c.connect();
    final p = List.of(c.presets);
    p[0] = const FilmParams(2, 2, 2, 6);
    expect(await c.writePresets(p), isTrue);
    expect(c.presets[0], const FilmParams(2, 2, 2, 6));
    p[0] = const FilmParams(3, 0, 0, 0);
    expect(await c.writePresets(p), isFalse);
    await c.command('presets:reset');
    expect(c.presets[0], const FilmParams(1, 0, 0, 0));
  });

  test('wifi password only after wifi:1', () async {
    final c = fast();
    await c.connect();
    expect(await c.readWifi(), isNull);
    await c.command('wifi:1');
    expect((await c.readWifi())!.pass, isNotEmpty);
    await c.command('wifi:0');
    expect(await c.readWifi(), isNull);
  });

  testWidgets('connect, load film, shoot, edit preset', (t) async {
    tallScreen(t);
    final link = fast();
    await t.pumpWidget(CharmCamApp(link: link, transferFactory: (l) => ctl(l, MemSaver(), RecJoiner())));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('shutter')), findsOneWidget);

    await t.tap(find.byKey(const Key('film-kodak')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shutter')));
    await t.pumpAndSettle();
    expect(find.textContaining('kodak · 1/36'), findsOneWidget);

    await t.tap(find.byKey(const Key('film-ilford')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('error')), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const Key('edit-presets')), 300, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('edit-presets')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('Film presets'), findsOneWidget);
    await t.tap(find.byKey(const Key('preset-natural')));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView).first, const Offset(0, -300));
    await t.pumpAndSettle();
    await t.drag(find.byType(Slider).first, const Offset(300, 0));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save')));
    await t.pumpAndSettle();
    expect(link.presets[0].brightness, 2);
  });

  testWidgets('status card shows preset origin; flat mode toggles', (t) async {
    tallScreen(t);
    final link = fast();
    await t.pumpWidget(CharmCamApp(link: link, transferFactory: (l) => ctl(l, MemSaver(), RecJoiner())));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('film-kodak')));
    await t.pumpAndSettle();
    expect(find.textContaining('Kodak: Factory preset'), findsOneWidget);

    final i = link.films.indexOf('kodak');
    final custom = List.of(link.presets);
    custom[i] = custom[i].copyWith(contrast: 2);
    link.writePresets(custom);
    await t.pumpAndSettle();
    expect(find.textContaining('Custom preset'), findsOneWidget);
    expect(find.textContaining('contrast +2'), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const Key('camera-settings')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('camera-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('flat')));
    await t.pumpAndSettle();
    expect(link.status.flat, isTrue);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('status')), -200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Flat mode (sensor preset bypassed)'), findsOneWidget);
  });

  test('transfer: wifi on, join, download all, wifi off', () async {
    final l = fast();
    await l.connect();
    final saver = MemSaver(), joiner = RecJoiner();
    final c = ctl(l, saver, joiner);
    await c.start();
    expect(c.phase, TransferPhase.ready);
    expect(l.status.wifi, isTrue);
    expect(joiner.log, ['join Charm-Cam']);
    await c.download(c.rolls);
    expect(c.phase, TransferPhase.done);
    expect(saver.saved, hasLength(5));
    expect(saver.saved.first, 'r01_kodak_kodak_1');
    await c.finish();
    expect(l.status.wifi, isFalse);
    expect(joiner.log.last, 'leave');
  });

  test('transfer: one failed photo does not stop the rest', () async {
    final l = fast();
    await l.connect();
    final saver = MemSaver();
    final c = ctl(l, saver, RecJoiner(), failOn: const PhotoRef('r01_kodak', 'kodak_2.jpg'));
    await c.start();
    await c.download(c.rolls);
    expect(saver.saved, hasLength(4));
    expect(c.failed, hasLength(1));
    expect(c.phase, TransferPhase.done);
  });

  test('transfer: join failure shuts the hotspot down again', () async {
    final l = fast();
    await l.connect();
    final j = _FailJoiner();
    final c = ctl(l, MemSaver(), j);
    await c.start();
    expect(c.phase, TransferPhase.failed);
    expect(c.error, contains('nope'));
    expect(l.status.wifi, isFalse);
  });
}

class _FailJoiner extends RecJoiner {
  @override
  Future<void> join(String ssid, String pass) async => throw 'nope';
}

Uint8List px(int r, int g, int b) => Uint8List.fromList([r, g, b, 255]);

void lookTests() {
  group('sensor look preview', () {
    test('neutral preset leaves pixels (almost) unchanged', () {
      final p = px(120, 80, 200);
      applySensorLook(p, const FilmParams(0, 0, 0, 0));
      expect((p[0] - 120).abs() <= 2 && (p[1] - 80).abs() <= 2 && (p[2] - 200).abs() <= 2, isTrue);
    });
    test('grayscale effect removes colour', () {
      final p = px(200, 40, 90);
      applySensorLook(p, const FilmParams(0, 0, 0, 2));
      expect((p[0] - p[1]).abs() <= 1 && (p[1] - p[2]).abs() <= 1, isTrue);
    });
    test('negative inverts', () {
      final p = px(100, 100, 100);
      applySensorLook(p, const FilmParams(0, 0, 0, 1));
      expect((p[0] - 155).abs() <= 2, isTrue);
    });
    test('sepia is warm, blue effect is cool', () {
      final a = px(128, 128, 128), b = px(128, 128, 128);
      applySensorLook(a, const FilmParams(0, 0, 0, 6));
      applySensorLook(b, const FilmParams(0, 0, 0, 5));
      expect(a[0] > a[2], isTrue);
      expect(b[2] > b[0], isTrue);
    });
    test('brightness, exposure and warm white balance move the picture', () {
      final base = px(100, 100, 100), bright = px(100, 100, 100), warm = px(100, 100, 100), ae = px(100, 100, 100);
      applySensorLook(base, const FilmParams(0, 0, 0, 0));
      applySensorLook(bright, const FilmParams(2, 0, 0, 0));
      applySensorLook(warm, const FilmParams(0, 0, 0, 0, 2));
      applySensorLook(ae, const FilmParams(0, 0, 0, 0, 0, 2));
      expect(bright[1] > base[1], isTrue);
      expect(ae[1] > base[1], isTrue);
      expect(warm[0] > warm[2], isTrue);
    });
    test('every factory film renders without error', () {
      for (final f in factoryFilms) {
        final p = px(90, 140, 60);
        applySensorLook(p, f.factory);
        expect(p[3], 255);
      }
    });
  });
}
