import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/screens/camera_log.dart';
import 'package:charm_cam_app/screens/camera_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _OldCamera extends MockCameraLink {
  _OldCamera() : super(latency: Duration.zero);
  @override
  Future<String> fetchLog() => throw UnsupportedError('old');
}

void main() {
  testWidgets('camera settings -> camera log shows the lines', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    await t.runAsync(link.connect);
    await t.pumpWidget(MaterialApp(home: CameraSettingsScreen(link: link, firmware: Future.value(null))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('camera-log')));
    await t.tap(find.byKey(const Key('camera-log')));
    await t.pumpAndSettle();
    final text = t.widget<SelectableText>(find.byKey(const Key('log-text'))).data!;
    expect(text, contains('Camera initialised OK'));
    expect(text.split('\n').first, startsWith('[0:01]'));
  });

  testWidgets('older firmware: says to update', (t) async {
    final link = _OldCamera();
    await t.runAsync(link.connect);
    await t.pumpWidget(MaterialApp(home: CameraLogScreen(link: link)));
    await t.pumpAndSettle();
    expect(find.textContaining('1.7.2'), findsOneWidget);
  });
}
