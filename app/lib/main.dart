import 'package:flutter/material.dart';
import 'link/camera_link.dart';
import 'link/mock_camera.dart';
import 'screens/home.dart';

void main() => runApp(CharmCamApp(link: MockCameraLink()));

class CharmCamApp extends StatelessWidget {
  const CharmCamApp({super.key, required this.link});
  final CameraLink link;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Charm-Cam',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFB5651D),
          useMaterial3: true,
        ),
        home: HomeScreen(link: link),
      );
}
