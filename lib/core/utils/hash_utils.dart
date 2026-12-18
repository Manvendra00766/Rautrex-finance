import 'dart:convert';
import 'dart:typed_data';

/// Pure Dart utility functions for hashing and deduplication.
/// Implements standard FIPS 180-4 SHA-256 with zero third-party dependencies.
class HashUtils {
  HashUtils._();

  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int x, int n) =>
      (((x & 0xFFFFFFFF) >>> n) | ((x & 0xFFFFFFFF) << (32 - n))) & 0xFFFFFFFF;

  static int _shr(int x, int n) => ((x & 0xFFFFFFFF) >>> n) & 0xFFFFFFFF;

  static int _ch(int x, int y, int z) =>
      ((x & y) ^ ((~x & 0xFFFFFFFF) & z)) & 0xFFFFFFFF;

  static int _maj(int x, int y, int z) =>
      ((x & y) ^ (x & z) ^ (y & z)) & 0xFFFFFFFF;

  static int _sigma0(int x) =>
      (_rotr(x, 2) ^ _rotr(x, 13) ^ _rotr(x, 22)) & 0xFFFFFFFF;

  static int _sigma1(int x) =>
      (_rotr(x, 6) ^ _rotr(x, 11) ^ _rotr(x, 25)) & 0xFFFFFFFF;

  static int _gamma0(int x) =>
      (_rotr(x, 7) ^ _rotr(x, 18) ^ _shr(x, 3)) & 0xFFFFFFFF;

  static int _gamma1(int x) =>
      (_rotr(x, 17) ^ _rotr(x, 19) ^ _shr(x, 10)) & 0xFFFFFFFF;

  /// Returns 64-character lowercase hexadecimal SHA-256 hash of [input].
  static String sha256Hex(String input) {
    final bytes = utf8.encode(input);
    final bitLength = bytes.length * 8;

    // Pre-processing (Padding)
    final mod = (bytes.length + 1) % 64;
    final paddingLength = (mod <= 56) ? (56 - mod) : (56 + 64 - mod);
    final totalLength = bytes.length + 1 + paddingLength + 8;
    final buffer = Uint8List(totalLength);

    buffer.setRange(0, bytes.length, bytes);
    buffer[bytes.length] = 0x80;

    final bd = ByteData.sublistView(buffer);
    bd.setUint64(totalLength - 8, bitLength, Endian.big);

    // Initial hash values
    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);

    // Process each 64-byte block
    for (var i = 0; i < totalLength; i += 64) {
      for (var t = 0; t < 16; t++) {
        w[t] = bd.getUint32(i + (t * 4), Endian.big);
      }
      for (var t = 16; t < 64; t++) {
        final s0 = _gamma0(w[t - 15]);
        final s1 = _gamma1(w[t - 2]);
        w[t] = (w[t - 16] + s0 + w[t - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var t = 0; t < 64; t++) {
        final t1 = (h + _sigma1(e) + _ch(e, f, g) + _k[t] + w[t]) & 0xFFFFFFFF;
        final t2 = (_sigma0(a) + _maj(a, b, c)) & 0xFFFFFFFF;
        h = g;
        g = f;
        f = e;
        e = (d + t1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (t1 + t2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final hexBuffer = StringBuffer();
    for (final val in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      hexBuffer.write(val.toRadixString(16).padLeft(8, '0'));
    }
    return hexBuffer.toString();
  }

  /// Computes deduplication key for a transaction without reading raw message text.
  /// Primary key: Normalized UPI reference number with direction, e.g. "upi:412345678901:debit".
  /// Fallback key: SHA-256 hash of (amount, direction, timestamp in ms, sender/sourceApp/accountHint).
  static String computeDedupeKey({
    String? upiRef,
    required String direction,
    required int amount,
    required DateTime timestamp,
    String? sender,
    String? accountHint,
    String? sourceApp,
    String? notificationKey,
  }) {
    final cleanedUpi = upiRef?.trim().toUpperCase();
    final dir = direction.trim().toLowerCase();
    if (cleanedUpi != null && cleanedUpi.isNotEmpty) {
      return 'upi:$cleanedUpi:$dir';
    }

    final cleanNotifKey = notificationKey?.trim();
    if (cleanNotifKey != null && cleanNotifKey.isNotEmpty) {
      final cleanApp = sourceApp?.trim() ?? '';
      final notifPayload = '$amount:$dir:notif:$cleanApp:$cleanNotifKey';
      return 'fallback:${sha256Hex(notifPayload)}';
    }

    final cleanSender = sender?.trim().toUpperCase() ?? '';
    final cleanApp = sourceApp?.trim() ?? '';
    final cleanAcct = accountHint?.trim().toUpperCase() ?? '';
    final payload =
        '$amount:$dir:${timestamp.millisecondsSinceEpoch}:$cleanSender:$cleanApp:$cleanAcct';
    return 'fallback:${sha256Hex(payload)}';
  }
}
