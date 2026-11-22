import 'dart:io';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:charm_cam_app/develop/photo_picker.dart';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/presets/preset_detail.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Saver implements PhotoSaver {
  final saved = <Uint8List>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved.add(jpeg);
}

class _Picker implements PhotoPicker {
  _Picker([this.path]);
  final String? path;
  @override
  Future<String?> pick() async => path;
}

void main() {
  testWidgets('presets tab: filter, open, set intensity, customize and save as new', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final looks = LookStore();
    final store = PresetStore(looks);
    await t.pumpWidget(CharmCamApp(
      link: MockCameraLink(latency: Duration.zero),
      transferFactory: (l) => TransferController(
          link: l, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new),
      looks: looks,
      presets: store,
      picker: _Picker(),
      saver: _Saver(),
    ));
    await t.tap(find.byKey(const Key('tab-presets')));
    await t.pump(const Duration(milliseconds: 300));

    // filter chips narrow the grid
    await t.tap(find.byKey(const Key('filter-Fujifilm')));
    await t.pump();
    expect(find.byKey(const Key('preset-tile-velvia')), findsOneWidget);
    expect(find.byKey(const Key('preset-tile-ektar')), findsNothing);
    await t.enterText(find.byKey(const Key('preset-search')), 'classic');
    await t.pump();
    expect(find.byKey(const Key('preset-tile-lib:classicneg')), findsOneWidget);
    expect(find.byKey(const Key('preset-tile-velvia')), findsNothing);

    await t.tap(find.byKey(const Key('preset-tile-lib:classicneg')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Classic Neg'), findsWidgets);
    await t.drag(find.byKey(const Key('strength')), const Offset(-120, 0));
    await t.pump();
    expect(store.strengthOf('lib:classicneg'), lessThan(1.0));
    await t.tap(find.byKey(const Key('fav')));
    await t.pump();
    expect(store.isFav('lib:classicneg'), isTrue);

    // customize: built-ins are never overwritten, the result is a new preset
    await t.tap(find.byKey(const Key('customize')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(tester(t).saveNew.onPressed, isNull); // nothing changed yet
    await t.tap(find.text('Tone'));
    await t.pump();
    await t.drag(find.descendant(of: find.byType(PresetEditScreen), matching: find.byType(Slider)).first, const Offset(100, 0));
    await t.pump();
    await t.tap(find.byKey(const Key('save-new')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(find.byKey(const Key('name-field')), 'My neg');
    await t.tap(find.byKey(const Key('name-ok')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final mine = store.list(filter: 'Mine');
    expect(mine.single.name, 'My neg');
    expect(store.byId('lib:classicneg')!.look, isNot(mine.single.look));
  });

  testWidgets('presets tab: preview on my own photo, quick-save applies the preset', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('mp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/p.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 80, height: 60)..clear(img.ColorRgb8(200, 150, 100))));
    final saver = _Saver();
    final looks = LookStore();
    final store = PresetStore(looks);
    await t.pumpWidget(CharmCamApp(
      link: MockCameraLink(latency: Duration.zero),
      transferFactory: (l) => TransferController(
          link: l, joiner: NoopWifiJoiner(), saver: _Saver(), sourceFactory: MockPhotoSource.new),
      looks: looks,
      presets: store,
      picker: _Picker(f.path),
      saver: saver,
    ));
    await t.tap(find.byKey(const Key('tab-presets')));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byKey(const Key('psample-Bright')), const Offset(-200, 0)); // chips scroll
    await t.pump();
    await t.tap(find.byKey(const Key('psample-photo')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('filter-Ilford')));
    await t.pump();
    await t.tap(find.byKey(const Key('quick-save-hp5')));
    for (var i = 0; i < 50 && saver.saved.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }
    expect(saver.saved.length, 1);
    final p = img.decodeJpg(saver.saved.single)!.getPixel(5, 5);
    expect((p.r - p.b).abs(), lessThan(12)); // Ilford HP5 is black & white
    expect(store.stat('hp5').uses, 1);
  });
}

({FilledButton saveNew}) tester(WidgetTester t) =>
    (saveNew: t.widget<FilledButton>(find.byKey(const Key('save-new'))));
