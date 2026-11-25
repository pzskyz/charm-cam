import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('status JSON carries SD space; older firmware says nothing', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","sdf":1500,"sdt":7580,"lkb":40}'.codeUnits)!;
    expect((s.sdFreeMb, s.sdTotalMb, s.lastKb), (1500, 7580, 40));
    final round = CamStatus.parse(s.toJson().codeUnits)!;
    expect(round.sdFreeMb, 1500);
    final old = CamStatus.parse('{"v":3,"film":"","mode":"digital"}'.codeUnits)!;
    expect(sdSummary(old).state, SdState.unknown);
  });

  test('photos left: from the last photo size, else a typical size for the setting', () {
    final s = sdSummary(const CamStatus(sdFreeMb: 1002, sdTotalMb: 7580, lastKb: 40));
    expect((s.state, s.photosLeft), (SdState.ok, 25600));
    expect(s.text, 'SD 1002 MB free of 7.4 GB · ~25600 photos left');
    final est = sdSummary(const CamStatus(sdFreeMb: 102, sdTotalMb: 7580, lastKb: 0, size: 'uxga'));
    expect(est.photosLeft, 568);   // 100 MB / 180 KB
  });

  test('no card, full and almost full are warnings', () {
    expect(sdSummary(const CamStatus(sdFreeMb: -1, sdTotalMb: -1)).state, SdState.missing);
    expect(sdSummary(const CamStatus(sdFreeMb: 1, sdTotalMb: 7580, lastKb: 40)).state, SdState.full);
    expect(sdSummary(const CamStatus(sdFreeMb: 3, sdTotalMb: 7580, lastKb: 40)).state, SdState.low);
  });

  testWidgets('camera tab shows the space line, and a warning card when nearly full', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.pumpWidget(CharmCamApp(
        link: link,
        transferFactory: (l) => TransferController(
            link: l, joiner: NoopWifiJoiner(), saver: _NoSave(), sourceFactory: MockPhotoSource.new)));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    expect(find.textContaining('photos left'), findsOneWidget);
    expect(find.byKey(const Key('sd-warning')), findsNothing);
    link.debugSetStatus(link.status.copyWith(sdFreeMb: 3, lastKb: 40));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sd-warning')), findsOneWidget);
    expect(find.textContaining('almost full'), findsOneWidget);
  });
}

class _NoSave implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}
