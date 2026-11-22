import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../protocol.dart';
import 'presets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.link});
  final CameraLink link;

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
            LinkState.connected => _Connected(link: link),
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
  const _Connected({required this.link});
  final CameraLink link;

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
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in link.films)
          ChoiceChip(
            key: Key('film-$f'),
            label: Text(f),
            selected: s.film == f,
            onSelected: s.digital ? null : (_) => link.command('film:$f'),
          ),
      ]),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        key: const Key('edit-presets'),
        icon: const Icon(Icons.tune),
        label: const Text('Edit film presets'),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => PresetsScreen(link: link))),
      ),
      const SizedBox(height: 8),
      _WifiTile(link: link),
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

class _WifiTile extends StatelessWidget {
  const _WifiTile({required this.link});
  final CameraLink link;

  @override
  Widget build(BuildContext context) {
    final on = link.status.wifi;
    return Card(
      child: ListTile(
        key: const Key('wifi'),
        leading: Icon(on ? Icons.wifi : Icons.wifi_off),
        title: Text(on ? 'Hotspot on' : 'Transfer photos'),
        subtitle: Text(on ? 'Tap to see the one-time password' : 'Starts the camera hotspot'),
        trailing: on
            ? TextButton(onPressed: () => link.command('wifi:0'), child: const Text('Stop'))
            : null,
        onTap: () async {
          if (!on) await link.command('wifi:1');
          final creds = await link.readWifi();
          if (!context.mounted || creds == null) return;
          await showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('Join this network'),
              content: SelectableText('SSID: ${creds.ssid}\nPassword: ${creds.pass}\n\nThen open http://192.168.4.1'),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
            ),
          );
        },
      ),
    );
  }
}
