import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/screens/transfer.dart';
import 'package:charm_cam_app/transfer/download_log.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Saver implements PhotoSaver {
  final saved = <String>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved.add(name);
}

void main() {
  testWidgets('get photos: pick single photos, or a whole roll', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    final saver = _Saver();
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: saver, sourceFactory: MockPhotoSource.new);
    await t.pumpWidget(MaterialApp(home: TransferScreen(controller: c)));
    for (var i = 0; i < 40 && c.phase != TransferPhase.ready; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 600));
    }
    expect(c.phase, TransferPhase.ready);
    expect(tester(t, 'download').onPressed, isNull); // nothing chosen yet

    // open the first roll and choose two of its three photos
    await t.tap(find.byKey(const Key('roll-r01_kodak')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('photo-r01_kodak/kodak_1.jpg')));
    await t.tap(find.byKey(const Key('photo-r01_kodak/kodak_3.jpg')));
    await t.pump();
    expect(find.text('Download 2'), findsOneWidget);
    expect(find.textContaining('2 selected'), findsOneWidget);

    await t.tap(find.byKey(const Key('download')));
    for (var i = 0; i < 40 && c.phase != TransferPhase.done; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump();
    }
    expect(saver.saved, ['r01_kodak_kodak_1', 'r01_kodak_kodak_3']);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('already saved photos are marked, and "New" skips them', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    final log = DownloadLog();
    await log.add(const PhotoRef('r01_kodak', 'kodak_1.jpg'), 4);
    final saver = _Saver();
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: saver, sourceFactory: MockPhotoSource.new, downloaded: log);
    await t.pumpWidget(MaterialApp(home: TransferScreen(controller: c)));
    for (var i = 0; i < 40 && c.phase != TransferPhase.ready; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 600));
    }
    await t.tap(find.byKey(const Key('select-new')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(find.text('Download 4'), findsOneWidget); // 5 photos, 1 already on the phone

    await t.tap(find.byKey(const Key('roll-r01_kodak')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('saved-badge')), findsOneWidget);
    expect(find.textContaining('3 photos · 2 new'), findsOneWidget);

    await t.tap(find.byKey(const Key('download')));
    for (var i = 0; i < 40 && c.phase != TransferPhase.done; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump();
    }
    expect(saver.saved, hasLength(4));
    expect(log.count, 5); // everything is now known as saved
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(seconds: 3));
  });

  test('controller: whole roll still downloads, and a fetched preview is reused', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final src = _CountingSource();
    final saver = _Saver();
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: saver, sourceFactory: () => src);
    await c.start();
    final roll = c.rolls.first;
    final photos = await c.photosOf(roll);
    await c.preview(photos.first);
    await c.download([roll]);
    expect(saver.saved, hasLength(photos.length));
    expect(src.fetches[photos.first], 1); // not fetched twice
  });
}

FilledButton tester(WidgetTester t, String key) => t.widget<FilledButton>(find.byKey(Key(key)));

class _CountingSource extends MockPhotoSource {
  final fetches = <PhotoRef, int>{};
  @override
  Future<Uint8List> fetch(PhotoRef p) {
    fetches[p] = (fetches[p] ?? 0) + 1;
    return super.fetch(p);
  }
}
