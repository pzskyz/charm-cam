import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../protocol.dart';
import '../transfer/firmware_update.dart';
import '../transfer/wifi_joiner.dart';
import 'camera_log.dart';

/// The detailed camera settings, kept off the main Camera tab: photo size, Flat mode and the idle power policy.
class CameraSettingsScreen extends StatelessWidget {
  const CameraSettingsScreen({super.key, required this.link, this.firmware, this.updateFactory});
  final CameraLink link;

  /// The firmware inside the app (resolves to null: none bundled, no update offered).
  /// Default: the app's assets.
  final Future<FirmwareBundle?>? firmware;
  final FirmwareUpdate Function(CameraLink link, FirmwareBundle fw)? updateFactory;

  static final Future<FirmwareBundle?> _bundled = FirmwareBundle.fromAssets();

  /// One line for the Camera tab.
  static String summary(CamStatus s) {
    String t(int v) => v == 0 ? 'never' : v < 60 ? '$v s' : '${v ~/ 60} min';
    final size = photoSizes.where((p) => p.id == s.size).firstOrNull;
    return [
      if (size != null) '${size.w}×${size.h}',
      if (s.expUs != null && s.quality > 0) qualityNames[s.quality],
      if (s.flat) 'Flat',
      if (s.idleSec >= 0) 'standby ${t(s.idleSec)}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) {
          final s = link.status;
          return Scaffold(
            appBar: AppBar(title: const Text('Camera settings')),
            body: link.state != LinkState.connected
                ? const Center(child: Text('Camera not connected'))
                : ListView(padding: const EdgeInsets.all(16), children: [
                    if (s.sizeMax.isNotEmpty) _SizePicker(status: s, link: link),
                    if (s.expUs != null) _QualityPicker(status: s, link: link),
                    SwitchListTile(
                      key: const Key('flat'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Flat mode'),
                      subtitle: const Text('Camera sends a soft neutral image; the phone applies the whole look'),
                      value: s.flat,
                      onChanged: (v) => link.command(v ? 'flat:1' : 'flat:0'),
                    ),
                    if (s.idleSec >= 0) ...[
                      const Divider(),
                      _PowerCard(status: s, link: link),
                    ],
                    const Divider(),
                    ListTile(
                      key: const Key('camera-log'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.article_outlined),
                      title: const Text('Camera log'),
                      subtitle: const Text('Recent messages from the camera, to copy into a bug report'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CameraLogScreen(link: link))),
                    ),
                    FutureBuilder<FirmwareBundle?>(
                      future: firmware ?? _bundled,
                      builder: (_, snap) => _FirmwareCard(link: link, bundle: snap.data, updateFactory: updateFactory),
                    ),
                  ]),
          );
        },
      );
}

/// Idle power policy: one timeout, then standby with the BLE link kept.
class _PowerCard extends StatelessWidget {
  const _PowerCard({required this.status, required this.link});
  final CamStatus status;
  final CameraLink link;

  static const _idle = [0, 5, 10, 30, 60, 300];

  static String _label(int s) => s == 0 ? 'Never' : s < 60 ? '$s s' : '${s ~/ 60} min';

  Widget _row(String title, String keyPrefix, List<int> options, int current, String cmd) {
    // A value set some other way (older app, web) still shows up as its own chip.
    final values = options.contains(current) ? options : ([...options, current]..sort());
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 8, bottom: 6), child: Text(title)),
      Wrap(spacing: 8, children: [
        for (final v in values)
          ChoiceChip(
            key: Key('$keyPrefix-$v'),
            label: Text(_label(v)),
            selected: current == v,
            onSelected: current == v ? null : (_) => link.command('$cmd:$v'),
          ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Power saving', style: Theme.of(context).textTheme.titleMedium),
          _row('Standby after', 'idle', _idle, status.idleSec, 'idle'),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
                'Standby turns the sensor off and slows the camera down; the phone stays connected. '
                'Wake, any command or any button brings it back at once; the first shot after it takes ~0.4 s longer. '
                'Nothing goes idle while Wi-Fi is on or a transfer runs. '
                'To save the battery for real, use the power switch.',
                style: TextStyle(fontSize: 12)),
          ),
        ]),
      );
}

/// JPEG quality: Fine is the best the sensor does reliably, Basic gives the smallest files.
class _QualityPicker extends StatelessWidget {
  const _QualityPicker({required this.status, required this.link});
  final CamStatus status;
  final CameraLink link;

  static const _hint = ['largest files, most detail', 'about 40% smaller', 'about 60% smaller, for many shots'];

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('JPEG quality'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (var i = 0; i < qualityNames.length; i++)
              ChoiceChip(
                key: Key('q-$i'),
                label: Text(qualityNames[i]),
                selected: status.quality == i,
                onSelected: status.quality == i ? null : (_) => link.command('q:$i'),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${qualityNames[status.quality.clamp(0, 2)]}: ${_hint[status.quality.clamp(0, 2)]}', style: const TextStyle(fontSize: 12)),
          ),
        ]),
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
      padding: const EdgeInsets.symmetric(vertical: 8),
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


/// Camera firmware version, and an update from the copy inside the app when that one is newer.
class _FirmwareCard extends StatefulWidget {
  const _FirmwareCard({required this.link, this.bundle, this.updateFactory});
  final CameraLink link;
  final FirmwareBundle? bundle;
  final FirmwareUpdate Function(CameraLink link, FirmwareBundle fw)? updateFactory;
  @override
  State<_FirmwareCard> createState() => _FirmwareCardState();
}

class _FirmwareCardState extends State<_FirmwareCard> {
  FirmwareUpdate? _run;

  @override
  void dispose() {
    _run?.dispose();
    super.dispose();
  }

  Future<void> _start(FirmwareBundle b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Update the camera to ${b.version}?'),
        content: const Text('The camera starts its hotspot, the phone joins it and sends the firmware (about a minute). '
            'The camera then restarts and the app reconnects. Keep the camera powered and close to the phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('fw-go'), onPressed: () => Navigator.pop(c, true), child: const Text('Update')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final u = (widget.updateFactory ?? (l, fw) => FirmwareUpdate(link: l, joiner: AndroidWifiJoiner(), bundle: fw))(widget.link, b);
    setState(() => _run = u);
    await u.run();
  }

  @override
  Widget build(BuildContext context) {
    final cam = widget.link.status.firmware;
    final b = widget.bundle;
    final newer = b != null && compareVersions(b.version, cam) > 0;
    final u = _run;
    return ListenableBuilder(
      listenable: u ?? widget.link,
      builder: (context, _) {
        final busy = u != null && (u.phase == FwPhase.joining || u.phase == FwPhase.uploading || u.phase == FwPhase.rebooting);
        final line = switch (u?.phase) {
          FwPhase.joining => 'Joining the camera hotspot…',
          FwPhase.uploading => 'Sending firmware… ${((u?.progress ?? 0) * 100).round()}%',
          FwPhase.rebooting => 'Camera is restarting…',
          FwPhase.done => 'Updated to ${b?.version}',
          FwPhase.failed => 'Update failed: ${u?.error}',
          _ => newer ? 'Version ${b.version} is available' : (b == null ? '' : 'Up to date'),
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            key: const Key('firmware'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.memory),
            title: Text('Camera firmware ${cam.isEmpty ? '(older, version unknown)' : cam}'),
            subtitle: line.isEmpty ? null : Text(line, key: const Key('fw-line')),
            trailing: newer && !busy && u?.phase != FwPhase.done
                ? FilledButton.tonal(key: const Key('fw-update'), onPressed: () => _start(b), child: const Text('Update'))
                : null,
          ),
          if (busy) LinearProgressIndicator(value: u.phase == FwPhase.uploading ? u.progress : null),
        ]);
      },
    );
  }
}
