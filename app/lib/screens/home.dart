import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../films_data.dart';
import '../protocol.dart';
import '../transfer/transfer_controller.dart';
import '../look/film_strip.dart';
import '../ui/frame_tile.dart';
import '../transfer/photo_album.dart';
import '../transfer/sync_controller.dart';
import 'gallery.dart';
import '../develop/develop_tab.dart';
import '../develop/export_history.dart';
import '../store/catalog.dart';
import '../develop/photo_picker.dart';
import '../look/look_store.dart';
import '../presets/preset_store.dart';
import '../presets/presets_tab.dart';
import '../transfer/photo_saver.dart';
import '../ui/brand.dart';
import '../look/samples.dart';
import 'camera_settings.dart';
import 'presets.dart';
import 'transfer.dart';
import 'viewfinder.dart';
import '../store/roll_journal.dart';
import '../transfer/shot_feedback.dart';
import '../transfer/burst_gif.dart';
import '../ui/roll_note_dialog.dart';
import '../transfer/live_view.dart';
import '../transfer/wifi_joiner.dart';

typedef TransferFactory = TransferController Function(CameraLink link);
typedef LiveViewFactory = LiveViewController Function(CameraLink link);

LiveViewController _defaultLive(CameraLink l) => LiveViewController(link: l, joiner: AndroidWifiJoiner());

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.link,
    required this.transferFactory,
    required this.looks,
    required this.presets,
    required this.picker,
    required this.saver,
    this.history,
    this.catalog,
    this.sync,
    this.album,
    this.liveFactory,
    this.journal,
    this.feedback,
    this.burst,
  });
  final BurstGif? burst;
  final ShotFeedback? feedback;
  final RollJournal? journal;
  final LiveViewFactory? liveFactory;
  final PhotoAlbum? album;
  final SyncController? sync;
  final CatalogRepo? catalog;
  final ExportHistory? history;
  final CameraLink link;
  final TransferFactory transferFactory;
  final LookStore looks;
  final PresetStore presets;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final library = SampleLibrary();
  int tab = 0;

  CameraLink get link => widget.link;
  String? _shownSaved;

  @override
  void initState() {
    super.initState();
    widget.sync?.addListener(_onSync);
  }

  @override
  void dispose() {
    widget.sync?.removeListener(_onSync);
    super.dispose();
  }

  /// A small preview of each photo as soon as it is in the gallery.
  void _onSync() {
    final s = widget.sync!;
    final name = s.lastSavedName, jpeg = s.lastSavedJpeg;
    if (name == null || jpeg == null || name == _shownSaved || !mounted) return;
    _shownSaved = name;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const Key('saved-preview'),
        duration: const Duration(seconds: 3),
        content: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(jpeg, height: 56, width: 56, fit: BoxFit.cover, cacheHeight: 112,
                errorBuilder: (_, _, _) => const SizedBox(width: 56, height: 56)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text('$name saved to the gallery')),
        ]),
        action: SnackBarAction(label: 'Open', onPressed: () => setState(() => tab = 1)),
      ));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const BrandTitle(),
            actions: [
              if (tab == 0 && link.state == LinkState.connected)
                IconButton(
                  key: const Key('find'),
                  tooltip: 'Find the camera (blinks its flash)',
                  icon: const Icon(Icons.flashlight_on_outlined),
                  onPressed: () => link.command('find'),
                ),
              if (tab == 0 && link.state == LinkState.connected)
                IconButton(
                  key: const Key('disconnect'),
                  tooltip: 'Disconnect',
                  icon: const Icon(Icons.bluetooth_disabled),
                  onPressed: link.disconnect,
                ),
            ],
          ),
          body: IndexedStack(index: tab, children: [
            switch (link.state) {
              LinkState.connected => _Connected(
                  link: link, transferFactory: widget.transferFactory, library: library, looks: widget.looks, presets: widget.presets, sync: widget.sync, liveFactory: widget.liveFactory, journal: widget.journal, feedback: widget.feedback, burst: widget.burst),
              LinkState.connecting => Center(
                  child: ApertureLoader(
                      key: const Key('connecting'),
                      label: link.reconnecting ? 'Reconnecting…' : 'Looking for the camera…')),
              LinkState.disconnected => _Disconnected(link: link),
            },
            GalleryTab(
                link: link,
                album: widget.album ?? MemoryAlbum(),
                sync: widget.sync,
                presets: widget.presets,
                saver: widget.saver,
                picker: widget.picker,
                history: widget.history),
            PresetsTab(presets: widget.presets, library: library, picker: widget.picker, saver: widget.saver, history: widget.history, catalog: widget.catalog),
            DevelopTab(presets: widget.presets, picker: widget.picker, saver: widget.saver, history: widget.history),
          ]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(key: Key('tab-camera'), icon: Icon(Icons.photo_camera_outlined), selectedIcon: Icon(Icons.photo_camera), label: 'Camera'),
              NavigationDestination(key: Key('tab-gallery'), icon: Icon(Icons.photo_library_outlined), selectedIcon: Icon(Icons.photo_library), label: 'Gallery'),
              NavigationDestination(key: Key('tab-presets'), icon: Icon(Icons.filter_vintage_outlined), selectedIcon: Icon(Icons.filter_vintage), label: 'Presets'),
              NavigationDestination(key: Key('tab-develop'), icon: Icon(Icons.auto_fix_normal_outlined), selectedIcon: Icon(Icons.auto_fix_high), label: 'Develop'),
            ],
          ),
        ),
      );
}

/// Pick a photo from the phone and develop it with any film look. No camera needed.
class _Disconnected extends StatelessWidget {
  const _Disconnected({required this.link});
  final CameraLink link;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ApertureMark(size: 72),
            const SizedBox(height: 16),
            const Text('Not connected', style: TextStyle(fontSize: 20)),
            const SizedBox(height: 8),
            const Text(
              'First time: hold the camera\'s shutter button for 6 s (5 fast red blinks) to open the pairing window, then connect.',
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
  const _Connected({required this.link, required this.transferFactory, required this.library, required this.looks, required this.presets, this.sync, this.liveFactory, this.journal, this.feedback, this.burst});
  final BurstGif? burst;
  final ShotFeedback? feedback;
  final RollJournal? journal;
  final LiveViewFactory? liveFactory;
  final SyncController? sync;
  final LookStore looks;
  final PresetStore presets;
  final CameraLink link;
  final SampleLibrary library;
  final TransferFactory transferFactory;

  @override
  Widget build(BuildContext context) {
    final s = link.status;
    final err = resultText(s.res);
    final sd = sdSummary(s);
    final sdWarn = sd.state == SdState.missing || sd.state == SdState.full || sd.state == SdState.low;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _StatusCard(s: s, link: link),
      if (sdWarn)
        Card(
          key: const Key('sd-warning'),
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            leading: Icon(Icons.sd_card_alert, color: Theme.of(context).colorScheme.onErrorContainer),
            title: Text(sd.text, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
          ),
        ),
      if (s.battery >= 0 && s.battery < 15)
        Card(
          key: const Key('battery-warning'),
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            leading: Icon(Icons.battery_alert, color: Theme.of(context).colorScheme.onErrorContainer),
            title: Text('Battery low (${s.battery} %): charge the camera soon',
                style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
          ),
        ),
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
      _TimerTile(link: link, s: s, burst: burst != null),
      if (burst != null)
        ListenableBuilder(
          listenable: burst!,
          builder: (_, _) => burst!.line == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    if (burst!.busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    if (burst!.busy) const SizedBox(width: 8),
                    Expanded(child: Text(burst!.line!, key: const Key('burst-line'), style: Theme.of(context).textTheme.bodySmall)),
                  ]),
                ),
        ),
      if (!s.digital && journal != null) _RollTile(journal: journal!, s: s),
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
      if (s.digital && s.expUs != null) _ProTile(link: link, s: s),
      ListTile(
        key: const Key('camera-settings'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.tune),
        title: const Text('Camera settings'),
        subtitle: Text(CameraSettingsScreen.summary(s)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => CameraSettingsScreen(link: link))),
      ),
      if (sync != null) _SyncTile(sync: sync!),
      if (feedback != null) _FeedbackTile(f: feedback!),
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
        presets: s.flat ? [for (final _ in link.presets) flatSensor] : link.presets,
        selectedId: s.film.isEmpty ? null : s.film,
        enabled: true,
        onTap: (id) {
          presets.recordUse(id);
          link.command('film:$id');
        },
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
      Card(
        child: ListTile(
          key: const Key('live-view'),
          leading: const Icon(Icons.videocam_outlined),
          title: const Text('Live view & webcam'),
          subtitle: Text(s.liveFps10 > 0
              ? 'Streaming now · ${(s.liveFps10 / 10).toStringAsFixed(0)} fps'
              : 'See what the camera sees, over its Wi-Fi. Also works as a webcam for a computer.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => ViewfinderScreen(controller: (liveFactory ?? _defaultLive)(link)))),
        ),
      ),
      _TransferTile(link: link, factory: transferFactory),
    ]);
  }
}

/// Photo size chips, up to the largest the camera can hold (a board without PSRAM stops at 800x600).
/// Auto-sync switch + what it is doing right now.
/// Self-timer and interval: buttons when idle, a countdown / progress line with a stop button while running.
/// The camera does the counting, so it keeps going with the phone asleep or out of range.
class _TimerTile extends StatelessWidget {
  const _TimerTile({required this.link, required this.s, this.burst = false});
  final CameraLink link;
  final CamStatus s;
  final bool burst;

  static String every(int sec) => sec < 60 ? '$sec s' : sec % 60 == 0 ? '${sec ~/ 60} min' : '${sec ~/ 60} min ${sec % 60} s';

  @override
  Widget build(BuildContext context) {
    if (s.timerLeft > 0) {
      return ListTile(
        key: const Key('timer-running'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.timer),
        title: Text('Self-timer: ${s.timerLeft} s'),
        subtitle: const Text('Or press the shutter on the camera to cancel'),
        trailing: TextButton(key: const Key('timer-cancel'), onPressed: () => link.command('timer:0'), child: const Text('Cancel')),
      );
    }
    if (s.intervalSec > 0) {
      final of = s.intervalTotal > 0 ? '${s.intervalCount} / ${s.intervalTotal}' : '${s.intervalCount} so far';
      return ListTile(
        key: const Key('interval-running'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.timelapse),
        title: Text('Interval: every ${every(s.intervalSec)}'),
        subtitle: Text('$of photos · runs on the camera, the phone may sleep'),
        trailing: TextButton(key: const Key('interval-stop'), onPressed: () => link.command('interval:0'), child: const Text('Stop')),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        PopupMenuButton<int>(
          key: const Key('timer'),
          tooltip: 'Self-timer',
          onSelected: (sec) => link.command('timer:$sec'),
          itemBuilder: (_) => [
            for (final sec in const [3, 10]) PopupMenuItem(key: Key('timer-$sec'), value: sec, child: Text('$sec s')),
          ],
          child: const Chip(avatar: Icon(Icons.timer_outlined, size: 18), label: Text('Self-timer')),
        ),
        const SizedBox(width: 8),
        ActionChip(
          key: const Key('interval'),
          avatar: const Icon(Icons.timelapse, size: 18),
          label: const Text('Interval'),
          onPressed: () => showModalBottomSheet<void>(context: context, builder: (_) => _IntervalSheet(link: link)),
        ),
        if (burst && s.digital) ...[
          const SizedBox(width: 8),
          PopupMenuButton<int>(
            key: const Key('burst'),
            tooltip: 'Burst → GIF',
            onSelected: (n) => link.command('burst:$n'),
            itemBuilder: (_) => [
              for (final n in const [4, 6, 8]) PopupMenuItem(key: Key('burst-$n'), value: n, child: Text('$n frames')),
            ],
            child: const Chip(avatar: Icon(Icons.gif_box_outlined, size: 18), label: Text('Burst')),
          ),
        ],
      ]),
    );
  }
}

class _IntervalSheet extends StatefulWidget {
  const _IntervalSheet({required this.link});
  final CameraLink link;
  @override
  State<_IntervalSheet> createState() => _IntervalSheetState();
}

class _IntervalSheetState extends State<_IntervalSheet> {
  static const _every = [5, 10, 30, 60, 300, 600];
  static const _count = [10, 36, 100, 0];
  int every = 30, count = 36;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Interval shooting', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            const Text('One photo every'),
            Wrap(spacing: 8, children: [
              for (final e in _every)
                ChoiceChip(key: Key('every-$e'), label: Text(_TimerTile.every(e)), selected: every == e, onSelected: (_) => setState(() => every = e)),
            ]),
            const SizedBox(height: 8),
            const Text('How many'),
            Wrap(spacing: 8, children: [
              for (final c in _count)
                ChoiceChip(key: Key('count-$c'), label: Text(c == 0 ? 'Until stopped' : '$c'), selected: count == c, onSelected: (_) => setState(() => count = c)),
            ]),
            const SizedBox(height: 8),
            Text('The camera counts by itself and rests in standby between photos.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('interval-start'),
                onPressed: () {
                  widget.link.command('interval:$every,$count');
                  Navigator.of(context).pop();
                },
                child: const Text('Start'),
              ),
            ),
          ]),
        ),
      );
}

/// Pro mode (digital only): manual shutter / ISO / white balance, AE-AWB lock, bracketing.
/// Everything is applied on the camera's sensor before the JPEG is made.
class _ProTile extends StatelessWidget {
  const _ProTile({required this.link, required this.s});
  final CameraLink link;
  final CamStatus s;

  Widget _chips(String title, List<({String key, String label, bool on, String cmd})> items) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final i in items)
              ChoiceChip(
                key: Key(i.key),
                label: Text(i.label),
                visualDensity: VisualDensity.compact,
                selected: i.on,
                onSelected: i.on ? null : (_) => link.command(i.cmd),
              ),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final exp = s.expUs ?? 0;
    final summary = proSummary(s);
    final lockedAuto = s.lock == 2 && exp == 0;
    return ExpansionTile(
      key: const Key('pro'),
      tilePadding: EdgeInsets.zero,
      leading: const Icon(Icons.camera_outlined),
      title: const Text('Pro controls'),
      subtitle: Text(summary.isEmpty ? 'All automatic' : summary, key: const Key('pro-summary')),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _chips('Shutter', [
          (key: 'exp-0', label: 'Auto', on: exp == 0, cmd: 'exp:0'),
          for (final st in shutterChoices(s.night)) (key: 'exp-${st.us}', label: st.label, on: exp == st.us, cmd: 'exp:${st.us}'),
        ]),
        _chips('Night mode', [
          for (var i = 0; i < nightNames.length; i++)
            (key: 'night-$i', label: i == 2 ? 'Night+ (test)' : nightNames[i], on: s.night == i, cmd: 'night:$i'),
        ]),
        if (s.night > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              s.night == 2
                  ? 'Sensor 8x slower: exposures up to ~1/2 s. Experimental. Hold the camera still or use the self-timer; live view and each shot are slow.'
                  : 'Sensor 4x slower: exposures up to ~1/4 s. Hold the camera still or use the self-timer; live view and each shot are slower.',
              key: const Key('night-hint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        _chips('ISO', [
          (key: 'iso-0', label: 'Auto', on: s.iso == 0, cmd: 'iso:0'),
          for (final i in isoSteps) (key: 'iso-$i', label: '$i', on: s.iso == i, cmd: 'iso:$i'),
        ]),
        _chips('White balance', [
          (key: 'wb-film', label: 'Film', on: s.wb < 0, cmd: 'wb:film'),
          for (var i = 0; i < wbNames.length; i++) (key: 'wb-$i', label: wbNames[i], on: s.wb == i, cmd: 'wb:$i'),
        ]),
        SwitchListTile(
          key: const Key('lock'),
          contentPadding: EdgeInsets.zero,
          title: const Text('AE / AWB lock'),
          subtitle: Text(s.lock == 1
              ? 'Measuring… point the camera at the scene'
              : 'Freeze the automatic exposure and colour, so a series or timelapse does not flicker'),
          value: s.lock != 0,
          onChanged: (v) => link.command(v ? 'lock:1' : 'lock:0'),
        ),
        SwitchListTile(
          key: const Key('bracket'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Bracketing'),
          subtitle: Text(lockedAuto
              ? 'Off while the auto exposure is locked'
              : 'Each shot makes 3 photos: normal, darker, brighter'),
          value: s.bracket,
          onChanged: (v) => link.command(v ? 'bkt:1' : 'bkt:0'),
        ),
        Text('Shutter speeds are approximate (the sensor counts in lines). The film look still applies.',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Analog extras: a note for the roll being shot, and how long a developed roll stays "at the lab".
class _RollTile extends StatelessWidget {
  const _RollTile({required this.journal, required this.s});
  final RollJournal journal;
  final CamStatus s;

  static String lab(int m) => m == 0 ? 'Off' : m < 60 * 24 ? '${m ~/ 60} h' : '${m ~/ (60 * 24)} day';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: journal,
        builder: (context, _) {
          final dir = s.rollCount == null || s.film.isEmpty ? null : RollJournal.dirFor(s.rollCount! + 1, s.film);
          final note = dir == null ? '' : journal.note(dir);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (dir != null)
              ListTile(
                key: const Key('roll-note'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_note),
                title: const Text('Roll note'),
                subtitle: Text(note.isEmpty ? 'Where, when, who… saved into the photos when you get them' : note),
                onTap: () async {
                  final t = await editRollNote(context, note);
                  if (t != null) await journal.setNote(dir, t);
                },
              ),
            Row(children: [
              const Icon(Icons.hourglass_empty, size: 20),
              const SizedBox(width: 8),
              const Text('Wait to develop'),
              const Spacer(),
              PopupMenuButton<int>(
                key: const Key('lab'),
                initialValue: journal.labMinutes,
                onSelected: journal.setLab,
                itemBuilder: (_) => [
                  for (final m in RollJournal.labChoices) PopupMenuItem(key: Key('lab-$m'), value: m, child: Text(lab(m))),
                ],
                child: Chip(label: Text(lab(journal.labMinutes))),
              ),
            ]),
            if (journal.labMinutes > 0)
              Text('A developed roll stays at the lab for ${lab(journal.labMinutes)} before you can get its photos.',
                  style: Theme.of(context).textTheme.bodySmall),
          ]);
        },
      );
}

/// Vibrate / click on the phone when the camera takes a photo.
class _FeedbackTile extends StatelessWidget {
  const _FeedbackTile({required this.f});
  final ShotFeedback f;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: f,
        builder: (_, _) => Row(children: [
          const Icon(Icons.vibration, size: 20),
          const SizedBox(width: 8),
          const Expanded(child: Text('When the camera shoots')),
          FilterChip(key: const Key('fb-haptic'), label: const Text('Vibrate'), selected: f.haptic, onSelected: f.setHaptic),
          const SizedBox(width: 6),
          FilterChip(key: const Key('fb-sound'), label: const Text('Click'), selected: f.sound, onSelected: f.setSound),
        ]),
      );
}

class _SyncTile extends StatelessWidget {
  const _SyncTile({required this.sync});
  final SyncController sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([sync, if (sync.stamp != null) sync.stamp!, if (sync.geotag != null) sync.geotag!]),
        builder: (_, _) => Column(children: [
          SwitchListTile(
            key: const Key('autosync'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-sync photos'),
            subtitle: Text(sync.line ?? 'New photos go to the gallery over Bluetooth'),
            value: sync.enabled,
            onChanged: sync.setEnabled,
          ),
          if (sync.stamp != null)
            SwitchListTile(
              key: const Key('camera-date-stamp'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Date stamp'),
              subtitle: const Text("Print the shot date ('26 11 25) on photos saved to the phone"),
              value: sync.stamp!.on,
              onChanged: (v) => sync.stamp!.on = v,
            ),
          if (sync.frame != null) FramePrefTile(pref: sync.frame!, tileKey: const Key('camera-frame')),
          if (sync.geotag != null)
            SwitchListTile(
              key: const Key('geotag'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Geotag'),
              subtitle: const Text("Add the phone's location to photos saved right after they were taken"),
              value: sync.geotag!.on,
              onChanged: (v) async {
                final now = await sync.geotag!.set(v);
                if (v && !now && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Location permission refused: no geotags')));
                }
              },
            ),
        ]),
      );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.s, required this.link});
  final CamStatus s;
  final CameraLink link;

  /// Which film is loaded and whether its sensor preset is still the factory one.
  ({String name, String preset, String detail}) _film() {
    final id = s.digital && s.film.isEmpty ? 'natural' : s.film;
    final info = factoryFilms.where((f) => f.id == id).firstOrNull;
    final i = link.films.indexOf(id);
    if (info == null || i < 0 || i >= link.presets.length) return (name: id, preset: '', detail: '');
    final cur = link.presets[i], fac = info.factory;
    if (cur == fac) return (name: info.name, preset: 'Factory preset', detail: _fmt(cur));
    final diff = <String>[
      if (cur.brightness != fac.brightness) 'brightness ${_sg(cur.brightness)}',
      if (cur.saturation != fac.saturation) 'saturation ${_sg(cur.saturation)}',
      if (cur.contrast != fac.contrast) 'contrast ${_sg(cur.contrast)}',
      if (cur.effect != fac.effect) 'effect ${effectNames[cur.effect]}',
      if (cur.wb != fac.wb) 'WB ${wbNames[cur.wb]}',
      if (cur.ae != fac.ae) 'AE ${_sg(cur.ae)}',
      if (cur.gain != fac.gain) 'gain ${cur.gain < 0 ? 'default' : '${2 << cur.gain}x'}',
    ];
    return (name: info.name, preset: 'Custom preset', detail: 'Changed: ${diff.join(', ')}');
  }

  static String _sg(int v) => v > 0 ? '+$v' : '$v';
  static String _fmt(FilmParams p) =>
      'B ${_sg(p.brightness)} · S ${_sg(p.saturation)} · C ${_sg(p.contrast)} · ${effectNames[p.effect]} · WB ${wbNames[p.wb]}';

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
    final f = _film();
    return Card(
      child: ListTile(
        key: const Key('status'),
        leading: Icon(s.power == 2 ? Icons.bedtime_outlined : Icons.bluetooth_connected),
        title: Text(line),
        isThreeLine: true,
        trailing: s.power >= 1
            ? TextButton(key: const Key('wake'), onPressed: () => link.command('wake'), child: const Text('Wake'))
            : null,
        subtitle: Text([
          if (s.digital || s.film.isNotEmpty)
            s.flat
                ? '${f.name}: Flat mode (sensor preset bypassed)'
                : '${f.name}: ${f.preset}${f.detail.isEmpty ? '' : '\n${f.detail}'}',
          'Flash ${s.flash ? 'on' : 'off'} · Wi-Fi ${s.wifi ? 'on' : 'off'}',
          if (sdSummary(s).state == SdState.ok) sdSummary(s).text,
          if (batteryLine(s).isNotEmpty) batteryLine(s),
          if (lastShotLine(s).isNotEmpty) 'Last shot: ${lastShotLine(s)}',
          if (s.power >= 0)
            switch (s.power) {
              1 => 'Sensor off: starts with the next shot',
              2 => 'Standby: wakes on any command or button',
              _ => 'Awake',
            },
        ].join('\n')),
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
          title: const Text('Get photos over Wi-Fi'),
          subtitle: const Text('For many photos or whole rolls. New photos already sync over Bluetooth.'),
          onTap: () async {
            final go = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                key: const Key('wifi-confirm'),
                title: const Text('Transfer over Wi-Fi?'),
                content: const Text(
                    'The camera will start its Wi-Fi hotspot and this phone will leave its current network to join it. '
                    'It uses more battery on both and loses the internet meanwhile. '
                    'Photos taken in digital mode already arrive over Bluetooth, so you only need this for older photos or a whole roll.'),
                actions: [
                  TextButton(key: const Key('wifi-cancel'), onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                  FilledButton(key: const Key('wifi-go'), onPressed: () => Navigator.pop(c, true), child: const Text('Start Wi-Fi')),
                ],
              ),
            );
            if (go != true || !context.mounted) return;
            await Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TransferScreen(controller: factory(link))));
          },
        ),
      );
}
