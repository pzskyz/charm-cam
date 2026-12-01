import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../develop/export_history.dart';
import '../develop/photo_edit_screen.dart';
import '../develop/photo_picker.dart';
import '../link/camera_link.dart';
import '../presets/preset_store.dart';
import '../transfer/photo_album.dart';
import '../transfer/photo_saver.dart';
import '../transfer/photo_source.dart';
import '../transfer/sync_controller.dart';
import '../transfer/video_maker.dart';
import 'timelapse.dart';
import '../ui/frame_tile.dart';

/// The photos of the phone's "Charm-Cam" album plus the ones still on the camera,
/// each with where it stands in the sync.
class GalleryTab extends StatefulWidget {
  const GalleryTab({
    super.key,
    required this.link,
    required this.album,
    required this.presets,
    required this.saver,
    required this.picker,
    this.sync,
    this.history,
    this.video,
  });
  /// Makes timelapse videos from album photos (default: Android MediaCodec).
  final VideoMaker? video;
  final CameraLink link;
  final PhotoAlbum album;
  final SyncController? sync;
  final PresetStore presets;
  final PhotoSaver saver;
  final PhotoPicker picker;
  final ExportHistory? history;

  @override
  State<GalleryTab> createState() => _GalleryTabState();
}

class _GalleryTabState extends State<GalleryTab> {
  List<AlbumPhoto> _phone = const [];
  Object? _error;
  bool _loading = true;
  int _savedSeen = -1;
  LinkState? _linkSeen;

  SyncController? get sync => widget.sync;

  @override
  void initState() {
    super.initState();
    sync?.addListener(_onSync);
    widget.link.addListener(_onLink);
    _reload();
  }

  @override
  void dispose() {
    sync?.removeListener(_onSync);
    widget.link.removeListener(_onLink);
    super.dispose();
  }

  void _onSync() {
    // a photo just arrived: read the album again
    if (sync!.saved != _savedSeen) _reload();
  }

  void _onLink() {
    if (widget.link.state != _linkSeen) {
      _linkSeen = widget.link.state;
      if (_linkSeen == LinkState.connected) sync?.refresh();
    }
  }

  Future<void> _reload() async {
    _savedSeen = sync?.saved ?? 0;
    try {
      final l = await widget.album.list();
      if (!mounted) return;
      setState(() {
        _phone = l;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _refresh() async {
    await sync?.refresh();
    await _reload();
  }

  Future<void> _open(AlbumPhoto p) async {
    try {
      final path = await widget.album.localPath(p);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PhotoEditScreen(
              path: path, presets: widget.presets, saver: widget.saver, history: widget.history, picker: widget.picker)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Camera photos that are not in the album yet, newest first.
  List<PhotoRef> _cameraOnly() {
    final s = sync;
    if (s == null) return const [];
    final have = {for (final p in _phone) p.name};
    return [
      for (final c in s.cameraPhotos)
        if (!have.contains(c.name) && s.stateOf(c) != PhotoSync.onPhone) c
    ]..sort((a, b) => (SyncController.numberOf(b.name) ?? 0).compareTo(SyncController.numberOf(a.name) ?? 0));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.link, ?sync]),
        builder: (context, _) {
          final cam = _cameraOnly();
          final older = [for (final c in cam) if (sync!.stateOf(c) == PhotoSync.camera) c];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _Header(link: widget.link, sync: sync, phone: _phone.length, camera: cam.length, older: older)),
                if (_phone.length >= 2)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key('make-video'),
                          icon: const Icon(Icons.movie_creation_outlined),
                          label: const Text('Timelapse video'),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => TimelapseScreen(album: widget.album, maker: widget.video ?? AndroidVideoMaker()))),
                        ),
                      ),
                    ),
                  ),
                if (_error != null)
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text('Could not read the album: $_error', style: TextStyle(color: Theme.of(context).colorScheme.error))))
                else if (!_loading && _phone.isEmpty && cam.isEmpty)
                  const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                          child: Padding(
                              padding: EdgeInsets.all(32),
                              child: Text('No photos yet.\nTake one with the camera: it shows up here by itself.', textAlign: TextAlign.center))))
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                      delegate: SliverChildBuilderDelegate(
                        childCount: cam.length + _phone.length,
                        (context, i) {
                          if (i < cam.length) return _CameraTile(photo: cam[i], sync: sync!);
                          final p = _phone[i - cam.length];
                          return _PhoneTile(photo: p, album: widget.album, onTap: () => _open(p));
                        },
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );
}

class _Header extends StatelessWidget {
  const _Header({required this.link, required this.sync, required this.phone, required this.camera, required this.older});
  final CameraLink link;
  final SyncController? sync;
  final int phone, camera;
  final List<PhotoRef> older;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final connected = link.state == LinkState.connected;
    final s = sync;
    String line;
    if (s == null) {
      line = '';
    } else if (!s.enabled) {
      line = 'Auto-sync is off';
    } else if (!connected) {
      line = 'Camera not connected: new photos sync when it is';
    } else {
      line = s.line ?? 'Up to date';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled, size: 18, color: connected ? t.colorScheme.primary : t.disabledColor),
          const SizedBox(width: 8),
          Expanded(
              child: Text('$phone on phone${camera > 0 ? ' · $camera on camera' : ''}', key: const Key('gallery-counts'), style: t.textTheme.titleMedium)),
          if (s != null)
            Switch(key: const Key('gallery-autosync'), value: s.enabled, onChanged: s.setEnabled),
        ]),
        if (line.isNotEmpty) Text(line, key: const Key('gallery-sync-line'), style: t.textTheme.bodyMedium),
        if (s != null && s.busy && s.progress != null) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(value: s.progress),
        ],
        if (s?.stamp != null)
          ListenableBuilder(
            listenable: s!.stamp!,
            builder: (context, _) => SwitchListTile(
              key: const Key('date-stamp'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Date stamp'),
              subtitle: const Text("Print the shot date ('26 11 25) on photos saved from the camera"),
              value: s.stamp!.on,
              onChanged: (v) => s.stamp!.on = v,
            ),
          ),
        if (s?.frame != null) FramePrefTile(pref: s!.frame!, tileKey: const Key('gallery-frame')),
        if (older.isNotEmpty && connected)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('gallery-get-older'),
              icon: const Icon(Icons.download),
              label: Text('Get ${older.length} older photo${older.length == 1 ? '' : 's'}'),
              onPressed: () => s!.syncNow(older),
            ),
          ),
      ]),
    );
  }
}

class _PhoneTile extends StatelessWidget {
  const _PhoneTile({required this.photo, required this.album, required this.onTap});
  final AlbumPhoto photo;
  final PhotoAlbum album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        key: Key('gallery-item-${photo.name}'),
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: FutureBuilder<Uint8List>(
            future: album.thumb(photo),
            builder: (_, snap) => snap.hasData
                ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true)
                : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
          ),
        ),
      );
}

class _CameraTile extends StatelessWidget {
  const _CameraTile({required this.photo, required this.sync});
  final PhotoRef photo;
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final st = sync.stateOf(photo);
    final (Widget icon, String label) = switch (st) {
      PhotoSync.active => (
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(value: sync.progress, strokeWidth: 3)),
          sync.progress == null ? 'Saving' : '${(sync.progress! * 100).round()}%'
        ),
      PhotoSync.queued => (const Icon(Icons.schedule), 'Waiting'),
      PhotoSync.failed => (Icon(Icons.error_outline, color: t.colorScheme.error), 'Failed · tap to retry'),
      _ => (const Icon(Icons.download), 'On camera · tap to get'),
    };
    return InkWell(
      key: Key('gallery-item-${photo.name}'),
      onTap: st == PhotoSync.camera || st == PhotoSync.failed ? () => sync.syncNow([photo]) : null,
      child: Container(
        decoration: BoxDecoration(color: t.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.all(6),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          icon,
          const SizedBox(height: 6),
          Text(label, key: Key('gallery-state-${photo.name}'), textAlign: TextAlign.center, style: t.textTheme.labelSmall),
          Text(photo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall?.copyWith(color: t.disabledColor)),
        ]),
      ),
    );
  }
}
