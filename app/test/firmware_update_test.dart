import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/link/camera_link.dart';
import 'package:charm_cam_app/screens/camera_settings.dart';
import 'package:charm_cam_app/transfer/firmware_update.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Uploader implements FirmwareUploader {
  _Uploader(this.link, {this.fail = false, this.rolledBack = false});
  final MockCameraLink link;
  final bool fail;
  final bool rolledBack; // the new firmware did not prove itself: the camera kept the old one
  int bytes = 0;
  @override
  Future<void> upload(Uint8List bin, void Function(double) onProgress) async {
    if (fail) throw 'Camera refused the update: FAIL';
    bytes = bin.length;
    onProgress(1);
    // The camera reboots into the new firmware.
    if (!rolledBack) link.debugSetStatus(link.status.copyWith(firmware: '9.9.9'));
  }
}

class _Joiner implements WifiJoiner {
  final log = <String>[];
  @override
  Future<void> join(String ssid, String pass) async => log.add('join');
  @override
  Future<void> leave() async => log.add('leave');
}

final _fw = FirmwareBundle('9.9.9', () async => Uint8List(1000));

void main() {
  test('version compare: numeric parts, unknown is oldest', () {
    expect(compareVersions('1.3.0', '1.2.10'), 1);
    expect(compareVersions('1.10.0', '1.9.9'), 1);
    expect(compareVersions('1.3.0', '1.3.0'), 0);
    expect(compareVersions('1.3', '1.3.1'), -1);
    expect(compareVersions('1.0.0', ''), 1);
    expect(compareVersions('', ''), 0);
  });

  test('update: hotspot, join, upload, leave, back with the new version', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final j = _Joiner(), up = _Uploader(link);
    final u = FirmwareUpdate(link: link, joiner: j, bundle: _fw, uploader: up, rebootTimeout: const Duration(seconds: 3));
    await u.run();
    expect(u.phase, FwPhase.done, reason: '${u.error}');
    expect(up.bytes, 1000);
    expect(j.log, ['join', 'leave']);
  });

  test('a rolled-back update says the camera kept its previous firmware', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    link.debugSetStatus(link.status.copyWith(firmware: '1.9.1'));
    final u = FirmwareUpdate(
        link: link, joiner: _Joiner(), bundle: _fw, uploader: _Uploader(link, rolledBack: true), rebootTimeout: const Duration(seconds: 2));
    await u.run();
    expect(u.phase, FwPhase.failed);
    expect(u.error, contains('kept its previous firmware'));
    expect(u.error, contains('1.9.1'));
  });

  test('a refused upload fails, leaves the hotspot and turns it off', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final j = _Joiner();
    final u = FirmwareUpdate(link: link, joiner: j, bundle: _fw, uploader: _Uploader(link, fail: true));
    await u.run();
    expect(u.phase, FwPhase.failed);
    expect(u.error, contains('refused'));
    expect(j.log, ['join', 'leave']);
    expect(link.status.wifi, isFalse);
    expect(link.state, LinkState.connected);
  });

  testWidgets('settings: Update shows only when the bundled firmware is newer', (t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    link.debugSetStatus(link.status.copyWith(firmware: '1.3.0'));
    await t.pumpWidget(MaterialApp(home: CameraSettingsScreen(link: link, firmware: Future.value(_fw))));
    await t.pumpAndSettle();
    expect(find.text('Camera firmware 1.3.0'), findsOneWidget);
    expect(find.byKey(const Key('fw-update')), findsOneWidget);
    link.debugSetStatus(link.status.copyWith(firmware: '9.9.9'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('fw-update')), findsNothing);
    expect(find.text('Up to date'), findsOneWidget);
  });

  testWidgets('settings: no bundled firmware, no update offered', (t) async {
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    await t.pumpWidget(MaterialApp(home: CameraSettingsScreen(link: link, firmware: Future.value(null))));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('fw-update')), findsNothing);
  });
}
