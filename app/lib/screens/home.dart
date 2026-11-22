import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../protocol.dart';
import '../transfer/transfer_controller.dart';
import '../look/film_strip.dart';
import '../look/look_store.dart';
import '../look/samples.dart';
import 'presets.dart';
import 'transfer.dart';

typedef TransferFactory = TransferController Function(CameraLink link);

class HomeScreen extends StatelessWidget {
  HomeScreen({super.key, required this.link, required this.transferFactory, required this.looks});
  final LookStore looks;
  final CameraLink link;
  final library = SampleLibrary();
  final TransferFactory transferFactory;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Charm-Cam'), actions: [
            if (link.state == LinkState.connected)
              IconButton(
                key: const Key('disconnect'),
                tooltip: 'Disconnect',
                icon: const Icon(Icons.bluetooth_disabled),
                onPressed: link.disconnect,
              ),
          ]),
          body: switch (link.state) {
            LinkState.connected => _Connected(link: link, transferFactory: transferFactory, library: library, looks: looks),
            LinkState.connecting => const Center(child: CircularProgressIndicator()),
            LinkState.disconnected => _Disconnected(link: link),
          },
        ),
      );
}

class _Disconnected extends StatelessWidget {
  const _Disconnected({required this.link});
  final CameraLink link;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.photo_camera_outlined, size: 72),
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
  const _Connected({required this.link, required this.transferFactory, required this.library, required this.looks});
  final LookStore looks;
  final CameraLink link;
  final SampleLibrary library;
  final TransferFactory transferFactory;

  @override
  Widget build(BuildContext context) {
    final s = link.status;
    final err = resultText(s.res);
    return ListView(padding: const EdgeInsets.all(16), children: [
      _StatusCard(s: s),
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
        presets: link.presets,
        selectedId: s.film.isEmpty ? null : s.film,
        enabled: !s.digital,
        onTap: (id) => link.command('film:$id'),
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

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.s});
  final CamStatus s;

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
    return Card(
      child: ListTile(
        key: const Key('status'),
        leading: const Icon(Icons.bluetooth_connected),
        title: Text(line),
        subtitle: Text('Flash ${s.flash ? 'on' : 'off'} · Wi-Fi ${s.wifi ? 'on' : 'off'}'),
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
