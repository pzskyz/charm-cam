import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/link/xfer.dart';
import 'package:charm_cam_app/transfer/download_log.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Saver implements PhotoSaver {
  final names = <String>[];
  @override
  Future<void> save(Uint8List jpeg, String name) async => names.add(name);
}

List<int> _u32(int v) => [v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255];

/// What the firmware sends for [data]: HEAD, DATA..., END.
List<List<int>> _packets(List<int> data, {int pay = 10, int? badCrc, bool skip = false}) {
  final out = <List<int>>[
    [1, 0, 0, ..._u32(data.length)]
  ];
  var seq = 0, crc = 0;
  for (var i = 0; i < data.length; i += pay) {
    final chunk = data.sublist(i, i + pay > data.length ? data.length : i + pay);
    crc = Crc32.update(crc, chunk);
    if (!(skip && seq == 1)) out.add([0, seq & 255, seq >> 8, ...chunk]);
    seq++;
  }
  out.add([2, seq & 255, seq >> 8, ..._u32(badCrc ?? crc), ..._u32(data.length)]);
  return out;
}

void main() {
  test('crc32 matches the zlib check value', () {
    expect(Crc32.of('123456789'.codeUnits), 0xCBF43926);
    expect(Crc32.update(Crc32.of('1234'.codeUnits), '56789'.codeUnits), 0xCBF43926);
  });

  test('assembler puts a stream together and reports progress', () {
    final data = List.generate(95, (i) => i * 3 & 255);
    final seen = <int>[];
    final a = XferAssembler(onProgress: (g, t) => seen.add(g));
    for (final p in _packets(data)) {
      a.add(p);
    }
    expect(a.done, isTrue);
    expect(a.bytes, data);
    expect(a.total, 95);
    expect(seen.last, 95);
  });

  test('assembler rejects a lost packet, a bad checksum and a camera error', () {
    final data = List.generate(50, (i) => i);
    expect(() {
      final a = XferAssembler();
      for (final p in _packets(data, skip: true)) {
        a.add(p);
      }
    }, throwsA(isA<XferException>()));
    expect(() {
      final a = XferAssembler();
      for (final p in _packets(data, badCrc: 1234)) {
        a.add(p);
      }
    }, throwsA(isA<XferException>()));
    expect(() => XferAssembler().add([3, 0, 0, 1]), throwsA(isA<XferException>()));
  });

  test('assembler counts past 65535 packets (seq wraps)', () {
    final a = XferAssembler();
    a.add([1, 0, 0, ..._u32(0xFFFFFFFF)]);
    var crc = 0;
    for (var i = 0; i < 70000; i++) {
      a.add([0, i & 255, (i >> 8) & 255, 7]);
      crc = Crc32.update(crc, [7]);
    }
    a.add([2, 0, 0, ..._u32(crc), ..._u32(70000)]);
    expect(a.done, isTrue);
  });

  test('a failed fetch is retried by itself, without a new photo', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = _FlakyLink();
    final saver = _Saver();
    final sync = SyncController(
        link: link, saver: saver, log: DownloadLog(prefs), prefs: prefs,
        retryDelay: Duration.zero, pausedRetry: const Duration(milliseconds: 50))
      ..start();
    await link.connect();
    await link.command('mode:digital');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    link.failures = 3;   // the fetch, then the list after it, then once more
    await link.command('cap');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(saver.names, isEmpty);
    expect(sync.line, startsWith('Sync paused'));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(saver.names, ['digital_1']);
    expect(sync.error, isNull);
    sync.dispose();
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

  test('every new digital photo reaches the gallery, once', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero);
    final saver = _Saver();
    final log = DownloadLog(prefs);
    final sync = SyncController(link: link, saver: saver, log: log, prefs: prefs, retryDelay: Duration.zero)..start();
    await link.connect();
    await link.command('mode:digital');
    await settle();
    await link.command('cap');
    await link.command('cap');
    await settle();
    expect(saver.names, ['digital_1', 'digital_2']);
    expect(log.has(PhotoRef('', 'digital_2.jpg', link.photos['digital_2.jpg']!.length)), isTrue);
    expect(sync.line, contains('2 new photos'));
    sync.dispose();
  });

  test('photos taken while the app was away follow on connect, older ones do not', () async {
    SharedPreferences.setMockInitialValues({'sync.base': 2});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero)..addPhotos(5); // digital_1..5
    final saver = _Saver();
    final sync = SyncController(link: link, saver: saver, log: DownloadLog(prefs), prefs: prefs, retryDelay: Duration.zero)..start();
    await link.connect();
    await settle();
    expect(saver.names, ['digital_3', 'digital_4', 'digital_5']);
    sync.dispose();
  });

  test('first run only syncs what is taken from now on; the switch turns it off', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = MockCameraLink(latency: Duration.zero)..addPhotos(4);
    final saver = _Saver();
    final sync = SyncController(link: link, saver: saver, log: DownloadLog(prefs), prefs: prefs, retryDelay: Duration.zero)..start();
    await link.connect();
    await link.command('mode:digital');
    await settle();
    expect(saver.names, isEmpty);
    expect(prefs.getInt('sync.base'), 4);
    await link.command('cap');
    await settle();
    expect(saver.names, ['digital_5']);
    await sync.setEnabled(false);
    await link.command('cap');
    await settle();
    expect(saver.names, ['digital_5']);
    expect(prefs.getBool('sync.on'), isFalse);
    sync.dispose();
  });
}

/// The camera stops answering [failures] times (busy taking a photo), then works again.
class _FlakyLink extends MockCameraLink {
  _FlakyLink() : super(latency: Duration.zero);
  int failures = 0;

  @override
  Future<List<PhotoRef>> listPhotos() async {
    if (failures > 0) {
      failures--;
      throw 'The camera stopped answering';
    }
    return super.listPhotos();
  }

  @override
  Future<Uint8List> fetchPhoto(String name, {void Function(int got, int? total)? onProgress}) async {
    if (failures > 0) {
      failures--;
      throw 'The camera stopped answering';
    }
    return super.fetchPhoto(name, onProgress: onProgress);
  }
}
