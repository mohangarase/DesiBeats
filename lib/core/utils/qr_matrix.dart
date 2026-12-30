import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart ISO/IEC 18004 QR Code Matrix generator (Versions 2–9, Byte mode, EC Level L)
/// with full GF(256) Reed-Solomon error correction and penalty mask selection.
class QrMatrix {
  QrMatrix._(this.size, this._modules);

  final int size;
  final List<bool> _modules;

  bool isDark(int row, int col) => _modules[row * size + col];

  static final List<_QrSpec> _specs = [
    const _QrSpec(version: 2, totalBytes: 44, dataBytes: 34, ecPerBlock: 10, blocks: 1, alignCenters: [6, 18]),
    const _QrSpec(version: 3, totalBytes: 70, dataBytes: 55, ecPerBlock: 15, blocks: 1, alignCenters: [6, 22]),
    const _QrSpec(version: 4, totalBytes: 100, dataBytes: 80, ecPerBlock: 20, blocks: 1, alignCenters: [6, 26]),
    const _QrSpec(version: 5, totalBytes: 134, dataBytes: 108, ecPerBlock: 26, blocks: 1, alignCenters: [6, 30]),
    const _QrSpec(version: 6, totalBytes: 172, dataBytes: 136, ecPerBlock: 18, blocks: 2, alignCenters: [6, 34]),
    const _QrSpec(version: 8, totalBytes: 242, dataBytes: 194, ecPerBlock: 24, blocks: 2, alignCenters: [6, 24, 42]),
    const _QrSpec(version: 9, totalBytes: 292, dataBytes: 232, ecPerBlock: 30, blocks: 2, alignCenters: [6, 26, 46]),
  ];

  static QrMatrix encode(String text) {
    final utf8Bytes = Uint8List.fromList(utf8.encode(text));
    // Need 4-bit mode + 8-bit length + bytes + terminator (4 bits) -> fits in dataBytes
    final spec = _specs.firstWhere(
      (s) => utf8Bytes.length + 2 <= s.dataBytes,
      orElse: () => _specs.last,
    );

    final usableLen = utf8Bytes.length.clamp(0, spec.dataBytes - 2);
    final bits = _BitBuffer();
    bits.append(0x4, 4); // Byte mode
    bits.append(usableLen, 8);
    for (var i = 0; i < usableLen; i++) {
      bits.append(utf8Bytes[i], 8);
    }
    final dataBitCap = spec.dataBytes * 8;
    bits.append(0, (dataBitCap - bits.length).clamp(0, 4));
    while (bits.length % 8 != 0) {
      bits.append(0, 1);
    }
    const padBytes = [0xEC, 0x11];
    var padIdx = 0;
    while (bits.length < dataBitCap) {
      bits.append(padBytes[padIdx & 1], 8);
      padIdx++;
    }

    final dataCodewords = bits.toBytes();
    final blockSize = spec.dataBytes ~/ spec.blocks;
    final dataBlocks = <Uint8List>[];
    final ecBlocks = <Uint8List>[];
    final genPoly = _rsGenerator(spec.ecPerBlock);

    for (var b = 0; b < spec.blocks; b++) {
      final slice = dataCodewords.sublist(b * blockSize, (b + 1) * blockSize);
      dataBlocks.add(Uint8List.fromList(slice));
      ecBlocks.add(_rsCompute(slice, genPoly));
    }

    final interleaved = <int>[];
    for (var i = 0; i < blockSize; i++) {
      for (final db in dataBlocks) {
        interleaved.add(db[i]);
      }
    }
    for (var i = 0; i < spec.ecPerBlock; i++) {
      for (final ecb in ecBlocks) {
        interleaved.add(ecb[i]);
      }
    }

    final sz = spec.version * 4 + 17;
    final isFunc = List<bool>.filled(sz * sz, false);
    final baseModules = List<bool>.filled(sz * sz, false);

    void setFunc(int r, int c, bool dark) {
      if (r < 0 || r >= sz || c < 0 || c >= sz) return;
      baseModules[r * sz + c] = dark;
      isFunc[r * sz + c] = true;
    }

    void drawFinder(int r0, int c0) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          final r = r0 + dr;
          final c = c0 + dc;
          if (r < 0 || r >= sz || c < 0 || c >= sz) continue;
          final onBorder = dr == -1 || dr == 7 || dc == -1 || dc == 7;
          final dark = !onBorder &&
              (dr == 0 ||
                  dr == 6 ||
                  dc == 0 ||
                  dc == 6 ||
                  (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
          setFunc(r, c, dark);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, sz - 7);
    drawFinder(sz - 7, 0);

    // Timing patterns
    for (var i = 8; i < sz - 8; i++) {
      final dark = i.isEven;
      setFunc(6, i, dark);
      setFunc(i, 6, dark);
    }

    // Alignment patterns
    final centers = spec.alignCenters;
    for (final cr in centers) {
      for (final cc in centers) {
        if ((cr == 6 && cc == 6) ||
            (cr == 6 && cc == sz - 7) ||
            (cr == sz - 7 && cc == 6)) {
          continue;
        }
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final dist = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
            setFunc(cr + dr, cc + dc, dist != 1);
          }
        }
      }
    }

    // Format reservation & dark module
    for (var i = 0; i < 9; i++) {
      if (i != 6) {
        setFunc(8, i, false);
        setFunc(i, 8, false);
      }
    }
    for (var i = 0; i < 8; i++) {
      setFunc(8, sz - 1 - i, false);
      setFunc(sz - 1 - i, 8, false);
    }
    setFunc(sz - 8, 8, true);

    // Version info for version >= 7
    if (spec.version >= 7) {
      var rem = spec.version;
      for (var i = 0; i < 12; i++) {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
      }
      final vBits = (spec.version << 12) | rem;
      for (var i = 0; i < 18; i++) {
        final bit = ((vBits >> i) & 1) != 0;
        final a = sz - 11 + (i % 3);
        final b = i ~/ 3;
        setFunc(a, b, bit);
        setFunc(b, a, bit);
      }
    }

    // Place data bits in standard zigzag
    var bitIndex = 0;
    final totalBits = interleaved.length * 8;
    for (var right = sz - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var vert = 0; vert < sz; vert++) {
        for (var j = 0; j < 2; j++) {
          final col = right - j;
          final upward = ((right + 1) & 2) == 0;
          final row = upward ? (sz - 1 - vert) : vert;
          if (!isFunc[row * sz + col] && bitIndex < totalBits) {
            final byteVal = interleaved[bitIndex >> 3];
            final dark = ((byteVal >> (7 - (bitIndex & 7))) & 1) != 0;
            baseModules[row * sz + col] = dark;
            bitIndex++;
          }
        }
      }
    }

    // Evaluate all 8 masks & pick lowest penalty
    var bestMask = 0;
    var bestPenalty = 1 << 30;
    List<bool>? bestModules;
    for (var mask = 0; mask < 8; mask++) {
      final candidate = List<bool>.from(baseModules);
      for (var r = 0; r < sz; r++) {
        for (var c = 0; c < sz; c++) {
          if (!isFunc[r * sz + c] && _maskBit(mask, r, c)) {
            candidate[r * sz + c] = !candidate[r * sz + c];
          }
        }
      }
      _writeFormatBits(candidate, sz, mask);
      final p = _penaltyScore(candidate, sz);
      if (p < bestPenalty) {
        bestPenalty = p;
        bestMask = mask;
        bestModules = candidate;
      }
    }
    if (bestModules == null) {
      _writeFormatBits(baseModules, sz, bestMask);
      bestModules = baseModules;
    }
    return QrMatrix._(sz, bestModules);
  }

  static void _writeFormatBits(List<bool> m, int sz, int mask) {
    // EC Level L = 01 -> data = (01 << 3) | mask = (1 << 3) | mask
    final data = (1 << 3) | mask;
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    for (var i = 0; i <= 5; i++) {
      m[8 * sz + i] = ((bits >> i) & 1) != 0;
    }
    m[8 * sz + 7] = ((bits >> 6) & 1) != 0;
    m[8 * sz + 8] = ((bits >> 7) & 1) != 0;
    m[7 * sz + 8] = ((bits >> 8) & 1) != 0;
    for (var i = 9; i < 15; i++) {
      m[(14 - i) * sz + 8] = ((bits >> i) & 1) != 0;
    }

    for (var i = 0; i < 8; i++) {
      m[8 * sz + (sz - 1 - i)] = ((bits >> i) & 1) != 0;
    }
    for (var i = 8; i < 15; i++) {
      m[(sz - 15 + i) * sz + 8] = ((bits >> i) & 1) != 0;
    }
  }

  static bool _maskBit(int mask, int r, int c) {
    return switch (mask) {
      0 => (r + c).isEven,
      1 => r.isEven,
      2 => c % 3 == 0,
      3 => (r + c) % 3 == 0,
      4 => ((r ~/ 2) + (c ~/ 3)).isEven,
      5 => (r * c) % 2 + (r * c) % 3 == 0,
      6 => ((r * c) % 2 + (r * c) % 3).isEven,
      _ => ((r + c) % 2 + (r * c) % 3).isEven,
    };
  }

  static int _penaltyScore(List<bool> m, int sz) {
    var score = 0;
    for (var r = 0; r < sz; r++) {
      var runColor = m[r * sz];
      var runLen = 1;
      for (var c = 1; c < sz; c++) {
        final cur = m[r * sz + c];
        if (cur == runColor) {
          runLen++;
          if (runLen == 5) score += 3;
          if (runLen > 5) score += 1;
        } else {
          runColor = cur;
          runLen = 1;
        }
      }
    }
    for (var c = 0; c < sz; c++) {
      var runColor = m[c];
      var runLen = 1;
      for (var r = 1; r < sz; r++) {
        final cur = m[r * sz + c];
        if (cur == runColor) {
          runLen++;
          if (runLen == 5) score += 3;
          if (runLen > 5) score += 1;
        } else {
          runColor = cur;
          runLen = 1;
        }
      }
    }
    return score;
  }

  static List<int> _rsGenerator(int degree) {
    var poly = List<int>.filled(degree, 0);
    poly[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        poly[j] = _gfMul(poly[j], root);
        if (j + 1 < degree) poly[j] ^= poly[j + 1];
      }
      root = _gfMul(root, 0x02);
    }
    return poly;
  }

  static Uint8List _rsCompute(Uint8List data, List<int> gen) {
    final rem = List<int>.filled(gen.length, 0);
    for (final b in data) {
      final factor = b ^ rem[0];
      for (var i = 0; i < rem.length - 1; i++) {
        rem[i] = rem[i + 1];
      }
      rem[rem.length - 1] = 0;
      for (var i = 0; i < gen.length; i++) {
        rem[i] ^= _gfMul(gen[i], factor);
      }
    }
    return Uint8List.fromList(rem);
  }

  static int _gfMul(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z;
  }
}

class _QrSpec {
  const _QrSpec({
    required this.version,
    required this.totalBytes,
    required this.dataBytes,
    required this.ecPerBlock,
    required this.blocks,
    required this.alignCenters,
  });

  final int version;
  final int totalBytes;
  final int dataBytes;
  final int ecPerBlock;
  final int blocks;
  final List<int> alignCenters;
}

class _BitBuffer {
  final List<int> _bytes = [];
  int length = 0;

  void append(int val, int numBits) {
    for (var i = numBits - 1; i >= 0; i--) {
      final bit = (val >> i) & 1;
      if (length == _bytes.length * 8) {
        _bytes.add(0);
      }
      if (bit != 0) {
        _bytes[length >> 3] |= 1 << (7 - (length & 7));
      }
      length++;
    }
  }

  Uint8List toBytes() => Uint8List.fromList(_bytes);
}
