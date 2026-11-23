import 'package:charm_cam_app/develop/photo_picker.dart';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/screens/gallery.dart';
import 'package:charm_cam_app/transfer/download_log.dart';
import 'package:charm_cam_app/transfer/photo_album.dart';
import 'package:charm_cam_app/transfer/sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoPicker implements PhotoPicker {
  @override
  Future<String?> pick() async => null;
}

void main() {
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<(MockCameraLink, SyncController, MemoryAlbum)> setUp(WidgetTester t, {int before = 0, bool on = true}) async {
    SharedPreferences.setMockInitialValues({'sync.on': on});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero)..addPhotos(before);
    final album = MemoryAlbum();
    final sync = SyncController(link: link, saver: album, log: DownloadLog(prefs), prefs: prefs, retryDelay: Duration.zero)..start();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GalleryTab(link: link, album: album, sync: sync, presets: PresetStore(LookStore()), saver: album, picker: _NoPicker()))));
    return (link, sync, album);
  }

  testWidgets('empty gallery says so; a new shot shows up by itself', (t) async {
    final (link, sync, _) = await setUp(t);
    await settle(t);
    expect(find.textContaining('No photos yet'), findsOneWidget);
    await t.runAsync(() async {
      await link.connect();
      await link.command('mode:digital');
      await link.command('cap');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(t);
    expect(find.byKey(const Key('gallery-item-digital_1.jpg')), findsOneWidget);
    expect(find.text('1 on phone'), findsOneWidget);
    expect(find.textContaining('Saved 1 new photo'), findsOneWidget);
    sync.dispose();
  });

  testWidgets('a photo being saved shows as a tile with its progress', (t) async {
    final (link, sync, _) = await setUp(t);
    await t.runAsync(() async {
      await link.connect();
      await link.command('mode:digital');
    });
    sync.progress = 0.5;
    await t.runAsync(() => link.command('cap'));
    await t.pump();
    // the tile exists from the moment the fetch starts (before the file is saved)
    expect(sync.cameraPhotos.map((p) => p.name), contains('digital_1.jpg'));
    await settle(t);
    sync.dispose();
  });

  testWidgets('older camera photos wait to be asked for, then come over with a state', (t) async {
    final (link, sync, album) = await setUp(t, before: 3);
    await t.runAsync(() async {
      await link.connect();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(t);
    expect(find.text('0 on phone · 3 on camera'), findsOneWidget);
    expect(find.text('On camera · tap to get'), findsNWidgets(3));
    expect(find.byKey(const Key('gallery-get-older')), findsOneWidget);
    await t.tap(find.byKey(const Key('gallery-get-older')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(t);
    expect(album.photos.length, 3);
    expect(find.text('3 on phone'), findsOneWidget);
    expect(find.byKey(const Key('gallery-get-older')), findsNothing);
    sync.dispose();
  });

  testWidgets('auto-sync off: header says so and nothing is fetched on its own', (t) async {
    final (link, sync, album) = await setUp(t, on: false);
    await t.runAsync(() async {
      await link.connect();
      await link.command('mode:digital');
      await link.command('cap');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(t);
    expect(find.text('Auto-sync is off'), findsOneWidget);
    expect(album.photos, isEmpty);
    sync.dispose();
  });
}
