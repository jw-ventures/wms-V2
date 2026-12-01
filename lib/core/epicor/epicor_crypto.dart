import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// RSA-OAEP (SHA-1) over UTF-16LE, matching Epicor's web client. Public key
/// copied from JW-One `epicor_crypto_service.dart`.
abstract final class EpicorCrypto {
  static const _modulus =
      '2uiiL25vu0XKpV37mMCHe4gh3xDJw6+tvRo7uSr2tzB/ZmuSMXgUv9ewtMPtlnjRsRBWczKyajvDladeL2Ej5w/r6uQ9QXt/HJKSrAXRibvauOB/A0CS7z/tMiLY3dgwTAhT+HrigfmCnZrswqx93lBHZFczqwipaKjaNvKPr8c=';

  static String encrypt(String password) {
    final key = RSAPublicKey(_big(base64.decode(_modulus)), BigInt.from(65537));
    final cipher = OAEPEncoding(RSAEngine())..init(true, PublicKeyParameter<RSAPublicKey>(key));
    final data = Uint8List.fromList([for (final c in password.codeUnits) ...[c & 0xFF, c >> 8 & 0xFF]]);
    final out = <int>[];
    for (var i = 0; i < data.length; i += cipher.inputBlockSize) {
      final end = (i + cipher.inputBlockSize).clamp(0, data.length);
      out.addAll(cipher.process(Uint8List.sublistView(data, i, end)));
    }
    return base64.encode(out);
  }

  static BigInt _big(List<int> b) => b.fold(BigInt.zero, (r, x) => (r << 8) | BigInt.from(x));
}
