import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class VaultCrypto {
  VaultCrypto._();

  static final Argon2id _kdf = Argon2id(
    parallelism: 2,
    memory: 19456, // ~19 MiB — workable on phones
    iterations: 2,
    hashLength: 32,
  );

  static final AesGcm _aes = AesGcm.with256bits();

  static Uint8List randomBytes(int length) {
    final rnd = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => rnd.nextInt(256)),
    );
  }

  static Future<SecretKey> deriveKey({
    required String passphrase,
    required List<int> salt,
  }) {
    return _kdf.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  static Future<EncryptedBlob> encrypt({
    required SecretKey key,
    required Map<String, dynamic> payload,
  }) async {
    final clear = utf8.encode(jsonEncode(payload));
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(clear, secretKey: key, nonce: nonce);
    return EncryptedBlob(
      nonce: Uint8List.fromList(box.nonce),
      mac: Uint8List.fromList(box.mac.bytes),
      ciphertext: Uint8List.fromList(box.cipherText),
    );
  }

  static Future<Map<String, dynamic>> decrypt({
    required SecretKey key,
    required EncryptedBlob blob,
  }) async {
    final clear = await _aes.decrypt(
      SecretBox(
        blob.ciphertext,
        nonce: blob.nonce,
        mac: Mac(blob.mac),
      ),
      secretKey: key,
    );
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Vault payload is not a JSON object');
    }
    return decoded;
  }

  static String encodeBytes(List<int> bytes) => base64Encode(bytes);

  static Uint8List decodeBytes(String value) =>
      Uint8List.fromList(base64Decode(value));
}

class EncryptedBlob {
  const EncryptedBlob({
    required this.nonce,
    required this.mac,
    required this.ciphertext,
  });

  final Uint8List nonce;
  final Uint8List mac;
  final Uint8List ciphertext;
}
