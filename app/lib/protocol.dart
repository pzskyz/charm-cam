// Charm-Cam BLE protocol v1 — see ../docs/ble-protocol.md.
import 'dart:convert';
import 'dart:typed_data';

const serviceUuid = '7f1d0001-6e3c-4a5b-9a64-0c8a1f3d2e10';
const statusUuid = '7f1d0002-6e3c-4a5b-9a64-0c8a1f3d2e10';
const commandUuid = '7f1d0003-6e3c-4a5b-9a64-0c8a1f3d2e10';
const filmsUuid = '7f1d0004-6e3c-4a5b-9a64-0c8a1f3d2e10';
const presetsUuid = '7f1d0005-6e3c-4a5b-9a64-0c8a1f3d2e10';
const wifiUuid = '7f1d0006-6e3c-4a5b-9a64-0c8a1f3d2e10';
const xferUuid = '7f1d0007-6e3c-4a5b-9a64-0c8a1f3d2e10';

const effectNames = [
  'None', 'Negative', 'Grayscale', 'Red', 'Green', 'Blue', 'Sepia'
];

/// Result of the last command, as reported in Status `res`.
enum CmdResult { ok, blocked, bad, fail }

CmdResult parseResult(String? s) => CmdResult.values
    .firstWhere((r) => r.name == s, orElse: () => CmdResult.ok);

/// Photo sizes the camera can be set to (ids as in the firmware), smallest first.
const photoSizes = <({String id, int w, int h})>[
  (id: 'qvga', w: 320, h: 240),
  (id: 'vga', w: 640, h: 480),
  (id: 'svga', w: 800, h: 600),
  (id: 'xga', w: 1024, h: 768),
  (id: 'sxga', w: 1280, h: 1024),
  (id: 'uxga', w: 1600, h: 1200),
];

/// `time:<unix seconds>,<UTC offset minutes>`: sent on every connect so photos get their date (the
/// camera has no clock of its own).
String clockCommand(DateTime now) =>
    'time:${now.millisecondsSinceEpoch ~/ 1000},${now.timeZoneOffset.inMinutes}';

class CamStatus {
  final String film; // '' = no roll loaded
  final bool digital;
  final int frames, total;
  final bool developed, flash, flat, wifi, pair;
  final int bonds;
  final int digitalSeq; // number of the newest digital photo (digital_<n>.jpg); 0 = none / not reported
  final String size, sizeMax; // photo size now / largest this board can hold ('' = camera does not say)
  /// Standby after this many idle seconds, 0 = never, -1 = this firmware does not report it.
  final int idleSec;
  /// What the camera is doing power-wise: 0 awake, 1 awake with the sensor still off, 2 standby
  /// (BLE still connected), -1 unknown.
  final int power;
  /// SD card space in MB: -1 = no card, null = this firmware does not say. [lastKb]: size of the newest photo.
  final int? sdFreeMb, sdTotalMb, lastKb;
  /// Self-timer seconds left (0 = none). Interval: every [intervalSec] s (0 = off), [intervalCount]
  /// photos taken in this run, [intervalTotal] planned (0 = until stopped).
  final int timerLeft, intervalSec, intervalCount, intervalTotal;
  /// Firmware version ('' = older firmware that does not say).
  final String firmware;
  /// Pro mode (digital only): shutter in µs and ISO (0 = auto), white balance (-1 = the film's, 0..4
  /// see [wbNames]), AE/AWB lock (0 off, 1 settling, 2 locked), bracketing. [expUs] null = firmware
  /// without pro mode. [quality]: JPEG 0 fine, 1 normal, 2 basic.
  final int? expUs;
  final int iso, wb, lock, quality;
  final bool bracket;
  /// What the sensor used for the newest photo: shutter in µs (approximate) and ISO; 0 = not known.
  final int lastExpUs, lastIso;
  /// Live view running on the camera: frames per second x10 (0 = nobody watching).
  final int liveFps10;
  /// Night mode (digital): 0 off, 1 sensor 4x slower (up to ~1/4 s), 2 8x (~1/2 s, experimental).
  final int night;
  /// Battery %, -1 = no gauge fitted; [batteryMv] its voltage (0 = unknown).
  final int battery, batteryMv;
  /// Rolls developed so far (the next developed roll is `r<rollCount+1>_<film>`); null = older firmware.
  final int? rollCount;
  /// The last burst: number of its first digital photo and how many (0 = none).
  final int burstFirst, burstCount;
  final CmdResult res;

  const CamStatus({
    this.film = '',
    this.digital = false,
    this.frames = 0,
    this.total = 36,
    this.developed = false,
    this.flash = true,
    this.flat = false,
    this.wifi = false,
    this.pair = false,
    this.bonds = 0,
    this.size = '',
    this.sizeMax = '',
    this.digitalSeq = 0,
    this.idleSec = -1,
    this.power = -1,
    this.sdFreeMb,
    this.sdTotalMb,
    this.lastKb,
    this.timerLeft = 0,
    this.intervalSec = 0,
    this.intervalCount = 0,
    this.intervalTotal = 0,
    this.firmware = '',
    this.expUs,
    this.iso = 0,
    this.wb = -1,
    this.lock = 0,
    this.bracket = false,
    this.quality = 0,
    this.lastExpUs = 0,
    this.lastIso = 0,
    this.liveFps10 = 0,
    this.night = 0,
    this.battery = -1,
    this.batteryMv = 0,
    this.rollCount,
    this.burstFirst = 0,
    this.burstCount = 0,
    this.res = CmdResult.ok,
  });

  bool get rollInProgress => film.isNotEmpty && !developed && frames > 0;

  /// Parses the Status characteristic. Returns null for the `{"u":1}` hint
  /// (the app must then read the characteristic) or for invalid data.
  static CamStatus? parse(List<int> bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map || j.containsKey('u') || j['v'] == null) return null;
      return CamStatus(
        film: j['film'] as String? ?? '',
        digital: j['mode'] == 'digital',
        frames: j['fr'] as int? ?? 0,
        total: j['tot'] as int? ?? 0,
        developed: j['dev'] as bool? ?? false,
        flash: j['flash'] as bool? ?? false,
        flat: j['flat'] as bool? ?? false,
        wifi: j['wifi'] as bool? ?? false,
        pair: j['pair'] as bool? ?? false,
        bonds: j['bonds'] as int? ?? 0,
        size: j['sz'] as String? ?? '',
        sizeMax: j['szm'] as String? ?? '',
        digitalSeq: j['ds'] as int? ?? 0,
        idleSec: j['ids'] as int? ?? -1,
        power: j['pw'] as int? ?? -1,
        sdFreeMb: j['sdf'] as int?,
        sdTotalMb: j['sdt'] as int?,
        lastKb: j['lkb'] as int?,
        timerLeft: j['tmr'] as int? ?? 0,
        intervalSec: j['iv'] as int? ?? 0,
        intervalCount: j['ivc'] as int? ?? 0,
        intervalTotal: j['ivn'] as int? ?? 0,
        firmware: j['fw'] as String? ?? '',
        expUs: j['ex'] as int?,
        iso: j['iso'] as int? ?? 0,
        wb: j['wb'] as int? ?? -1,
        lock: j['lck'] as int? ?? 0,
        bracket: (j['bkt'] as int? ?? 0) != 0,
        quality: j['q'] as int? ?? 0,
        lastExpUs: j['lex'] as int? ?? 0,
        lastIso: j['liso'] as int? ?? 0,
        liveFps10: j['lv'] as int? ?? 0,
        night: j['nt'] as int? ?? 0,
        battery: j['bat'] as int? ?? -1,
        batteryMv: j['bmv'] as int? ?? 0,
        rollCount: j['rn'] as int?,
        burstFirst: j['buf'] as int? ?? 0,
        burstCount: j['bun'] as int? ?? 0,
        res: parseResult(j['res'] as String?),
      );
    } catch (_) {
      return null;
    }
  }

  String toJson() => jsonEncode({
        'v': 3,
        'film': film,
        'mode': digital ? 'digital' : 'analog',
        'fr': frames,
        'tot': total,
        'dev': developed,
        'flash': flash,
        'wifi': wifi,
        'pair': pair,
        'bonds': bonds,
        if (size.isNotEmpty) 'sz': size,
        if (sizeMax.isNotEmpty) 'szm': sizeMax,
        if (digitalSeq > 0) 'ds': digitalSeq,
        if (idleSec >= 0) 'ids': idleSec,
        if (power >= 0) 'pw': power,
        if (sdFreeMb != null) 'sdf': sdFreeMb,
        if (sdTotalMb != null) 'sdt': sdTotalMb,
        if (lastKb != null) 'lkb': lastKb,
        'tmr': timerLeft,
        'iv': intervalSec,
        'ivc': intervalCount,
        'ivn': intervalTotal,
        if (firmware.isNotEmpty) 'fw': firmware,
        if (expUs != null) ...{'ex': expUs, 'iso': iso, 'wb': wb, 'lck': lock, 'bkt': bracket ? 1 : 0, 'q': quality},
        if (lastExpUs > 0) 'lex': lastExpUs,
        if (lastIso > 0) 'liso': lastIso,
        if (liveFps10 > 0) 'lv': liveFps10,
        if (night > 0) 'nt': night,
        if (battery >= 0) 'bat': battery,
        if (batteryMv > 0) 'bmv': batteryMv,
        if (rollCount != null) 'rn': rollCount,
        if (burstCount > 0) ...{'buf': burstFirst, 'bun': burstCount},
        'res': res.name,
      });

  CamStatus copyWith({
    String? film,
    bool? digital,
    int? frames,
    int? total,
    bool? developed,
    bool? flash,
    bool? flat,
    bool? wifi,
    bool? pair,
    int? bonds,
    String? size,
    String? sizeMax,
    int? digitalSeq,
    int? idleSec,
    int? power,
    int? sdFreeMb,
    int? sdTotalMb,
    int? lastKb,
    int? timerLeft,
    int? intervalSec,
    int? intervalCount,
    int? intervalTotal,
    String? firmware,
    int? expUs,
    int? iso,
    int? wb,
    int? lock,
    bool? bracket,
    int? quality,
    int? lastExpUs,
    int? lastIso,
    int? liveFps10,
    int? night,
    int? battery,
    int? batteryMv,
    int? rollCount,
    int? burstFirst,
    int? burstCount,
    CmdResult? res,
  }) =>
      CamStatus(
        film: film ?? this.film,
        digital: digital ?? this.digital,
        frames: frames ?? this.frames,
        total: total ?? this.total,
        developed: developed ?? this.developed,
        flash: flash ?? this.flash,
        flat: flat ?? this.flat,
        wifi: wifi ?? this.wifi,
        pair: pair ?? this.pair,
        bonds: bonds ?? this.bonds,
        size: size ?? this.size,
        sizeMax: sizeMax ?? this.sizeMax,
        digitalSeq: digitalSeq ?? this.digitalSeq,
        idleSec: idleSec ?? this.idleSec,
        power: power ?? this.power,
        sdFreeMb: sdFreeMb ?? this.sdFreeMb,
        sdTotalMb: sdTotalMb ?? this.sdTotalMb,
        lastKb: lastKb ?? this.lastKb,
        timerLeft: timerLeft ?? this.timerLeft,
        intervalSec: intervalSec ?? this.intervalSec,
        intervalCount: intervalCount ?? this.intervalCount,
        intervalTotal: intervalTotal ?? this.intervalTotal,
        firmware: firmware ?? this.firmware,
        expUs: expUs ?? this.expUs,
        iso: iso ?? this.iso,
        wb: wb ?? this.wb,
        lock: lock ?? this.lock,
        bracket: bracket ?? this.bracket,
        quality: quality ?? this.quality,
        lastExpUs: lastExpUs ?? this.lastExpUs,
        lastIso: lastIso ?? this.lastIso,
        liveFps10: liveFps10 ?? this.liveFps10,
        night: night ?? this.night,
        battery: battery ?? this.battery,
        batteryMv: batteryMv ?? this.batteryMv,
        rollCount: rollCount ?? this.rollCount,
        burstFirst: burstFirst ?? this.burstFirst,
        burstCount: burstCount ?? this.burstCount,
        res: res ?? this.res,
      );
}

const wbNames = ['Auto', 'Sunny', 'Cloudy (warm)', 'Office', 'Home (cool)'];

/// Bytes per film in the Presets characteristic (protocol v2).
const presetStride = 8;

/// ISP parameters of one film (what the OV2640 applies before JPEG).
class FilmParams {
  final int brightness, saturation, contrast, effect;

  /// White balance preset 0..4 (auto, sunny, cloudy, office, home).
  final int wb;

  /// Exposure compensation -2..2.
  final int ae;

  /// AGC gain ceiling 0..6, or -1 = sensor default.
  final int gain;

  const FilmParams(this.brightness, this.saturation, this.contrast, this.effect,
      [this.wb = 0, this.ae = 0, this.gain = -1]);

  static bool valid(FilmParams f) =>
      f.brightness >= -2 && f.brightness <= 2 &&
      f.saturation >= -2 && f.saturation <= 2 &&
      f.contrast >= -2 && f.contrast <= 2 &&
      f.effect >= 0 && f.effect <= 6 &&
      f.wb >= 0 && f.wb <= 4 &&
      f.ae >= -2 && f.ae <= 2 &&
      f.gain >= -1 && f.gain <= 6;

  FilmParams copyWith({int? brightness, int? saturation, int? contrast, int? effect, int? wb, int? ae, int? gain}) =>
      FilmParams(brightness ?? this.brightness, saturation ?? this.saturation,
          contrast ?? this.contrast, effect ?? this.effect, wb ?? this.wb, ae ?? this.ae, gain ?? this.gain);

  @override
  bool operator ==(Object other) =>
      other is FilmParams &&
      other.brightness == brightness &&
      other.saturation == saturation &&
      other.contrast == contrast &&
      other.effect == effect &&
      other.wb == wb &&
      other.ae == ae &&
      other.gain == gain;
  @override
  int get hashCode => Object.hash(brightness, saturation, contrast, effect, wb, ae, gain);
}

/// Presets characteristic: [presetStride] × int8 per film, in Films order:
/// brightness, saturation, contrast, effect, wb, ae, gain, reserved(0).
Uint8List encodePresets(List<FilmParams> p) {
  final out = Uint8List(p.length * presetStride);
  final v = ByteData.sublistView(out);
  for (var i = 0; i < p.length; i++) {
    final o = i * presetStride;
    v.setInt8(o, p[i].brightness);
    v.setInt8(o + 1, p[i].saturation);
    v.setInt8(o + 2, p[i].contrast);
    v.setInt8(o + 3, p[i].effect);
    v.setInt8(o + 4, p[i].wb);
    v.setInt8(o + 5, p[i].ae);
    v.setInt8(o + 6, p[i].gain);
  }
  return out;
}

List<FilmParams> decodePresets(List<int> bytes) {
  final v = ByteData.sublistView(Uint8List.fromList(bytes));
  return [
    for (var o = 0; o + presetStride <= bytes.length; o += presetStride)
      FilmParams(v.getInt8(o), v.getInt8(o + 1), v.getInt8(o + 2), v.getInt8(o + 3),
          v.getInt8(o + 4), v.getInt8(o + 5), v.getInt8(o + 6))
  ];
}

List<String> parseFilms(List<int> bytes) =>
    utf8.decode(bytes).split(',').where((s) => s.isNotEmpty).toList();

/// What the sensor is set to in Flat mode (mirrors FLAT in camera.ino).
const flatSensor = FilmParams(0, -1, -1, 0, 0, 0, -1);

/// Typical JPEG size per photo size, for the estimate before the first photo of a session.
const _typicalKb = {'qvga': 12, 'vga': 35, 'svga': 50, 'xga': 80, 'sxga': 120, 'uxga': 180};

enum SdState { unknown, missing, full, low, ok }

/// What the status says about the SD card: how many photos still fit, and whether to warn.
({SdState state, int? photosLeft, String text}) sdSummary(CamStatus s) {
  final free = s.sdFreeMb, total = s.sdTotalMb;
  if (free == null || total == null) return (state: SdState.unknown, photosLeft: null, text: '');
  if (free < 0 || total <= 0) return (state: SdState.missing, photosLeft: 0, text: "No SD card: photos can't be saved");
  final per = (s.lastKb ?? 0) > 0 ? s.lastKb! : (_typicalKb[s.size] ?? 50);
  // The camera refuses below 2 MB, so that part does not count.
  final left = free <= 2 ? 0 : ((free - 2) * 1024) ~/ per;
  String size(int mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '$mb MB';
  if (left == 0) return (state: SdState.full, photosLeft: 0, text: 'SD card full: delete or move photos to shoot again');
  final text = 'SD ${size(free)} free of ${size(total)} · ~$left photos left';
  return (state: left < 50 ? SdState.low : SdState.ok, photosLeft: left, text: left < 50 ? 'SD card almost full · ~$left photos left' : text);
}

// ---- Pro mode (pro.ino) ----

/// Shutter speeds offered in pro mode, in µs (the camera converts to sensor lines, so they are
/// approximate). The OV2640 cannot expose longer than about 1/15 s.
const shutterSteps = <({int us, String label})>[
  (us: 500, label: '1/2000'),
  (us: 1000, label: '1/1000'),
  (us: 2000, label: '1/500'),
  (us: 4000, label: '1/250'),
  (us: 8000, label: '1/125'),
  (us: 16667, label: '1/60'),
  (us: 33333, label: '1/30'),
  (us: 66667, label: '1/15'),
];

/// Longer shutter speeds, offered in night mode (the sensor runs slower): up to 1/4 s, or 1/2 s in Night+.
const nightShutterSteps = <({int us, String label})>[
  (us: 125000, label: '1/8'),
  (us: 250000, label: '1/4'),
  (us: 500000, label: '1/2'),
];

const nightNames = ['Off', 'Night', 'Night+'];

/// Shutter choices for the night level (the slowest ones only when the sensor can expose that long).
List<({int us, String label})> shutterChoices(int night) => [
      ...shutterSteps,
      if (night >= 1) ...nightShutterSteps.where((s) => s.us <= (night >= 2 ? 500000 : 250000)),
    ];

const isoSteps = [100, 200, 400, 800, 1600, 3200];

/// JPEG quality choices, index = status `q`.
const qualityNames = ['Fine', 'Normal', 'Basic'];

String shutterLabel(int us) {
  for (final s in [...shutterSteps, ...nightShutterSteps]) {
    if (s.us == us) return s.label;
  }
  return us >= 1000000 ? '${us ~/ 1000000} s' : '1/${(1000000 / us).round()}';
}

/// One line about the pro settings in use, '' when everything is automatic.
String proSummary(CamStatus s) => [
      if ((s.expUs ?? 0) > 0) shutterLabel(s.expUs!),
      if (s.iso > 0) 'ISO ${s.iso}',
      if (s.wb >= 0) 'WB ${wbNames[s.wb]}',
      if (s.lock == 2) 'AE-L',
      if (s.lock == 1) 'locking…',
      if (s.bracket) 'Bracketing',
      if (s.night > 0) nightNames[s.night.clamp(0, 2)],
    ].join(' · ');

/// "1/120 s · ISO 400" for the newest photo, '' when the camera does not say.
String lastShotLine(CamStatus s) => [
      if (s.lastExpUs > 0) '${s.lastExpUs >= 500000 ? (s.lastExpUs / 1000000).toStringAsFixed(1) : shutterLabel(_nearestStop(s.lastExpUs))} s',
      if (s.lastIso > 0) 'ISO ${s.lastIso}',
    ].join(' · ');

/// Measured times are not round: show them like a camera would, 1/N with N rounded to 2 digits.
int _nearestStop(int us) {
  final n = 1000000 / us;
  if (n < 10) return (1000000 / n.round()).round();
  final mag = n < 100 ? 1 : n < 1000 ? 10 : 100;
  return (1000000 / ((n / mag).round() * mag)).round();
}

/// "Battery 76 % · 3.92 V", '' when no gauge is fitted.
String batteryLine(CamStatus s) => s.battery < 0
    ? ''
    : 'Battery ${s.battery} %${s.batteryMv > 0 ? ' · ${(s.batteryMv / 1000).toStringAsFixed(2)} V' : ''}';

/// Below this the camera refuses its hotspot (BATTERY_LOW_WIFI_PCT in config.h).
const batteryLowWifiPct = 10;

/// Why the camera just refused `wifi:1`, or null.
String? wifiRefusal(CamStatus s) => s.res == CmdResult.blocked && s.battery >= 0 && s.battery < batteryLowWifiPct
    ? 'Battery too low for Wi-Fi (${s.battery} %): charge the camera first'
    : null;
