import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import '../look/date_stamp.dart';

/// A position from the phone.
class GeoFix {
  const GeoFix(this.lat, this.lon, {this.alt, required this.time});
  final double lat, lon;
  final double? alt;   // metres above sea level, when known
  final DateTime time;
}

abstract class LocationSource {
  /// Asks for the location permission if needed. False when refused.
  Future<bool> permit();

  /// The phone's position now (or a recent one), null when unknown.
  Future<GeoFix?> current();
}

/// MainActivity.kt, channel "charmcam/location" (LocationManager, no Play services needed).
class AndroidLocation implements LocationSource {
  static const _ch = MethodChannel('charmcam/location');

  @override
  Future<bool> permit() async => await _ch.invokeMethod<bool>('permit') ?? false;

  @override
  Future<GeoFix?> current() async {
    final m = await _ch.invokeMapMethod<String, Object?>('current');
    if (m == null) return null;
    return GeoFix((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble(),
        alt: (m['alt'] as num?)?.toDouble(), time: DateTime.fromMillisecondsSinceEpoch((m['time'] as num).toInt()));
  }
}

/// The user's switch, off by default. Turning it on asks for the permission first.
class GeotagPref extends ChangeNotifier {
  GeotagPref(this.source, [this._prefs]) : _on = _prefs?.getBool(_k) ?? false;
  static const _k = 'geo.on';
  final LocationSource source;
  final SharedPreferences? _prefs;
  bool _on;
  bool get on => _on;

  /// Returns the new state (stays off when the permission is refused).
  Future<bool> set(bool v) async {
    if (v && !await source.permit()) v = false;
    if (v != _on) {
      _on = v;
      _prefs?.setBool(_k, v);
      notifyListeners();
    }
    return _on;
  }

  GeoFix? _cache;

  /// Adds the phone's position to [jpeg] when the photo was taken in the last [window]: the
  /// phone was then next to the camera. Older photos, photos without a date, or no fix: unchanged.
  /// Never re-encodes the picture (the EXIF segment is swapped).
  Future<Uint8List> apply(Uint8List jpeg, {DateTime? now, Duration window = const Duration(minutes: 30)}) async {
    if (!_on) return jpeg;
    final exif = img.decodeJpgExif(jpeg);
    final taken = exif == null ? null : captureDate(exif);
    final t = now ?? DateTime.now();
    if (taken == null || t.difference(taken).abs() > window) return jpeg;
    var fix = _cache;
    if (fix == null || t.difference(fix.time).abs() > const Duration(minutes: 2)) {
      try {
        fix = await source.current();
      } catch (_) {
        fix = null;
      }
      _cache = fix;
    }
    if (fix == null || t.difference(fix.time).abs() > window) return jpeg;
    return addGps(jpeg, fix) ?? jpeg;
  }
}

/// [jpeg] with GPS latitude / longitude (and altitude when known) in its EXIF. Null if it cannot be read.
Uint8List? addGps(Uint8List jpeg, GeoFix f) {
  final exif = img.decodeJpgExif(jpeg) ?? img.ExifData();
  final gps = exif.gpsIfd;
  img.IfdValueRational dms(double v) {
    v = v.abs();
    final d = v.floor();
    final mFull = (v - d) * 60;
    final m = mFull.floor();
    final s = ((mFull - m) * 60 * 1000).round();
    return img.IfdValueRational.list([img.Rational(d, 1), img.Rational(m, 1), img.Rational(s, 1000)]);
  }

  gps[0x0000] = img.IfdByteValue.list(Uint8List.fromList([2, 3, 0, 0]));   // GPSVersionID 2.3.0.0
  gps[0x0001] = img.IfdValueAscii(f.lat >= 0 ? 'N' : 'S');
  gps[0x0002] = dms(f.lat);
  gps[0x0003] = img.IfdValueAscii(f.lon >= 0 ? 'E' : 'W');
  gps[0x0004] = dms(f.lon);
  if (f.alt != null) {
    gps[0x0005] = img.IfdByteValue(f.alt! < 0 ? 1 : 0);   // below / above sea level
    gps[0x0006] = img.IfdValueRational((f.alt!.abs() * 10).round(), 10);
  }
  return img.injectJpgExif(jpeg, exif);
}
