import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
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

Future<MockCameraLink> _app(WidgetTester t) async {
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final link = MockCameraLink(latency: Duration.zero);
  await t.pumpWidget(CharmCamApp(
      link: link,
      transferFactory: (l) =>
          TransferController(link: l, joiner: NoopWifiJoiner(), saver: _NoSave(), sourceFactory: MockPhotoSource.new)));
  await t.tap(find.byKey(const Key('connect')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('mode')));   // digital: no roll needed
  await t.pumpAndSettle();
  return link;
}

void main() {
  test('status carries timer and interval; older firmware reads as off', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","tmr":7,"iv":30,"ivc":2,"ivn":36}'.codeUnits)!;
    expect((s.timerLeft, s.intervalSec, s.intervalCount, s.intervalTotal), (7, 30, 2, 36));
    final old = CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!;
    expect((old.timerLeft, old.intervalSec), (0, 0));
  });

  testWidgets('self-timer: count down on the camera, then one photo', (t) async {
    final link = await _app(t);
    final before = link.status.frames;
    await t.tap(find.byKey(const Key('timer')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('timer-3')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));   // menu closes, then the command goes out
    expect(find.text('Self-timer: 3 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Self-timer: 2 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.byKey(const Key('timer-running')), findsNothing);
    expect(link.status.frames, before + 1);
  });

  testWidgets('self-timer can be cancelled', (t) async {
    final link = await _app(t);
    final before = link.status.frames;
    await t.tap(find.byKey(const Key('timer')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('timer-10')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('timer-cancel')));
    await t.pump();
    await t.pump(const Duration(seconds: 11));
    expect(link.status.frames, before);
    expect(find.byKey(const Key('timer-running')), findsNothing);
  });

  testWidgets('interval: every 5 s, 3 photos, then it stops by itself', (t) async {
    final link = await _app(t);
    final before = link.status.frames;
    await t.tap(find.byKey(const Key('interval')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('every-5')));
    await t.pump();
    // Only the presets: pick 10, then stop early from the running line.
    await t.tap(find.byKey(const Key('count-10')));
    await t.tap(find.byKey(const Key('interval-start')));
    await t.pumpAndSettle();
    expect(find.text('Interval: every 5 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(link.status.frames, before + 3);
    expect(find.text('3 / 10 photos · runs on the camera, the phone may sleep'), findsOneWidget);
    await t.tap(find.byKey(const Key('interval-stop')));
    await t.pump();
    await t.pump(const Duration(seconds: 10));
    expect(link.status.frames, before + 3);
    expect(find.byKey(const Key('interval-running')), findsNothing);
  });

  testWidgets('find button asks the camera to blink', (t) async {
    final link = await _app(t);
    await t.tap(find.byKey(const Key('find')));
    await t.pump();
    expect(link.status.res, CmdResult.ok);
    await t.pump(const Duration(seconds: 2));   // let the tooltip timer run out
  });

  test('mock rejects bad timer / interval values', () async {
    final m = MockCameraLink(latency: Duration.zero);
    await m.connect();
    for (final c in ['timer:1', 'timer:61', 'timer:x', 'interval:4,10', 'interval:30', 'interval:a,b']) {
      await m.command(c);
      expect(m.status.res, CmdResult.bad, reason: c);
    }
    await m.disconnect();
  });
}
