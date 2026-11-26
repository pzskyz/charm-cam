import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/main.dart';
import 'package:charm_cam_app/transfer/live_view.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _part(List<int> jpg) =>
    [...'--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpg.length}\r\n\r\n'.codeUnits, ...jpg, 13, 10];

class _Joiner implements WifiJoiner {
  final log = <String>[];
  @override
  Future<void> join(String ssid, String pass) async => log.add('join $ssid');
  @override
  Future<void> leave() async => log.add('leave');
}

class _NoSave implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

void main() {
  test('parser: frames split across chunks, several in one chunk, a preamble', () {
    final p = MjpegParser();
    final a = [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9], b = [0xFF, 0xD8, 9, 0xFF, 0xD9];
    final all = [...'\r\n'.codeUnits, ..._part(a), ..._part(b), ..._part(a)];
    final got = <List<int>>[];
    for (var i = 0; i < all.length; i += 7) {
      got.addAll(p.add(all.sublist(i, i + 7 > all.length ? all.length : i + 7)));
    }
    expect(got, [a, b, a]);
    expect(MjpegParser().add([..._part(a), ..._part(b)]), [a, b]);
  });

  test('controller: hotspot, join, frames; webcam hand-over keeps the hotspot; close switches it off', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final joiner = _Joiner();
    final feed = StreamController<List<int>>();
    Uri? asked;
    final c = LiveViewController(link: link, joiner: joiner, open: (u) async {
      asked = u;
      return feed.stream;
    });
    await c.start();
    expect(c.phase, LivePhase.live);
    expect(link.status.wifi, isTrue);
    expect(asked.toString(), 'http://192.168.4.1:81/stream?size=vga');
    feed.add(_part([0xFF, 0xD8, 7, 0xFF, 0xD9]));
    await Future<void>.delayed(Duration.zero);
    expect(c.frame, [0xFF, 0xD8, 7, 0xFF, 0xD9]);

    await c.handOver();
    expect(c.phase, LivePhase.webcam);
    expect(joiner.log, ['join Charm-Cam', 'leave']);
    expect(link.status.wifi, isTrue);   // the computer uses it now
    expect(c.pass, isNotEmpty);
    await c.close();
    expect(link.status.wifi, isTrue);   // handed over: stays on, times out by itself

    final c2 = LiveViewController(link: link, joiner: joiner, open: (u) async => const Stream.empty());
    await c2.start();
    await c2.close();
    expect(link.status.wifi, isFalse);
  });

  test('older firmware: says to update, no hotspot', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    link.debugSetStatus(link.status.copyWith(firmware: '1.4.1'));
    final c = LiveViewController(link: link, joiner: NoopWifiJoiner(), open: mockLiveStream);
    await c.start();
    expect(c.error, contains('1.5.0'));
    expect(link.status.wifi, isFalse);
  });

  test('port not reachable at first: retried, then live', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    var tries = 0;
    final c = LiveViewController(link: link, joiner: NoopWifiJoiner(), open: (u) async {
      if (++tries < 3) throw const SocketException('Connection refused');
      return const Stream<List<int>>.empty();
    })..retryDelay = Duration.zero;
    await c.start();
    expect(tries, 3);
  });

  test('busy camera: the error is shown and the hotspot switched off', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final c = LiveViewController(link: link, joiner: NoopWifiJoiner(), open: (u) async => throw 'Someone else is watching');
    await c.start();
    expect((c.phase, c.error), (LivePhase.failed, 'Someone else is watching'));
    expect(link.status.wifi, isFalse);
  });

  testWidgets('camera tab: live view shows frames, shutter works, webcam info', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = MockCameraLink(latency: Duration.zero);
    LiveViewController? live;
    await t.pumpWidget(CharmCamApp(
      link: link,
      transferFactory: (l) =>
          TransferController(link: l, joiner: NoopWifiJoiner(), saver: _NoSave(), sourceFactory: MockPhotoSource.new),
      liveFactory: (l) => live = LiveViewController(link: l, joiner: NoopWifiJoiner(), open: mockLiveStream),
    ));
    await t.tap(find.byKey(const Key('connect')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('live-view')));
    await t.tap(find.byKey(const Key('live-view')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('lv-frame')), findsOneWidget);
    await t.tap(find.byKey(const Key('lv-shutter')));
    await t.pump(const Duration(milliseconds: 50));
    // (cancelling the frame stream completes in real time, not in the test's fake time)
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('lv-webcam')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(live!.phase, LivePhase.webcam);
    final info = t.widget<SelectableText>(find.byKey(const Key('lv-webcam-info')));
    expect(info.textSpan!.toPlainText(), allOf(contains('Charm-Cam'), contains('http://192.168.4.1:81/stream')));
    await t.pageBack();
    await t.pump(const Duration(milliseconds: 500));
    link.disconnect();   // the mock hotspot's own 2-min timeout timer
    await t.pump();
  });
}
