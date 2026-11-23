import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../films_data.dart';
import '../protocol.dart';
import '../transfer/transfer_controller.dart';
import '../look/film_strip.dart';
import '../transfer/photo_album.dart';
import '../transfer/sync_controller.dart';
import 'gallery.dart';
import '../develop/develop_tab.dart';
import '../develop/export_history.dart';
import '../store/catalog.dart';
import '../develop/photo_picker.dart';
import '../look/look_store.dart';
import '../presets/preset_store.dart';
import '../presets/presets_tab.dart';
import '../transfer/photo_saver.dart';
import '../ui/brand.dart';
import '../look/samples.dart';
import 'presets.dart';
import 'transfer.dart';

typedef TransferFactory = TransferController Function(CameraLink link);

class HomeScreen extends StatefulWidget {
  const HomeScreen({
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
  });
  final PhotoAlbum? album;
  final SyncController? sync;
  final CatalogRepo? catalog;
  final ExportHistory? history;
  final CameraLink link;
  final TransferFactory transferFactory;
  final LookStore looks;
  final PresetStore presets;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final library = SampleLibrary();
  int tab = 0;

  CameraLink get link => widget.link;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const BrandTitle(),
            actions: [
              if (tab == 0 && link.state == LinkState.connected)
                IconButton(
                  key: const Key('disconnect'),
                  tooltip: 'Disconnect',
                  icon: const Icon(Icons.bluetooth_disabled),
                  onPressed: link.disconnect,
                ),
            ],
          ),
          body: IndexedStack(index: tab, children: [
            switch (link.state) {
              LinkState.connected => _Connected(
                  link: link, transferFactory: widget.transferFactory, library: library, looks: widget.looks, presets: widget.presets, sync: widget.sync),
              LinkState.connecting => Center(
                  child: ApertureLoader(
                      key: const Key('connecting'),
                      label: link.reconnecting ? 'Reconnecting…' : 'Looking for the camera…')),
              LinkState.disconnected => _Disconnected(link: link),
            },
            GalleryTab(
                link: link,
                album: widget.album ?? MemoryAlbum(),
                sync: widget.sync,
                presets: widget.presets,
                saver: widget.saver,
                picker: widget.picker,
                history: widget.history),
            PresetsTab(presets: widget.presets, library: library, picker: widget.picker, saver: widget.saver, history: widget.history, catalog: widget.catalog),
            DevelopTab(presets: widget.presets, picker: widget.picker, saver: widget.saver, history: widget.history),
          ]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(key: Key('tab-camera'), icon: Icon(Icons.photo_camera_outlined), selectedIcon: Icon(Icons.photo_camera), label: 'Camera'),
              NavigationDestination(key: Key('tab-gallery'), icon: Icon(Icons.photo_library_outlined), selectedIcon: Icon(Icons.photo_library), label: 'Gallery'),
              NavigationDestination(key: Key('tab-presets'), icon: Icon(Icons.filter_vintage_outlined), selectedIcon: Icon(Icons.filter_vintage), label: 'Presets'),
              NavigationDestination(key: Key('tab-develop'), icon: Icon(Icons.auto_fix_normal_outlined), selectedIcon: Icon(Icons.auto_fix_high), label: 'Develop'),
            ],
          ),
        ),
      );
}

/// Pick a photo from the phone and develop it with any film look. No camera needed.
class _Disconnected extends StatelessWidget {
  const _Disconnected({required this.link});
  final CameraLink link;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ApertureMark(size: 72),
            const SizedBox(height: 16),
            const Text('Not connected', style: TextStyle(fontSize: 20)),
            const SizedBox(height: 8),
            const Text(
              'First time: hold the camera\'s Wi-Fi button for 6 s to open the pairing window, then connect.',
              textAlign: TextAlign.center,
            ),
            if (link.lastError != null) ...[
              const SizedBox(height: 12),
              Text(link.lastError!,
                  key: const Key('connect-error'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('connect'),
              icon: const Icon(Icons.bluetooth_searching),
              label: const Text('Connect'),
              onPressed: link.connect,
            ),
          ]),
        ),
      );
}

String resultText(CmdResult r) => switch (r) {
      CmdResult.ok => '',
      CmdResult.blocked => 'Not allowed right now (e.g. roll in progress — develop first)',
      CmdResult.bad => 'Camera rejected the request',
      CmdResult.fail => 'Camera failed to do it',
    };

class _Connected extends StatelessWidget {
  const _Connected({required this.link, required this.transferFactory, required this.library, required this.looks, required this.presets, this.sync});
  final SyncController? sync;
  final LookStore looks;
  final PresetStore presets;
  final CameraLink link;
  final SampleLibrary library;
  final TransferFactory transferFactory;

  @override
  Widget build(BuildContext context) {
    final s = link.status;
    final err = resultText(s.res);
    return ListView(padding: const EdgeInsets.all(16), children: [
      _StatusCard(s: s, link: link),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(err, key: const Key('error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            key: const Key('shutter'),
            icon: const Icon(Icons.camera),
            label: const Text('Shutter'),
            onPressed: () => link.command('cap'),
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          key: const Key('develop'),
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('Develop'),
          onPressed: s.digital ? null : () => link.command('dev'),
        ),
      ]),
      const SizedBox(height: 8),
      SwitchListTile(
        key: const Key('mode'),
        title: const Text('Digital mode'),
        subtitle: const Text('Off = analog roll of 36'),
        value: s.digital,
        onChanged: (v) => link.command(v ? 'mode:digital' : 'mode:analog'),
      ),
      SwitchListTile(
        key: const Key('flash'),
        title: const Text('Flash'),
        value: s.flash,
        onChanged: (v) => link.command(v ? 'flash:1' : 'flash:0'),
      ),
      SwitchListTile(
        key: const Key('flat'),
        title: const Text('Flat mode'),
        subtitle: const Text('Camera sends a soft neutral image; the phone applies the whole look'),
        value: s.flat,
        onChanged: (v) => link.command(v ? 'flat:1' : 'flat:0'),
      ),
      if (s.sizeMax.isNotEmpty) _SizePicker(status: s, link: link),
      if (sync != null) _SyncTile(sync: sync!),
      const Divider(),
      Text('Film', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      ListenableBuilder(
        listenable: looks,
        builder: (_, _) => FilmStrip(
        looks: looks.custom,
        library: library,
        sample: samples.first,
        films: link.films,
        presets: s.flat ? [for (final _ in link.presets) flatSensor] : link.presets,
        selectedId: s.film.isEmpty ? null : s.film,
        enabled: true,
        onTap: (id) {
          presets.recordUse(id);
          link.command('film:$id');
        },
      )),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        key: const Key('edit-presets'),
        icon: const Icon(Icons.tune),
        label: const Text('Edit film presets'),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => PresetsScreen(link: link, library: library, looks: looks))),
      ),
      const SizedBox(height: 8),
      _TransferTile(link: link, factory: transferFactory),
    ]);
  }
}

/// Photo size chips, up to the largest the camera can hold (a board without PSRAM stops at 800x600).
/// Auto-sync switch + what it is doing right now.
class _SyncTile extends StatelessWidget {
  const _SyncTile({required this.sync});
  final SyncController sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: sync,
        builder: (_, _) => SwitchListTile(
          key: const Key('autosync'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-sync photos'),
          subtitle: Text(sync.line ?? 'New photos go to the gallery over Bluetooth'),
          value: sync.enabled,
          onChanged: sync.setEnabled,
        ),
      );
}

class _SizePicker extends StatelessWidget {
  const _SizePicker({required this.status, required this.link});
  final CamStatus status;
  final CameraLink link;

  @override
  Widget build(BuildContext context) {
    final max = photoSizes.indexWhere((p) => p.id == status.sizeMax);
    final sizes = max < 0 ? const <({String id, int w, int h})>[] : photoSizes.sublist(0, max + 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Photo size'),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final p in sizes)
            ChoiceChip(
              key: Key('size-${p.id}'),
              label: Text('${p.w}×${p.h}'),
              selected: status.size == p.id,
              onSelected: status.wifi || status.size == p.id ? null : (_) => link.command('size:${p.id}'),
            ),
        ]),
        if (status.wifi) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Not while Wi-Fi is on', style: TextStyle(fontSize: 12))),
      ]),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.s, required this.link});
  final CamStatus s;
  final CameraLink link;

  /// Which film is loaded and whether its sensor preset is still the factory one.
  ({String name, String preset, String detail}) _film() {
    final id = s.digital && s.film.isEmpty ? 'natural' : s.film;
    final info = factoryFilms.where((f) => f.id == id).firstOrNull;
    final i = link.films.indexOf(id);
    if (info == null || i < 0 || i >= link.presets.length) return (name: id, preset: '', detail: '');
    final cur = link.presets[i], fac = info.factory;
    if (cur == fac) return (name: info.name, preset: 'Factory preset', detail: _fmt(cur));
    final diff = <String>[
      if (cur.brightness != fac.brightness) 'brightness ${_sg(cur.brightness)}',
      if (cur.saturation != fac.saturation) 'saturation ${_sg(cur.saturation)}',
      if (cur.contrast != fac.contrast) 'contrast ${_sg(cur.contrast)}',
      if (cur.effect != fac.effect) 'effect ${effectNames[cur.effect]}',
      if (cur.wb != fac.wb) 'WB ${wbNames[cur.wb]}',
      if (cur.ae != fac.ae) 'AE ${_sg(cur.ae)}',
      if (cur.gain != fac.gain) 'gain ${cur.gain < 0 ? 'default' : '${2 << cur.gain}x'}',
    ];
    return (name: info.name, preset: 'Custom preset', detail: 'Changed: ${diff.join(', ')}');
  }

  static String _sg(int v) => v > 0 ? '+$v' : '$v';
  static String _fmt(FilmParams p) =>
      'B ${_sg(p.brightness)} · S ${_sg(p.saturation)} · C ${_sg(p.contrast)} · ${effectNames[p.effect]} · WB ${wbNames[p.wb]}';

  @override
  Widget build(BuildContext context) {
    final String line;
    if (s.digital) {
      line = 'Digital · ${s.frames} photos';
    } else if (s.film.isEmpty) {
      line = 'No film loaded';
    } else {
      line = '${s.film} · ${s.frames}/${s.total}${s.developed ? ' · developed' : ''}';
    }
    final f = _film();
    return Card(
      child: ListTile(
        key: const Key('status'),
        leading: const Icon(Icons.bluetooth_connected),
        title: Text(line),
        isThreeLine: true,
        subtitle: Text([
          if (s.digital || s.film.isNotEmpty)
            s.flat
                ? '${f.name}: Flat mode (sensor preset bypassed)'
                : '${f.name}: ${f.preset}${f.detail.isEmpty ? '' : '\n${f.detail}'}',
          'Flash ${s.flash ? 'on' : 'off'} · Wi-Fi ${s.wifi ? 'on' : 'off'}',
        ].join('\n')),
      ),
    );
  }
}

class _TransferTile extends StatelessWidget {
  const _TransferTile({required this.link, required this.factory});
  final CameraLink link;
  final TransferFactory factory;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          key: const Key('transfer'),
          leading: Icon(link.status.wifi ? Icons.wifi : Icons.photo_library_outlined),
          title: const Text('Get photos'),
          subtitle: const Text('Joins the camera hotspot and saves photos to the gallery'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => TransferScreen(controller: factory(link)))),
        ),
      );
}
