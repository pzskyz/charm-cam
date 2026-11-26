import 'dart:io';
import 'package:flutter/material.dart';
import '../presets/preset_store.dart';
import '../transfer/photo_saver.dart';
import '../ui/brand.dart';
import 'double_exposure_screen.dart';
import 'export_history.dart';
import 'photo_edit_screen.dart';
import 'photo_picker.dart';

String _ago(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 30) return '${d.inDays} d ago';
  return '${(d.inDays / 30).floor()} mo ago';
}

/// Pick any photo to develop, and the list of everything exported so far.
class DevelopTab extends StatefulWidget {
  const DevelopTab({super.key, required this.presets, required this.picker, required this.saver, this.history});
  final PresetStore presets;
  final PhotoPicker picker;
  final PhotoSaver saver;
  final ExportHistory? history;

  @override
  State<DevelopTab> createState() => _DevelopTabState();
}

class _DevelopTabState extends State<DevelopTab> {
  ExportHistory? get h => widget.history;

  @override
  void initState() {
    super.initState();
    h?.addListener(_r);
  }

  @override
  void dispose() {
    h?.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _choose() async {
    final path = await widget.picker.pick();
    if (path == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PhotoEditScreen(path: path, presets: widget.presets, saver: widget.saver, history: h, picker: widget.picker)));
  }

  @override
  Widget build(BuildContext context) {
    final list = h?.entries ?? const <ExportEntry>[];
    final choose = FilledButton.icon(
      key: const Key('choose-photo'),
      icon: const Icon(Icons.photo_library_outlined),
      label: const Text('Choose photo'),
      onPressed: _choose,
    );
    final dx = IconButton(
      key: const Key('double-exposure'),
      tooltip: 'Double exposure',
      icon: const Icon(Icons.join_full_outlined),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => DoubleExposureScreen(picker: widget.picker, saver: widget.saver))),
    );
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ApertureMark(size: 88),
            const SizedBox(height: 20),
            const Text('Develop any photo', style: TextStyle(fontSize: 20)),
            const SizedBox(height: 8),
            const Text(
              'Pick a photo, choose a look, export.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            choose,
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('double-exposure-big'),
              icon: const Icon(Icons.join_full_outlined),
              label: const Text('Double exposure'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => DoubleExposureScreen(picker: widget.picker, saver: widget.saver))),
            ),
          ]),
        ),
      );
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          Expanded(child: Text('Developed photos (${list.length})', style: Theme.of(context).textTheme.titleMedium)),
          dx,
          choose,
        ]),
      ),
      Expanded(
        child: GridView.builder(
          key: const Key('history-grid'),
          padding: const EdgeInsets.all(10),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 0.78),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final e = list[i];
            return InkWell(
              key: Key('history-${e.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ExportViewer(history: h!, entry: e, saver: widget.saver))),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: SizedBox(
                      width: double.infinity,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                        child: Image.file(File(h!.thumbPath(e)), fit: BoxFit.cover, cacheWidth: 360, errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black12)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                    child: Text(e.preset, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 5),
                    child: Text('${e.preset == 'Original' ? '' : '${(e.strength * 100).round()}%${e.edited ? ' · edited' : ''} · '}${_ago(e.date)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class ExportViewer extends StatelessWidget {
  const ExportViewer({super.key, required this.history, required this.entry, required this.saver});
  final ExportHistory history;
  final ExportEntry entry;
  final PhotoSaver saver;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(entry.preset), actions: [
          IconButton(
            key: const Key('history-save'),
            tooltip: 'Save to gallery again',
            icon: const Icon(Icons.save_alt),
            onPressed: () async {
              String m;
              try {
                await saver.save(await File(history.photoPath(entry)).readAsBytes(), 'charm_${entry.id}');
                m = 'Saved to the gallery';
              } catch (e) {
                m = 'Could not save: $e';
              }
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
            },
          ),
          IconButton(
            key: const Key('history-delete'),
            tooltip: 'Remove from this list',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Remove?'),
                  content: const Text('Gallery copies stay.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    FilledButton(key: const Key('history-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
                  ],
                ),
              );
              if (ok != true) return;
              await history.remove(entry);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ]),
        body: Column(children: [
          Expanded(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image.file(File(history.photoPath(entry)), fit: BoxFit.contain)),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '${entry.preset}${entry.preset == 'Original' ? '' : ' · ${(entry.strength * 100).round()}%${entry.edited ? ' · edited' : ''}'} · ${_ago(entry.date)}',
              ),
            ),
          ),
        ]),
      );
}
