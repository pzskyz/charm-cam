import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'link/ble_camera.dart';
import 'link/camera_link.dart';
import 'link/mock_camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'develop/photo_picker.dart';
import 'look/date_stamp.dart';
import 'look/frames.dart';
import 'look/look_store.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'develop/export_history.dart';
import 'presets/preset_store.dart';
import 'store/catalog.dart';
import 'store/roll_journal.dart';
import 'transfer/download_log.dart';
import 'transfer/geotag.dart';
import 'transfer/live_view.dart';
import 'transfer/shot_feedback.dart';
import 'transfer/burst_gif.dart';
import 'transfer/photo_album.dart';
import 'transfer/sync_controller.dart';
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
  final prefs = await SharedPreferences.getInstance();
  final looks = LookStore(prefs);
  final presets = PresetStore(looks, prefs);
  final docs = await getApplicationDocumentsDirectory();
  final catalog = CatalogRepo(HttpCatalogSource(), prefs);
  final downloads = DownloadLog(prefs);
  final stamp = DateStampPref(prefs);
  final frame = FramePref(prefs);
  final journal = RollJournal(prefs);
  final geotag = GeotagPref(AndroidLocation(), prefs);
  final history = ExportHistory(Directory('${docs.path}/exports'), prefs);
  final CameraLink link = _useMock ? MockCameraLink() : BleCameraLink(prefs: prefs);
  final memory = MemoryAlbum(); // mock mode: what is "saved" shows up in the Gallery tab
  final PhotoAlbum album = _useMock ? memory : AndroidPhotoAlbum();
  final sync = SyncController(
      link: link, saver: _useMock ? memory : GallerySaver(), log: downloads, lookOf: looks.lookOf, prefs: prefs, stamp: stamp, geotag: _useMock ? null : geotag, frame: frame)
    ..start();
  journal.attach(link);
  final feedback = ShotFeedback(prefs)..attach(link);
  final burst = BurstGif(saver: _useMock ? memory : GallerySaver())..attach(link);
  if (!_useMock) {
    link.autoConnect();
    AppLifecycleListener(onResume: link.autoConnect);
  }
  runApp(_useMock
    ? CharmCamApp(
        looks: looks,
        presets: presets,
        history: history,
        catalog: catalog,
        link: link,
        sync: sync,
        album: album,
        transferFactory: (l) => TransferController(
            link: l, joiner: NoopWifiJoiner(), saver: _NoopSaver(), sourceFactory: MockPhotoSource.new, lookOf: looks.lookOf, stamp: stamp, journal: journal, frame: frame),
        journal: journal,
        feedback: feedback,
        burst: burst,
        liveFactory: (l) => LiveViewController(link: l, joiner: NoopWifiJoiner(), open: mockLiveStream),
      )
    : CharmCamApp(
        looks: looks,
        presets: presets,
        history: history,
        catalog: catalog,
        link: link,
        sync: sync,
        album: album,
        transferFactory: (l) => TransferController(
            link: l, joiner: AndroidWifiJoiner(), saver: GallerySaver(), sourceFactory: HttpPhotoSource.new, lookOf: looks.lookOf, downloaded: downloads, stamp: stamp, geotag: geotag, journal: journal, frame: frame),
        journal: journal,
        feedback: feedback,
        burst: burst,
      ));
}

class _NoopSaver implements PhotoSaver {
  @override
  Future<void> save(Uint8List jpeg, String name) async {}
}

class CharmCamApp extends StatelessWidget {
  const CharmCamApp._({
    super.key,
    required this.link,
    required this.transferFactory,
    required this.looks,
    required this.presets,
    required this.picker,
    required this.saver,
    this.history,
    this.catalog,
    this.sync,
    this.album,
    this.liveFactory,
    this.journal,
    this.feedback,
    this.burst,
  });
  final BurstGif? burst;
  final ShotFeedback? feedback;
  final RollJournal? journal;
  final PhotoAlbum? album;
  final SyncController? sync;
  final CatalogRepo? catalog;
  final ExportHistory? history;
  final LiveViewFactory? liveFactory;

  /// Stores, picker and saver default to in-memory / real ones (tests override them).
  factory CharmCamApp({
    Key? key,
    required CameraLink link,
    required TransferFactory transferFactory,
    LookStore? looks,
    PresetStore? presets,
    ExportHistory? history,
    CatalogRepo? catalog,
    SyncController? sync,
    PhotoAlbum? album,
    PhotoPicker? picker,
    PhotoSaver? saver,
    LiveViewFactory? liveFactory,
    RollJournal? journal,
    ShotFeedback? feedback,
    BurstGif? burst,
  }) {
    final l = looks ?? LookStore();
    return CharmCamApp._(
      key: key,
      link: link,
      transferFactory: transferFactory,
      looks: l,
      presets: presets ?? PresetStore(l),
      history: history,
      catalog: catalog,
      sync: sync,
      album: album,
      picker: picker ?? AndroidPhotoPicker(),
      saver: saver ?? GallerySaver(),
      liveFactory: liveFactory,
      journal: journal,
      feedback: feedback,
      burst: burst,
    );
  }
  final CameraLink link;
  final TransferFactory transferFactory;
  final LookStore looks;
  final PresetStore presets;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Charm-Cam',
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFB5651D),
          useMaterial3: true,
        ),
        home: HomeScreen(link: link, transferFactory: transferFactory, looks: looks, presets: presets, history: history, catalog: catalog, sync: sync, album: album, picker: picker, saver: saver, liveFactory: liveFactory, journal: journal, feedback: feedback, burst: burst),
      );
}
