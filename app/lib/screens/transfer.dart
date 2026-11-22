import 'package:flutter/material.dart';
import '../transfer/photo_source.dart';
import '../transfer/transfer_controller.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key, required this.controller});
  final TransferController controller;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  TransferController get c => widget.controller;
  final selected = <String>{};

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
          appBar: AppBar(title: const Text('Get photos')),
          body: Padding(padding: const EdgeInsets.all(16), child: _body(context)),
        ),
      );

  Widget _body(BuildContext context) {
    switch (c.phase) {
      case TransferPhase.idle:
      case TransferPhase.joining:
        return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Starting the camera hotspot and joining it…'),
          ]),
        );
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

  Widget _rollList(BuildContext context) {
    if (c.rolls.isEmpty) {
      return const Center(child: Text('No developed rolls on the camera yet.\nDevelop a roll first.', textAlign: TextAlign.center));
    }
    return Column(children: [
      Expanded(
        child: ListView(children: [
          for (final RollInfo r in c.rolls)
            CheckboxListTile(
              key: Key('roll-${r.dir}'),
              title: Text(r.title),
              subtitle: Text('${r.film} · ${r.count} photos'),
              value: selected.contains(r.dir),
              onChanged: (v) => setState(() => v! ? selected.add(r.dir) : selected.remove(r.dir)),
            ),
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
        TextButton(
          onPressed: () => setState(() => selected.addAll(c.rolls.map((r) => r.dir))),
          child: const Text('Select all'),
        ),
        const Spacer(),
        FilledButton.icon(
          key: const Key('download'),
          icon: const Icon(Icons.download),
          label: const Text('Download'),
          onPressed: selected.isEmpty
              ? null
              : () => c.download([for (final r in c.rolls) if (selected.contains(r.dir)) r]),
        ),
      ]),
    ]);
  }
}
