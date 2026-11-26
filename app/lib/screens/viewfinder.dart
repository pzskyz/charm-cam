import 'package:flutter/material.dart';
import '../transfer/live_view.dart';

/// Live picture from the camera over its hotspot, with the shutter (over BLE), and a way to hand the
/// stream to a computer as a webcam.
class ViewfinderScreen extends StatefulWidget {
  const ViewfinderScreen({super.key, required this.controller});
  final LiveViewController controller;
  @override
  State<ViewfinderScreen> createState() => _ViewfinderScreenState();
}

class _ViewfinderScreenState extends State<ViewfinderScreen> {
  LiveViewController get c => widget.controller;
  /// The sensor is mounted on its side (photos carry an EXIF rotation): turn the picture like them.
  int turns = 1;

  @override
  void initState() {
    super.initState();
    c.start();
  }

  @override
  void dispose() {
    c.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([c, c.link]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Text('Live view'),
            actions: [
              if (c.phase == LivePhase.live)
                IconButton(
                  key: const Key('lv-rotate'),
                  tooltip: 'Rotate',
                  icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                  onPressed: () => setState(() => turns = (turns + 1) % 4),
                ),
            ],
          ),
          body: switch (c.phase) {
            LivePhase.idle || LivePhase.joining => Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(c.step, key: const Key('lv-step')),
                ]),
              ),
            LivePhase.failed => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(c.error ?? 'Failed', key: const Key('lv-error'), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(key: const Key('lv-retry'), onPressed: c.start, child: const Text('Try again')),
                  ]),
                ),
              ),
            LivePhase.webcam => _Webcam(c: c),
            LivePhase.live => _Live(c: c, turns: turns),
          },
        ),
      );
}

class _Live extends StatelessWidget {
  const _Live({required this.c, required this.turns});
  final LiveViewController c;
  final int turns;

  @override
  Widget build(BuildContext context) {
    final f = c.frame;
    return Column(children: [
      Expanded(
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: f == null
              ? const CircularProgressIndicator()
              : RotatedBox(
                  quarterTurns: turns,
                  child: Image.memory(f, key: const Key('lv-frame'), gaplessPlayback: true, fit: BoxFit.contain),
                ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Row(children: [
          Text('${c.fps.toStringAsFixed(0)} fps', key: const Key('lv-fps')),
          const Spacer(),
          for (final s in const ['qvga', 'vga', 'svga'])
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                key: Key('lv-size-$s'),
                label: Text(s.toUpperCase()),
                visualDensity: VisualDensity.compact,
                selected: c.size == s,
                onSelected: c.size == s ? null : (_) => c.setSize(s),
              ),
            ),
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                key: const Key('lv-shutter'),
                icon: const Icon(Icons.camera),
                label: const Text('Shutter'),
                onPressed: () => c.link.command('cap'),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              key: const Key('lv-webcam'),
              icon: const Icon(Icons.computer),
              label: const Text('Webcam'),
              onPressed: c.handOver,
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _Webcam extends StatelessWidget {
  const _Webcam({required this.c});
  final LiveViewController c;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const Icon(Icons.computer, size: 56),
        const SizedBox(height: 12),
        Text('Use the camera as a webcam', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        SelectableText.rich(
          key: const Key('lv-webcam-info'),
          TextSpan(children: [
            const TextSpan(text: '1. On the computer, join the Wi-Fi\n   '),
            TextSpan(text: c.ssid, style: const TextStyle(fontWeight: FontWeight.bold)),
            const TextSpan(text: '\n   password '),
            TextSpan(text: c.pass, style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace')),
            const TextSpan(text: '\n\n2. Open '),
            TextSpan(text: c.pageUrl, style: const TextStyle(fontWeight: FontWeight.bold)),
            const TextSpan(text: ' in a browser.\n\n3. For video calls: in OBS add a Media Source (untick "Local file") with '),
            TextSpan(text: c.streamUrl, style: const TextStyle(fontWeight: FontWeight.bold)),
            const TextSpan(text: ', rotate it (Transform), then Start Virtual Camera. '
                'On Linux, ffmpeg can feed it into v4l2loopback instead.'),
          ]),
        ),
        const SizedBox(height: 16),
        const Text('One viewer at a time. The hotspot stays on while someone watches and switches itself off '
            '5 minutes after the last one. It uses about 1 W: keep the camera on USB power for long calls.',
            style: TextStyle(fontSize: 12)),
        const SizedBox(height: 16),
        FilledButton.tonal(key: const Key('lv-back'), onPressed: c.start, child: const Text('Watch on the phone again')),
      ]);
}
