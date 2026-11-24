import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Saver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

void main() {
  test('status carries the photo size, older cameras without it still parse', () {
    final s = CamStatus.parse(const CamStatus(size: 'vga', sizeMax: 'svga').toJson().codeUnits)!;
    expect([s.size, s.sizeMax], ['vga', 'svga']);
    final old = CamStatus.parse('{"v":2,"film":"","mode":"digital","res":"ok"}'.codeUnits)!;
    expect(old.sizeMax, '');
  });

  testWidgets('camera tab: choose a photo size up to what the board can hold', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    await t.pumpWidget(CharmCamApp(
        link: link,
        transferFactory: (l) => TransferController(link: l, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new)));
    await t.pump();
    expect(find.byKey(const Key('size-svga')), findsNothing); // not on the Camera tab: it is in Camera settings
    await t.ensureVisible(find.byKey(const Key('camera-settings')));
    await t.tap(find.byKey(const Key('camera-settings')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('size-svga')), findsOneWidget);
    expect(find.byKey(const Key('size-xga')), findsNothing); // beyond this board
    await t.ensureVisible(find.byKey(const Key('size-svga')));
    await t.pump();
    await t.tap(find.byKey(const Key('size-svga')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    expect(link.status.size, 'svga');
    expect(link.status.res, CmdResult.ok);
    await t.pump(const Duration(seconds: 2));
  });
}
