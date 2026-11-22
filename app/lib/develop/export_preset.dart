import 'dart:io';
import '../look/develop.dart';
import '../presets/preset.dart';
import '../presets/preset_store.dart';
import '../transfer/photo_saver.dart';
import 'export_history.dart';

/// Develops the photo at [path] with [preset] at [strength], saves it to the
/// gallery and records it (history + preset usage). Returns a user message.
Future<String> exportWithPreset({
  required String path,
  required Preset preset,
  required double strength,
  required PresetStore store,
  required PhotoSaver saver,
  ExportHistory? history,
}) async {
  try {
    final out = await developImage(await File(path).readAsBytes(), preset.look, strength: strength);
    if (out == null) throw 'Could not process the photo';
    await saver.save(out, 'charm_${DateTime.now().millisecondsSinceEpoch}');
    await history?.add(out, preset: preset.name, strength: strength, edited: false);
    await store.recordUse(preset.id, strength: strength);
    return 'Saved "${preset.name}" ${(strength * 100).round()}% to the gallery';
  } catch (e) {
    return 'Export failed: $e';
  }
}
