import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../ui/brand.dart';
import '../transfer/photo_source.dart';
import '../transfer/transfer_controller.dart';
import '../ui/roll_note_dialog.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key, required this.controller});
  final TransferController controller;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  TransferController get c => widget.controller;
  final selected = <PhotoRef>{};
  final lists = <String, List<PhotoRef>>{};

  @override
  void initState() {
    super.initState();
    c.start();
  }

  @override
  void dispose() {
    c.finish(); // leave the hotspot and switch it off, whatever state we are in
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Get photos over Wi-Fi')),
          body: Padding(padding: const EdgeInsets.all(16), child: _body(context)),
        ),
      );

  Widget _body(BuildContext context) {
    switch (c.phase) {
      case TransferPhase.idle:
      case TransferPhase.joining:
        return Center(child: ApertureLoader(label: c.step.isEmpty ? 'Starting the camera hotspot and joining it…' : c.step));
      case TransferPhase.failed:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(c.error ?? 'Failed', key: const Key('transfer-error'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: c.start, child: const Text('Try again')),
          ]),
        );
      case TransferPhase.ready:
        return _rollList(context);
      case TransferPhase.downloading:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: c.total == 0 ? null : c.done / c.total),
            const SizedBox(height: 16),
            Text('${c.done} / ${c.total}', key: const Key('progress')),
          ]),
        );
      case TransferPhase.done:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check_circle_outline, size: 64),
            const SizedBox(height: 12),
            Text('Saved ${c.done - c.failed.length} of ${c.total} photos to the gallery (album "Charm-Cam")'
                '${c.developed > 0 ? ', ${c.developed} developed' : ''}',
                key: const Key('done'), textAlign: TextAlign.center),
            if (c.failed.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('${c.failed.length} failed:', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              for (final f in c.failed.take(5)) Text(f, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
          ]),
        );
    }
  }

  /// Loads a roll's photo list (once) and returns it.
  Future<List<PhotoRef>> _load(RollInfo r) async {
    try {
      final l = await c.photosOf(r);
      if (mounted) setState(() => lists[r.dir] = l);
      return l;
    } catch (_) {
      return const [];
    }
  }

  bool _saved(PhotoRef p) => c.downloaded?.has(p) ?? false;

  /// The roll's checkbox picks the photos not saved yet (all of them when everything is saved).
  Future<void> _toggleRoll(RollInfo r) async {
    final l = lists[r.dir] ?? await _load(r);
    if (!mounted) return;
    final fresh = l.where((p) => !_saved(p)).toList();
    final target = fresh.isEmpty ? l : fresh;
    setState(() {
      if (target.every(selected.contains)) {
        selected.removeAll(target);
      } else {
        selected.addAll(target);
      }
    });
  }

  bool _inLab(RollInfo r) => c.journal?.inLab(r.dir) ?? false;

  Future<void> _editNote(RollInfo r) async {
    final j = c.journal;
    if (j == null) return;
    final t = await editRollNote(context, j.note(r.dir));
    if (t != null) await j.setNote(r.dir, t);
    if (mounted) setState(() {});
  }

  Future<void> _selectNew() async {
    for (final r in c.rolls.where((r) => !_inLab(r))) {
      final l = lists[r.dir] ?? await _load(r);
      if (!mounted) return;
      selected.addAll(l.where((p) => !_saved(p)));
    }
    setState(() {});
  }

  Future<void> _selectAll() async {
    for (final r in c.rolls.where((r) => !_inLab(r))) {
      final l = lists[r.dir] ?? await _load(r);
      if (!mounted) return;
      selected.addAll(l);
    }
    setState(() {});
  }

  Widget _rollList(BuildContext context) {
    if (c.rolls.isEmpty) {
      return const Center(child: Text('No developed rolls on the camera yet.\nDevelop a roll first.', textAlign: TextAlign.center));
    }
    return Column(children: [
      Expanded(
        child: ListView(children: [
          for (final RollInfo r in c.rolls) _rollTile(context, r),
        ]),
      ),
      if (c.lookOf != null)
        SwitchListTile(
          key: const Key('develop'),
          dense: true,
          title: const Text('Develop with phone look'),
          subtitle: const Text('Applies each film\'s colour recipe while saving'),
          value: c.develop,
          onChanged: (v) => setState(() => c.develop = v),
        ),
      Row(children: [
        TextButton(key: const Key('select-new'), onPressed: _selectNew, child: const Text('New')),
        TextButton(
          key: const Key('select-all'),
          onPressed: _selectAll,
          child: const Text('Select all'),
        ),
        if (selected.isNotEmpty) TextButton(onPressed: () => setState(selected.clear), child: const Text('None')),
        const Spacer(),
        FilledButton.icon(
          key: const Key('download'),
          icon: const Icon(Icons.download),
          label: Text(selected.isEmpty ? 'Download' : 'Download ${selected.length}'),
          onPressed: selected.isEmpty ? null : () => c.downloadPhotos(_ordered()),
        ),
      ]),
    ]);
  }

  /// The chosen photos in camera order.
  List<PhotoRef> _ordered() => [
        for (final r in c.rolls)
          for (final p in lists[r.dir] ?? const <PhotoRef>[])
            if (selected.contains(p)) p
      ];

  Widget _rollTile(BuildContext context, RollInfo r) {
    final note = c.journal?.note(r.dir) ?? '';
    final ready = c.journal?.readyAt(r.dir);
    if (ready != null) {
      // "At the lab": no thumbnails, no download until the wait is over.
      final t = TimeOfDay.fromDateTime(ready).format(context);
      final day = DateUtils.isSameDay(ready, DateTime.now()) ? '' : ' tomorrow';
      return ListTile(
        key: Key('roll-lab-${r.dir}'),
        leading: const Icon(Icons.hourglass_top),
        title: Text(r.title),
        subtitle: Text('At the lab · ready at $t$day${note.isEmpty ? '' : '\n$note'}'),
        trailing: IconButton(key: Key('note-${r.dir}'), icon: const Icon(Icons.edit_note), onPressed: () => _editNote(r)),
      );
    }
    final l = lists[r.dir];
    final n = l == null ? 0 : l.where(selected.contains).length;
    final bool? state = l == null || n == 0 ? false : (n == l.length ? true : null);
    return ExpansionTile(
      key: Key('roll-${r.dir}'),
      maintainState: true,
      leading: Checkbox(
        key: Key('roll-check-${r.dir}'),
        tristate: true,
        value: state,
        onChanged: (_) => _toggleRoll(r),
      ),
      title: Text(r.title),
      subtitle: Text('${r.film} · ${r.count} photos'
          '${l == null ? '' : ' · ${l.where((p) => !_saved(p)).length} new'}'
          '${n > 0 ? ' · $n selected' : ''}'
          '${note.isEmpty ? '' : '\n$note'}'),
      trailing: c.journal == null
          ? null
          : IconButton(key: Key('note-${r.dir}'), tooltip: 'Roll note', icon: const Icon(Icons.edit_note), onPressed: () => _editNote(r)),
      onExpansionChanged: (open) {
        if (open && l == null) _load(r);
      },
      children: [
        if (l == null)
          const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            children: [
              for (final p in l)
                _Thumb(
                  key: Key('photo-${p.dir}/${p.name}'),
                  controller: c,
                  photo: p,
                  selected: selected.contains(p),
                  saved: _saved(p),
                  onTap: () => setState(() => selected.contains(p) ? selected.remove(p) : selected.add(p)),
                ),
            ],
          ),
        if (l != null && r.dir.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: Key('contact-${r.dir}'),
              icon: _sheetBusy == r.dir
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.grid_on),
              label: Text(_sheetBusy == r.dir ? 'Making the contact sheet… $_sheetGot/${l.length}' : 'Contact sheet'),
              onPressed: _sheetBusy != null ? null : () => _contactSheet(r),
            ),
          ),
      ],
    );
  }

  String? _sheetBusy;
  int _sheetGot = 0;

  Future<void> _contactSheet(RollInfo r) async {
    setState(() {
      _sheetBusy = r.dir;
      _sheetGot = 0;
    });
    String msg;
    try {
      await c.contactSheet(r, onProgress: (got, _) {
        if (mounted) setState(() => _sheetGot = got);
      });
      msg = 'Contact sheet saved to the gallery (${r.dir}_contact)';
    } catch (e) {
      msg = 'Contact sheet failed: $e';
    }
    if (!mounted) return;
    setState(() => _sheetBusy = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// One photo of a roll: a small preview that toggles its selection when tapped.
class _Thumb extends StatefulWidget {
  const _Thumb({super.key, required this.controller, required this.photo, required this.selected, required this.saved, required this.onTap});
  final TransferController controller;
  final PhotoRef photo;
  final bool selected, saved;
  final VoidCallback onTap;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final Future<Uint8List> bytes = widget.controller.preview(widget.photo);

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(fit: StackFit.expand, children: [
        FutureBuilder<Uint8List>(
          future: bytes,
          builder: (_, snap) => snap.hasData
              ? Image.memory(snap.data!, fit: BoxFit.cover, cacheWidth: 240, gaplessPlayback: true, errorBuilder: (_, _, _) => const _Blank(broken: true))
              : _Blank(broken: snap.hasError),
        ),
        if (widget.selected) DecoratedBox(decoration: BoxDecoration(color: primary.withValues(alpha: 0.28), border: Border.all(color: primary, width: 3))),
        if (widget.saved)
          Positioned(
            left: 4,
            bottom: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text('Saved', key: Key('saved-badge'), style: TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ),
          ),
        Positioned(
          top: 4,
          right: 4,
          child: Icon(widget.selected ? Icons.check_circle : Icons.circle_outlined, color: widget.selected ? primary : Colors.white, size: 22),
        ),
      ]),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank({this.broken = false});
  final bool broken;
  @override
  Widget build(BuildContext context) => ColoredBox(color: Colors.black12, child: Center(child: Icon(broken ? Icons.broken_image_outlined : Icons.image_outlined, color: Colors.black38)));
}
