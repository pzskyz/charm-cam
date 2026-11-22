import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockCameraLink fast() => MockCameraLink(latency: Duration.zero);

void main() {
  test('status JSON round-trip and hint', () {
    const s = CamStatus(film: 'kodak', frames: 12, bonds: 1, res: CmdResult.blocked);
    final p = CamStatus.parse(s.toJson().codeUnits)!;
    expect(p.film, 'kodak');
    expect(p.frames, 12);
    expect(p.res, CmdResult.blocked);
    expect(CamStatus.parse('{"u":1}'.codeUnits), isNull);
  });

  test('presets wire format round-trip, negatives survive', () {
    const p = [FilmParams(-2, 2, -1, 6), FilmParams(0, 0, 0, 0)];
    expect(decodePresets(encodePresets(p)), p);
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
    await c.command('film:kodak');
    expect(c.status.res, CmdResult.blocked);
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
    final link = fast();
    await t.pumpWidget(CharmCamApp(link: link));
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

    await t.ensureVisible(find.byKey(const Key('edit-presets')));
    await t.tap(find.byKey(const Key('edit-presets')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('preset-natural')));
    await t.pumpAndSettle();
    await t.drag(find.byType(Slider).first, const Offset(300, 0));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save')));
    await t.pumpAndSettle();
    expect(link.presets[0].brightness, 2);
  });
}
