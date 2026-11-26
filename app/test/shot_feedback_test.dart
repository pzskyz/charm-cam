import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/transfer/download_log.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/shot_feedback.dart';
import 'package:charm_cam_app/transfer/sync_controller.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Saver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

void main() {
  test('one feedback per shot, in both modes; mode switches and film loads are not shots', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fired = <(bool, bool)>[];
    final f = ShotFeedback(prefs, (h, s) => fired.add((h, s)));
    final link = MockCameraLink(latency: Duration.zero);
    f.attach(link);
    await link.connect();
    await link.command('mode:digital');
    await link.command('cap');
    await link.command('cap');
    expect(fired, [(true, false), (true, false)]);
    await f.setSound(true);
    await link.command('mode:analog');
    await link.command('film:kodak');
    expect(fired.length, 2);
    await link.command('cap');
    expect(fired.last, (true, true));
    expect(ShotFeedback(prefs).sound, isTrue);   // saved
  });

  testWidgets('a synced photo pops up as a small preview', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero);
    final sync = SyncController(link: link, saver: _Saver(), log: DownloadLog(prefs), prefs: prefs, retryDelay: Duration.zero)..start();
    await t.pumpWidget(CharmCamApp(
      link: link,
      sync: sync,
      feedback: ShotFeedback(prefs, (_, _) {})..attach(link),
      transferFactory: (l) => TransferController(link: l, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new),
    ));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('mode')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('fb-haptic')), findsOneWidget);
    await t.runAsync(() async {
      await link.command('cap');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('saved-preview')), findsOneWidget);
    expect(find.textContaining('digital_1 saved'), findsOneWidget);
    sync.dispose();
    await t.pump(const Duration(seconds: 4));
  });
}
