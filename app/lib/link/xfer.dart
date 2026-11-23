import 'dart:typed_data';

/// zlib-compatible CRC32 (what the camera's ROM `crc32_le(0, ...)` computes).
class Crc32 {
  static final _table = () {
    final t = Uint32List(256);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
      }
      t[n] = c;
    }
    return t;
  }();

  static int update(int crc, List<int> data, [int start = 0, int? end]) {
    var c = crc ^ 0xFFFFFFFF;
    for (var i = start; i < (end ?? data.length); i++) {
      c = _table[(c ^ data[i]) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static int of(List<int> data) => update(0, data);
}

class XferException implements Exception {
  final String message;
  const XferException(this.message);
  @override
  String toString() => message;
}

/// Puts the Xfer notifications back together (docs/ble-protocol.md):
/// `[type u8][seq u16 LE][payload]`, type 0 DATA, 1 HEAD, 2 END, 3 ERR.
/// Throws [XferException] on a gap, a wrong length or a wrong CRC.
class XferAssembler {
  XferAssembler({this.onProgress});

  final void Function(int got, int? total)? onProgress;
  final _buf = BytesBuilder(copy: false);
  int? total; // null until HEAD, or when the camera does not know it (list)
  int _seq = 0;
  int _crc = 0;
  int _got = 0;
  bool done = false;

  Uint8List get bytes => _buf.toBytes();

  static int _u32(List<int> p, int i) => p[i] | p[i + 1] << 8 | p[i + 2] << 16 | p[i + 3] << 24;

  void add(List<int> p) {
    if (done) return;
    if (p.length < 3) throw const XferException('Short packet');
    final seq = p[1] | p[2] << 8;
    switch (p[0]) {
      case 1:
        if (p.length < 7) throw const XferException('Short header');
        final t = _u32(p, 3);
        total = t == 0xFFFFFFFF ? null : t;
        onProgress?.call(0, total);
      case 0:
        if (seq != _seq) throw XferException('Lost a packet (got $seq, expected $_seq)');
        _seq = (_seq + 1) & 0xFFFF;
        _buf.add(p.sublist(3));
        _crc = Crc32.update(_crc, p, 3);
        _got += p.length - 3;
        onProgress?.call(_got, total);
      case 2:
        if (p.length < 11) throw const XferException('Short end');
        if (_u32(p, 7) != _got) throw XferException('Length mismatch ($_got of ${_u32(p, 7)})');
        if (_u32(p, 3) != _crc) throw const XferException('Checksum mismatch');
        if (total != null && total != _got) throw XferException('Length mismatch ($_got of $total)');
        done = true;
      case 3:
        final code = p.length > 3 ? p[3] : 0;
        throw XferException(code == 1 ? 'Photo not found on the camera' : 'Camera storage not ready');
      default:
        throw const XferException('Unknown packet');
    }
  }
}
