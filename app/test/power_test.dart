import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/screens/camera_settings.dart';
import 'package:flutter/material.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('status JSON carries the standby timeout; old firmware says -1', () {
    final s = CamStatus.parse(const CamStatus(idleSec: 10).toJson().codeUnits)!;
    expect(s.idleSec, 10);
    final old = CamStatus.parse('{"v":3,"film":"kodak","mode":"digital"}'.codeUnits)!;
    expect(old.idleSec, -1);
  });

  test('idle: sets the standby timeout; junk and out-of-range are rejected', () async {
    final c = MockCameraLink(latency: Duration.zero);
    await c.connect();
    await c.command('idle:0');
    expect((c.status.idleSec, c.status.res), (0, CmdResult.ok));
    await c.command('idle:5');
    expect((c.status.idleSec, c.status.res), (5, CmdResult.ok));
    await c.command('idle:abc');
    expect(c.status.res, CmdResult.bad);
    await c.command('idle:99999');
    expect((c.status.idleSec, c.status.res), (5, CmdResult.bad));
  });

  test('status carries the power state; unknown on older firmware', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","pw":1}'.codeUnits)!;
    expect(s.power, 1);
    expect(CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!.power, -1);
  });

  test('wake command brings the camera out of standby', () async {
    final c = MockCameraLink(latency: Duration.zero);
    await c.connect();
    await c.command('wake');
    expect((c.status.power, c.status.res), (0, CmdResult.ok));
  });

  test('settings summary is one short line', () {
    expect(CameraSettingsScreen.summary(const CamStatus(size: 'uxga', idleSec: 10)), '1600×1200 · standby 10 s');
    expect(CameraSettingsScreen.summary(const CamStatus(size: 'vga', flat: true, idleSec: 0)), '640×480 · Flat · standby never');
  });

  testWidgets('camera settings screen: standby chips send idle:', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    await t.pumpWidget(MaterialApp(home: CameraSettingsScreen(link: link)));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('idle-5')));
    await t.tap(find.byKey(const Key('idle-5')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    expect(link.status.idleSec, 5);
    await t.pump(const Duration(seconds: 2));
  });
}
