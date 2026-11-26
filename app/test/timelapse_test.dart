import 'dart:typed_data';
import 'package:charm_cam_app/screens/timelapse.dart';
import 'package:charm_cam_app/transfer/photo_album.dart';
import 'package:charm_cam_app/transfer/video_maker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Maker implements VideoMaker {
  List<String>? uris;
  int? fps;
  @override
  Future<String> make(List<String> uris, {int fps = 10}) async {
    this.uris = uris;
    this.fps = fps;
    return 'timelapse_1.mp4';
  }
}

void main() {
  testWidgets('pick a range oldest first, choose fps, make the video', (t) async {
    final album = MemoryAlbum();
    final jpg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
    for (var i = 1; i <= 6; i++) {
      await album.save(jpg, 'digital_$i');   // newest ends up first in the album
    }
    final maker = _Maker();
    await t.pumpWidget(MaterialApp(home: TimelapseScreen(album: album, maker: maker)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tl-1')));
    await t.longPress(find.byKey(const Key('tl-4')));
    await t.pump();
    expect(find.text('4 photos · 0.4 s'), findsOneWidget);
    await t.tap(find.byKey(const Key('tl-fps-15')));
    await t.tap(find.byKey(const Key('tl-make')));
    await t.pumpAndSettle();
    expect(maker.fps, 15);
    // oldest first: digital_2 .. digital_5
    expect(maker.uris!.map((u) => u.split(':').last), ['digital_2.jpg', 'digital_3.jpg', 'digital_4.jpg', 'digital_5.jpg']);
    expect(find.textContaining('timelapse_1.mp4'), findsOneWidget);
  });
}
