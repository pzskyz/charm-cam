import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'link/ble_camera.dart';
import 'link/camera_link.dart';
import 'link/mock_camera.dart';
import 'screens/home.dart';
import 'transfer/photo_saver.dart';
import 'transfer/photo_source.dart';
import 'transfer/transfer_controller.dart';
import 'transfer/wifi_joiner.dart';

// flutter run --dart-define=MOCK=true  -> simulated camera, no hardware needed
const _useMock = bool.fromEnvironment('MOCK');

void main() {
  // FlutterReactiveBle starts talking to the platform when it is created.
  WidgetsFlutterBinding.ensureInitialized();
  runApp(_useMock
    ? CharmCamApp(
        link: MockCameraLink(),
        transferFactory: (l) => TransferController(
            link: l, joiner: NoopWifiJoiner(), saver: _NoopSaver(), sourceFactory: MockPhotoSource.new),
      )
    : CharmCamApp(
        link: BleCameraLink(),
        transferFactory: (l) => TransferController(
            link: l, joiner: AndroidWifiJoiner(), saver: GallerySaver(), sourceFactory: HttpPhotoSource.new),
      ));
}

class _NoopSaver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

class CharmCamApp extends StatelessWidget {
  const CharmCamApp({super.key, required this.link, required this.transferFactory});
  final CameraLink link;
  final TransferFactory transferFactory;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Charm-Cam',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFB5651D),
          useMaterial3: true,
        ),
        home: HomeScreen(link: link, transferFactory: transferFactory),
      );
}
