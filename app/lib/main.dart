import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'link/ble_camera.dart';
import 'link/camera_link.dart';
import 'link/mock_camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'develop/photo_picker.dart';
import 'look/look_store.dart';
import 'screens/home.dart';
import 'transfer/photo_saver.dart';
import 'transfer/photo_source.dart';
import 'transfer/transfer_controller.dart';
import 'transfer/wifi_joiner.dart';

// flutter run --dart-define=MOCK=true  -> simulated camera, no hardware needed
const _useMock = bool.fromEnvironment('MOCK');

Future<void> main() async {
  // FlutterReactiveBle starts talking to the platform when it is created.
  WidgetsFlutterBinding.ensureInitialized();
  final looks = LookStore(await SharedPreferences.getInstance());
  runApp(_useMock
    ? CharmCamApp(
        looks: looks,
        link: MockCameraLink(),
        transferFactory: (l) => TransferController(
            link: l, joiner: NoopWifiJoiner(), saver: _NoopSaver(), sourceFactory: MockPhotoSource.new, lookOf: looks.lookOf),
      )
    : CharmCamApp(
        looks: looks,
        link: BleCameraLink(),
        transferFactory: (l) => TransferController(
            link: l, joiner: AndroidWifiJoiner(), saver: GallerySaver(), sourceFactory: HttpPhotoSource.new, lookOf: looks.lookOf),
      ));
}

class _NoopSaver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

class CharmCamApp extends StatelessWidget {
  CharmCamApp({
    super.key,
    required this.link,
    required this.transferFactory,
    LookStore? looks,
    PhotoPicker? picker,
    PhotoSaver? saver,
  })  : looks = looks ?? LookStore(),
        picker = picker ?? AndroidPhotoPicker(),
        saver = saver ?? GallerySaver();
  final CameraLink link;
  final TransferFactory transferFactory;
  final LookStore looks;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Charm-Cam',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFB5651D),
          useMaterial3: true,
        ),
        home: HomeScreen(link: link, transferFactory: transferFactory, looks: looks, picker: picker, saver: saver),
      );
}
