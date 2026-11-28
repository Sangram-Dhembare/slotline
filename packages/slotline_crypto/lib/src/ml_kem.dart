import 'dart:math';
import 'dart:typed_data';

// ============================================================================
// Keccak and FIPS 202 Sponges (SHA3-256, SHA3-512, SHAKE128, SHAKE256)
// ============================================================================

/// Implements Keccak-p[1600, 24] and FIPS 202 SHA3 / SHAKE functions.
abstract final class Keccak {
  static const List<int> _rc = <int>[
    0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
    0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
    0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
  ];

  static const List<int> _rhoOffsets = <int>[
    0, 1, 62, 28, 27, 36, 44, 6, 55, 20, 3, 10, 43, 25, 39, 41, 45, 15, 21, 8,
    18, 2, 61, 56, 14,
  ];

  static const List<int> _piPositions = <int>[
    0, 10, 20, 5, 15, 16, 1, 11, 21, 6, 7, 17, 2, 12, 22, 23, 8, 18, 3, 13,
    14, 24, 9, 19, 4,
  ];

  static int _rol64(int val, int shift) {
    final s = shift & 63;
    if (s == 0) return val;
    return ((val << s) | (val >>> (64 - s))) & -1;
  }

  static void _permute(Uint64List state) {
    final c = Uint64List(5);
    final d = Uint64List(5);
    final b = Uint64List(25);

    for (var round = 0; round < 24; round++) {
      for (var x = 0; x < 5; x++) {
        c[x] = state[x] ^ state[x + 5] ^ state[x + 10] ^ state[x + 15] ^ state[x + 20];
      }
      for (var x = 0; x < 5; x++) {
        d[x] = c[(x + 4) % 5] ^ _rol64(c[(x + 1) % 5], 1);
      }
      for (var i = 0; i < 25; i++) {
        state[i] ^= d[i % 5];
      }

      for (var i = 0; i < 25; i++) {
        b[_piPositions[i]] = _rol64(state[i], _rhoOffsets[i]);
      }

      for (var y = 0; y < 25; y += 5) {
        for (var x = 0; x < 5; x++) {
          state[y + x] = b[y + x] ^ ((~b[y + ((x + 1) % 5)]) & b[y + ((x + 2) % 5)]);
        }
      }

      state[0] ^= _rc[round];
    }
  }

  /// Generic Keccak sponge construction.
  static Uint8List sponge({
    required Uint8List input,
    required int rateBytes,
    required int delimByte,
    required int outputBytes,
  }) {
    final state = Uint64List(25);
    final stateBytes = Uint8List.view(state.buffer);

    var inOffset = 0;
    while (inOffset + rateBytes <= input.length) {
      for (var i = 0; i < rateBytes; i++) {
        stateBytes[i] ^= input[inOffset + i];
      }
      _permute(state);
      inOffset += rateBytes;
    }

    final rem = input.length - inOffset;
    for (var i = 0; i < rem; i++) {
      stateBytes[i] ^= input[inOffset + i];
    }
    stateBytes[rem] ^= delimByte;
    stateBytes[rateBytes - 1] ^= 0x80;
    _permute(state);

    final out = Uint8List(outputBytes);
    var outOffset = 0;
    while (outOffset < outputBytes) {
      final block = (outputBytes - outOffset < rateBytes)
          ? (outputBytes - outOffset)
          : rateBytes;
      for (var i = 0; i < block; i++) {
        out[outOffset + i] = stateBytes[i];
      }
      outOffset += block;
      if (outOffset < outputBytes) {
        _permute(state);
      }
    }
    return out;
  }

  /// SHA3-256 hash.
  static Uint8List sha3_256(Uint8List input) =>
      sponge(input: input, rateBytes: 136, delimByte: 0x06, outputBytes: 32);

  /// SHA3-512 hash.
  static Uint8List sha3_512(Uint8List input) =>
      sponge(input: input, rateBytes: 72, delimByte: 0x06, outputBytes: 64);

  /// SHAKE-128 extendable-output function.
  static Uint8List shake128(Uint8List input, int outputBytes) =>
      sponge(input: input, rateBytes: 168, delimByte: 0x1F, outputBytes: outputBytes);

  /// SHAKE-256 extendable-output function.
  static Uint8List shake256(Uint8List input, int outputBytes) =>
      sponge(input: input, rateBytes: 136, delimByte: 0x1F, outputBytes: outputBytes);
}

// ============================================================================
// NIST FIPS 203 Parameters & Tables for ML-KEM-512
// ============================================================================

const int _q = 3329;
const int _k = 2; // Rank 2 for ML-KEM-512

int _bitRev7(int x) {
  var r = 0;
  for (var i = 0; i < 7; i++) {
    r = (r << 1) | ((x >> i) & 1);
  }
  return r;
}

int _modPow(int base, int exp, int mod) {
  var res = 1;
  var b = base % mod;
  var e = exp;
  while (e > 0) {
    if ((e & 1) == 1) res = (res * b) % mod;
    b = (b * b) % mod;
    e >>= 1;
  }
  return res;
}

int _modInv(int a) => _modPow(a, _q - 2, _q);

/// Precomputed 128 roots of unity mod 3329: 17^BitRev7(k) mod 3329.
final List<int> _zetas = List<int>.generate(128, (k) => _modPow(17, _bitRev7(k), _q));

/// Inverse butterfly scaling factors for Algorithm 10 NTT^-1.
final List<int> _zetasInv = List<int>.generate(128, (k) {
  if (k == 0) return 0;
  return (_q - _modInv(_zetas[k])) % _q;
});

/// Multipliers for Algorithm 11 MultiplyNTTs: 17^(2*BitRev7(i) + 1) mod 3329.
final List<int> _gammas = List<int>.generate(128, (i) => _modPow(17, 2 * _bitRev7(i) + 1, _q));

/// FIPS 203 Algorithm 9: Forward Number Theoretic Transform.
Int32List _ntt(Int32List p) {
  final fHat = Int32List.fromList(p);
  var k = 1;
  for (var len = 128; len >= 2; len >>= 1) {
    for (var start = 0; start < 256; start += 2 * len) {
      final zeta = _zetas[k++];
      for (var j = start; j < start + len; j++) {
        final t = (zeta * fHat[j + len]) % _q;
        fHat[j + len] = (fHat[j] - t + _q) % _q;
        fHat[j] = (fHat[j] + t) % _q;
      }
    }
  }
  return fHat;
}

/// FIPS 203 Algorithm 10: Inverse Number Theoretic Transform.
Int32List _nttInv(Int32List fHat) {
  final f = Int32List.fromList(fHat);
  for (var len = 2; len <= 128; len <<= 1) {
    var k = 128 ~/ len;
    for (var start = 0; start < 256; start += 2 * len) {
      final zFactor = _zetasInv[k++];
      for (var j = start; j < start + len; j++) {
        final t = f[j];
        f[j] = (t + f[j + len]) % _q;
        f[j + len] = (zFactor * (f[j + len] - t + _q)) % _q;
      }
    }
  }
  for (var j = 0; j < 256; j++) {
    f[j] = (f[j] * 3303) % _q; // 128^-1 mod 3329
  }
  return f;
}

/// FIPS 203 Algorithm 11: MultiplyNTTs.
Int32List _multiplyNTTs(Int32List fHat, Int32List gHat) {
  final hHat = Int32List(256);
  for (var i = 0; i < 128; i++) {
    final a0 = fHat[2 * i];
    final a1 = fHat[2 * i + 1];
    final b0 = gHat[2 * i];
    final b1 = gHat[2 * i + 1];
    final gamma = _gammas[i];

    // FIPS 203 Algorithm 12: BaseCaseMultiply
    hHat[2 * i] = ((a0 * b0) + (a1 * b1 % _q * gamma)) % _q;
    hHat[2 * i + 1] = ((a0 * b1) + (a1 * b0)) % _q;
  }
  return hHat;
}

/// FIPS 203 SampleNTT via SHAKE-128.
Int32List _sampleNTT(Uint8List seed, int j, int i) {
  final inBytes = Uint8List(seed.length + 2);
  inBytes.setRange(0, seed.length, seed);
  inBytes[seed.length] = j;
  inBytes[seed.length + 1] = i;

  final out = Keccak.shake128(inBytes, 840);
  final a = Int32List(256);
  var count = 0;
  var pos = 0;

  while (count < 256 && pos + 3 <= out.length) {
    final b0 = out[pos];
    final b1 = out[pos + 1];
    final b2 = out[pos + 2];
    pos += 3;

    final d1 = b0 + 256 * (b1 & 0x0F);
    final d2 = (b1 >> 4) + 16 * b2;

    if (d1 < _q && count < 256) {
      a[count++] = d1;
    }
    if (d2 < _q && count < 256) {
      a[count++] = d2;
    }
  }
  return a;
}

/// FIPS 203 SamplePolyCBD for eta = 3.
Int32List _samplePolyCBD3(Uint8List seed, int n) {
  final inBytes = Uint8List(seed.length + 1);
  inBytes.setRange(0, seed.length, seed);
  inBytes[seed.length] = n;

  final b = Keccak.shake256(inBytes, 192); // 64 * 3 = 192 bytes
  final f = Int32List(256);

  for (var i = 0; i < 256; i++) {
    final bitIdx = i * 6;
    var a = 0;
    var c = 0;
    for (var j = 0; j < 3; j++) {
      final bytePos = (bitIdx + j) >> 3;
      final bitPos = (bitIdx + j) & 7;
      if ((b[bytePos] & (1 << bitPos)) != 0) a++;
    }
    for (var j = 0; j < 3; j++) {
      final bytePos = (bitIdx + 3 + j) >> 3;
      final bitPos = (bitIdx + 3 + j) & 7;
      if ((b[bytePos] & (1 << bitPos)) != 0) c++;
    }
    f[i] = (a - c + _q) % _q;
  }
  return f;
}

/// FIPS 203 SamplePolyCBD for eta = 2.
Int32List _samplePolyCBD2(Uint8List seed, int n) {
  final inBytes = Uint8List(seed.length + 1);
  inBytes.setRange(0, seed.length, seed);
  inBytes[seed.length] = n;

  final b = Keccak.shake256(inBytes, 128); // 64 * 2 = 128 bytes
  final f = Int32List(256);

  for (var i = 0; i < 256; i++) {
    final bytePos = i >> 1;
    final val = (i & 1 == 0) ? (b[bytePos] & 0x0F) : (b[bytePos] >> 4);
    final a = (val & 1) + ((val >> 1) & 1);
    final c = ((val >> 2) & 1) + ((val >> 3) & 1);
    f[i] = (a - c + _q) % _q;
  }
  return f;
}

// ============================================================================
// Compression and Serialization Primitives
// ============================================================================

Int32List _compress10(Int32List poly) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i++) {
    out[i] = (((poly[i] << 10) + 1664) ~/ _q) & 0x3FF;
  }
  return out;
}

Int32List _decompress10(Int32List poly) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i++) {
    out[i] = ((poly[i] * _q + 512) >> 10) % _q;
  }
  return out;
}

Int32List _compress4(Int32List poly) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i++) {
    out[i] = (((poly[i] << 4) + 1664) ~/ _q) & 0x0F;
  }
  return out;
}

Int32List _decompress4(Int32List poly) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i++) {
    out[i] = ((poly[i] * _q + 8) >> 4) % _q;
  }
  return out;
}

Uint8List _compress1(Int32List poly) {
  final out = Uint8List(32);
  for (var i = 0; i < 256; i++) {
    final bit = (((poly[i] << 1) + 1664) ~/ _q) & 1;
    out[i >> 3] |= (bit << (i & 7));
  }
  return out;
}

Int32List _decompress1(Uint8List bytes) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i++) {
    final bit = (bytes[i >> 3] >> (i & 7)) & 1;
    out[i] = (bit != 0) ? ((_q + 1) ~/ 2) : 0;
  }
  return out;
}

Uint8List _byteEncode12(List<Int32List> polyVec) {
  final out = Uint8List(polyVec.length * 384);
  var outOffset = 0;
  for (final poly in polyVec) {
    for (var i = 0; i < 256; i += 2) {
      final a = poly[i];
      final b = poly[i + 1];
      out[outOffset++] = a & 0xFF;
      out[outOffset++] = ((a >> 8) & 0x0F) | ((b & 0x0F) << 4);
      out[outOffset++] = (b >> 4) & 0xFF;
    }
  }
  return out;
}

List<Int32List> _byteDecode12(Uint8List bytes, int k) {
  final polyVec = List.generate(k, (_) => Int32List(256));
  var inOffset = 0;
  for (var p = 0; p < k; p++) {
    for (var i = 0; i < 256; i += 2) {
      final b0 = bytes[inOffset++];
      final b1 = bytes[inOffset++];
      final b2 = bytes[inOffset++];
      polyVec[p][i] = b0 | ((b1 & 0x0F) << 8);
      polyVec[p][i + 1] = (b1 >> 4) | (b2 << 4);
    }
  }
  return polyVec;
}

Uint8List _byteEncode10(List<Int32List> polyVec) {
  final out = Uint8List(polyVec.length * 320);
  var outOffset = 0;
  for (final poly in polyVec) {
    for (var i = 0; i < 256; i += 4) {
      final a = poly[i];
      final b = poly[i + 1];
      final c = poly[i + 2];
      final d = poly[i + 3];
      out[outOffset++] = a & 0xFF;
      out[outOffset++] = ((a >> 8) & 0x03) | ((b & 0x3F) << 2);
      out[outOffset++] = ((b >> 6) & 0x0F) | ((c & 0x0F) << 4);
      out[outOffset++] = ((c >> 4) & 0x3F) | ((d & 0x03) << 6);
      out[outOffset++] = (d >> 2) & 0xFF;
    }
  }
  return out;
}

List<Int32List> _byteDecode10(Uint8List bytes, int k) {
  final polyVec = List.generate(k, (_) => Int32List(256));
  var inOffset = 0;
  for (var p = 0; p < k; p++) {
    for (var i = 0; i < 256; i += 4) {
      final b0 = bytes[inOffset++];
      final b1 = bytes[inOffset++];
      final b2 = bytes[inOffset++];
      final b3 = bytes[inOffset++];
      final b4 = bytes[inOffset++];
      polyVec[p][i] = b0 | ((b1 & 0x03) << 8);
      polyVec[p][i + 1] = (b1 >> 2) | ((b2 & 0x0F) << 6);
      polyVec[p][i + 2] = (b2 >> 4) | ((b3 & 0x3F) << 4);
      polyVec[p][i + 3] = (b3 >> 6) | (b4 << 2);
    }
  }
  return polyVec;
}

Uint8List _byteEncode4(Int32List poly) {
  final out = Uint8List(128);
  for (var i = 0; i < 256; i += 2) {
    out[i >> 1] = (poly[i] & 0x0F) | ((poly[i + 1] & 0x0F) << 4);
  }
  return out;
}

Int32List _byteDecode4(Uint8List bytes) {
  final out = Int32List(256);
  for (var i = 0; i < 256; i += 2) {
    final b = bytes[i >> 1];
    out[i] = b & 0x0F;
    out[i + 1] = (b >> 4) & 0x0F;
  }
  return out;
}

// ============================================================================
// Internal K-PKE Layer
// ============================================================================

class _KPKEKeyGenResult {
  final Uint8List ek; // 800 bytes
  final Uint8List dk; // 768 bytes
  _KPKEKeyGenResult(this.ek, this.dk);
}

_KPKEKeyGenResult _kpkeKeyGen(Uint8List d) {
  final inG = Uint8List(33);
  inG.setRange(0, 32, d);
  inG[32] = _k; // k = 2
  final g = Keccak.sha3_512(inG);
  final rho = Uint8List.sublistView(g, 0, 32);
  final sigma = Uint8List.sublistView(g, 32, 64);

  final aHat = List.generate(_k, (_) => List.generate(_k, (_) => Int32List(256)));
  for (var i = 0; i < _k; i++) {
    for (var j = 0; j < _k; j++) {
      aHat[i][j] = _sampleNTT(rho, j, i);
    }
  }

  var n = 0;
  final s = List.generate(_k, (_) => _samplePolyCBD3(sigma, n++));
  final e = List.generate(_k, (_) => _samplePolyCBD3(sigma, n++));

  final sHat = List.generate(_k, (i) => _ntt(s[i]));
  final eHat = List.generate(_k, (i) => _ntt(e[i]));

  final tHat = List.generate(_k, (_) => Int32List(256));
  for (var i = 0; i < _k; i++) {
    for (var j = 0; j < _k; j++) {
      final prod = _multiplyNTTs(aHat[i][j], sHat[j]);
      for (var c = 0; c < 256; c++) {
        tHat[i][c] = (tHat[i][c] + prod[c]) % _q;
      }
    }
    for (var c = 0; c < 256; c++) {
      tHat[i][c] = (tHat[i][c] + eHat[i][c]) % _q;
    }
  }

  final tHatBytes = _byteEncode12(tHat); // 768 bytes
  final ek = Uint8List(800);
  ek.setRange(0, 768, tHatBytes);
  ek.setRange(768, 800, rho);

  final dk = _byteEncode12(sHat); // 768 bytes
  return _KPKEKeyGenResult(ek, dk);
}

Uint8List _kpkeEncrypt(Uint8List ek, Uint8List m, Uint8List r) {
  final tHatBytes = Uint8List.sublistView(ek, 0, 768);
  final rho = Uint8List.sublistView(ek, 768, 800);
  final tHat = _byteDecode12(tHatBytes, _k);

  final aHatT = List.generate(_k, (_) => List.generate(_k, (_) => Int32List(256)));
  for (var i = 0; i < _k; i++) {
    for (var j = 0; j < _k; j++) {
      aHatT[i][j] = _sampleNTT(rho, i, j);
    }
  }

  var n = 0;
  final rVec = List.generate(_k, (_) => _samplePolyCBD3(r, n++));
  final e1 = List.generate(_k, (_) => _samplePolyCBD2(r, n++));
  final e2 = _samplePolyCBD2(r, n++);

  final rHat = List.generate(_k, (i) => _ntt(rVec[i]));

  final u = List.generate(_k, (_) => Int32List(256));
  for (var i = 0; i < _k; i++) {
    final sumProd = Int32List(256);
    for (var j = 0; j < _k; j++) {
      final prod = _multiplyNTTs(aHatT[i][j], rHat[j]);
      for (var c = 0; c < 256; c++) {
        sumProd[c] = (sumProd[c] + prod[c]) % _q;
      }
    }
    final inv = _nttInv(sumProd);
    for (var c = 0; c < 256; c++) {
      u[i][c] = (inv[c] + e1[i][c]) % _q;
    }
  }

  final tDotR = Int32List(256);
  for (var i = 0; i < _k; i++) {
    final prod = _multiplyNTTs(tHat[i], rHat[i]);
    for (var c = 0; c < 256; c++) {
      tDotR[c] = (tDotR[c] + prod[c]) % _q;
    }
  }
  final vInv = _nttInv(tDotR);
  final mu = _decompress1(m);
  final v = Int32List(256);
  for (var c = 0; c < 256; c++) {
    v[c] = (vInv[c] + e2[c] + mu[c]) % _q;
  }

  final c1 = _byteEncode10(u.map(_compress10).toList()); // 640 bytes
  final c2 = _byteEncode4(_compress4(v)); // 128 bytes

  final ct = Uint8List(768);
  ct.setRange(0, 640, c1);
  ct.setRange(640, 768, c2);
  return ct;
}

Uint8List _kpkeDecrypt(Uint8List dk, Uint8List c) {
  final c1 = Uint8List.sublistView(c, 0, 640);
  final c2 = Uint8List.sublistView(c, 640, 768);

  final u = _byteDecode10(c1, _k).map(_decompress10).toList();
  final v = _decompress4(_byteDecode4(c2));
  final sHat = _byteDecode12(dk, _k);

  final uHat = List.generate(_k, (i) => _ntt(u[i]));
  final sDotU = Int32List(256);
  for (var i = 0; i < _k; i++) {
    final prod = _multiplyNTTs(sHat[i], uHat[i]);
    for (var c = 0; c < 256; c++) {
      sDotU[c] = (sDotU[c] + prod[c]) % _q;
    }
  }
  final sDotUInv = _nttInv(sDotU);
  final w = Int32List(256);
  for (var i = 0; i < 256; i++) {
    w[i] = (v[i] - sDotUInv[i] + _q) % _q;
  }
  return _compress1(w);
}

// ============================================================================
// Public ML-KEM-512 Interface
// ============================================================================

/// Represents an ML-KEM-512 keypair.
final class MlKemKeyPair {
  const MlKemKeyPair({
    required this.encapsulationKey,
    required this.decapsulationKey,
  });

  /// The 800-byte public encapsulation key (EK).
  final Uint8List encapsulationKey;

  /// The 1,632-byte private decapsulation key (DK).
  final Uint8List decapsulationKey;
}

/// Represents the output of ML-KEM-512 encapsulation.
final class MlKemEncapsResult {
  const MlKemEncapsResult({
    required this.ciphertext,
    required this.sharedSecret,
  });

  /// The 768-byte KEM ciphertext (CT).
  final Uint8List ciphertext;

  /// The 32-byte shared secret (K).
  final Uint8List sharedSecret;
}

/// Pure Dart implementation of NIST FIPS 203 ML-KEM-512 Key-Encapsulation Mechanism.
abstract final class MlKem512 {
  /// Generates a new ML-KEM-512 keypair using cryptographically secure randomness.
  static MlKemKeyPair generateKeyPair() {
    final random = Random.secure();
    final d = Uint8List(32);
    final z = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      d[i] = random.nextInt(256);
      z[i] = random.nextInt(256);
    }
    return keyGenInternal(d, z);
  }

  /// Deterministic KeyGen with supplied random seeds [d] and [z] (for testing/KATs).
  static MlKemKeyPair keyGenInternal(Uint8List d, Uint8List z) {
    final kpkeKeys = _kpkeKeyGen(d);
    final ek = kpkeKeys.ek; // 800 bytes
    final dkPke = kpkeKeys.dk; // 768 bytes
    final hEk = Keccak.sha3_256(ek); // 32 bytes

    final dk = Uint8List(1632);
    dk.setRange(0, 768, dkPke);
    dk.setRange(768, 1568, ek);
    dk.setRange(1568, 1600, hEk);
    dk.setRange(1600, 1632, z);

    return MlKemKeyPair(encapsulationKey: ek, decapsulationKey: dk);
  }

  /// Encapsulates a new 32-byte shared secret against the recipient's 800-byte [ek].
  static MlKemEncapsResult encapsulate(Uint8List ek) {
    final random = Random.secure();
    final m = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      m[i] = random.nextInt(256);
    }
    return encapsInternal(ek, m);
  }

  /// Deterministic Encapsulation with supplied message [m] (for testing/KATs).
  static MlKemEncapsResult encapsInternal(Uint8List ek, Uint8List m) {
    final hEk = Keccak.sha3_256(ek);
    final inG = Uint8List(64);
    inG.setRange(0, 32, m);
    inG.setRange(32, 64, hEk);
    final g = Keccak.sha3_512(inG);

    final kShared = Uint8List.sublistView(g, 0, 32);
    final rCoins = Uint8List.sublistView(g, 32, 64);

    final ct = _kpkeEncrypt(ek, m, rCoins);
    return MlKemEncapsResult(ciphertext: ct, sharedSecret: kShared);
  }

  /// Decapsulates [ct] (768 bytes) using private key [dk] (1,632 bytes).
  ///
  /// Implements Fujisaki-Okamoto implicit rejection against chosen-ciphertext attacks.
  static Uint8List decapsulate(Uint8List dk, Uint8List ct) {
    if (dk.length != 1632 || ct.length != 768) {
      throw ArgumentError('Invalid key (must be 1632 B) or ciphertext (must be 768 B) length');
    }
    final dkPke = Uint8List.sublistView(dk, 0, 768);
    final ek = Uint8List.sublistView(dk, 768, 1568);
    final hEk = Uint8List.sublistView(dk, 1568, 1600);
    final z = Uint8List.sublistView(dk, 1600, 1632);

    final mPrime = _kpkeDecrypt(dkPke, ct);

    final inG = Uint8List(64);
    inG.setRange(0, 32, mPrime);
    inG.setRange(32, 64, hEk);
    final g = Keccak.sha3_512(inG);

    final kPrime = Uint8List.sublistView(g, 0, 32);
    final rPrime = Uint8List.sublistView(g, 32, 64);

    final ctPrime = _kpkeEncrypt(ek, mPrime, rPrime);

    // Constant-time check: does ct == ctPrime?
    var diff = 0;
    for (var i = 0; i < 768; i++) {
      diff |= ct[i] ^ ctPrime[i];
    }

    if (diff == 0) {
      return Uint8List.fromList(kPrime);
    } else {
      // Implicit rejection: hash fallback seed z with ciphertext ct
      final inJ = Uint8List(32 + 768);
      inJ.setRange(0, 32, z);
      inJ.setRange(32, 32 + 768, ct);
      return Keccak.shake256(inJ, 32);
    }
  }
}
