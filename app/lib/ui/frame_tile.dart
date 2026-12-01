import 'package:flutter/material.dart';
import '../look/frames.dart';

/// "Film frame": off, the film's own frame, or always one kind, for photos saved from the camera.
class FramePrefTile extends StatelessWidget {
  const FramePrefTile({super.key, required this.pref, this.tileKey = const Key('frame-pref')});
  final FramePref pref;
  final Key tileKey;

  static String label(String mode) => switch (mode) {
        'off' => 'Off',
        'film' => 'Match the film',
        _ => frameNames[FrameKind.values.where((k) => k.name == mode).firstOrNull ?? FrameKind.none] ?? mode,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: pref,
        builder: (context, _) => ListTile(
          key: tileKey,
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Film frame'),
          subtitle: Text(pref.mode == 'off'
              ? 'A retro border on photos saved from the camera'
              : 'Printed into every photo saved from the camera: no undo, like a real print'),
          trailing: DropdownButton<String>(
            key: Key('${(tileKey as ValueKey).value}-menu'),
            value: pref.mode,
            onChanged: (v) => v == null ? null : pref.mode = v,
            items: [
              for (final m in ['off', 'film', for (final k in FrameKind.values.skip(1)) k.name])
                DropdownMenuItem(value: m, child: Text(label(m), style: const TextStyle(fontSize: 13))),
            ],
          ),
        ),
      );
}
