import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'credential_entry.dart';
import 'vault_backup.dart';
import 'vault_crypto.dart';

class VaultStore {
  VaultStore({
    FlutterSecureStorage? secureStorage,
    VaultBackup? backup,
  })  : _secure = secureStorage ?? const FlutterSecureStorage(),
        _backup = backup ?? VaultBackup();

  static const _vaultFileName = 'vault.enc.json';
  static const _prefsBiometric = 'biometric_unlock_enabled';
  static const _secureWrappedKey = 'wrapped_vault_key_b64';
  static const _secureSessionKey = 'sign_in_session_key_b64';
  static const _prefsSessionExpires = 'sign_in_session_expires_ms';

  /// How long one unlock covers password + OTP during a login.
  static const signInSessionTtl = Duration(minutes: 15);

  final FlutterSecureStorage _secure;
  final VaultBackup _backup;

  SecretKey? _key;
  List<CredentialEntry> _entries = [];

  bool get isUnlocked => _key != null;
  List<CredentialEntry> get entries => List.unmodifiable(_entries);
  VaultBackup get backup => _backup;

  Future<File> vaultFile() => _vaultFile();

  Future<File> _vaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_vaultFileName');
  }

  Future<bool> vaultExists() async {
    final file = await _vaultFile();
    return file.exists();
  }

  Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsBiometric) ?? false;
  }

  Future<void> createVault(String passphrase) async {
    if (await vaultExists()) {
      throw StateError('Vault already exists');
    }
    final salt = VaultCrypto.randomBytes(16);
    final key = await VaultCrypto.deriveKey(passphrase: passphrase, salt: salt);
    _key = key;
    _entries = [];
    await _persist(salt: salt);
    await startSignInSession();
  }

  Future<void> unlockWithPassphrase(String passphrase) async {
    final file = await _vaultFile();
    if (!await file.exists()) {
      throw StateError('Vault does not exist');
    }
    final envelope = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final salt = VaultCrypto.decodeBytes(envelope['salt'] as String);
    final key = await VaultCrypto.deriveKey(passphrase: passphrase, salt: salt);
    final blob = EncryptedBlob(
      nonce: VaultCrypto.decodeBytes(envelope['nonce'] as String),
      mac: VaultCrypto.decodeBytes(envelope['mac'] as String),
      ciphertext: VaultCrypto.decodeBytes(envelope['ciphertext'] as String),
    );
    final payload = await VaultCrypto.decrypt(key: key, blob: blob);
    _key = key;
    _entries = _parseEntries(payload);
    await startSignInSession();
  }

  Future<void> unlockWithBiometrics() async {
    final enabled = await isBiometricEnabled();
    if (!enabled) {
      throw StateError('Biometric unlock is not enabled');
    }
    final wrapped = await _secure.read(key: _secureWrappedKey);
    if (wrapped == null || wrapped.isEmpty) {
      throw StateError('No biometric key stored');
    }
    await _unlockWithKeyBytes(VaultCrypto.decodeBytes(wrapped));
    await startSignInSession();
  }

  /// Resume vault after AutofillActivity restart if the sign-in window is open.
  Future<bool> tryResumeSignInSession() async {
    final prefs = await SharedPreferences.getInstance();
    final expires = prefs.getInt(_prefsSessionExpires) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch > expires) {
      await clearSignInSession();
      return false;
    }
    final wrapped = await _secure.read(key: _secureSessionKey);
    if (wrapped == null || wrapped.isEmpty) return false;
    try {
      await _unlockWithKeyBytes(VaultCrypto.decodeBytes(wrapped));
      await startSignInSession(); // refresh TTL
      return true;
    } catch (_) {
      await clearSignInSession();
      return false;
    }
  }

  Future<void> startSignInSession() async {
    _ensureUnlocked();
    final bytes = await _key!.extractBytes();
    await _secure.write(
      key: _secureSessionKey,
      value: VaultCrypto.encodeBytes(bytes),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _prefsSessionExpires,
      DateTime.now().add(signInSessionTtl).millisecondsSinceEpoch,
    );
  }

  Future<void> clearSignInSession() async {
    await _secure.delete(key: _secureSessionKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsSessionExpires);
  }

  Future<void> _unlockWithKeyBytes(List<int> keyBytes) async {
    final file = await _vaultFile();
    final envelope = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final key = SecretKey(keyBytes);
    final blob = EncryptedBlob(
      nonce: VaultCrypto.decodeBytes(envelope['nonce'] as String),
      mac: VaultCrypto.decodeBytes(envelope['mac'] as String),
      ciphertext: VaultCrypto.decodeBytes(envelope['ciphertext'] as String),
    );
    final payload = await VaultCrypto.decrypt(key: key, blob: blob);
    _key = key;
    _entries = _parseEntries(payload);
  }

  Future<void> enableBiometricUnlock() async {
    _ensureUnlocked();
    final bytes = await _key!.extractBytes();
    await _secure.write(
      key: _secureWrappedKey,
      value: VaultCrypto.encodeBytes(bytes),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsBiometric, true);
  }

  Future<void> disableBiometricUnlock() async {
    await _secure.delete(key: _secureWrappedKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsBiometric, false);
  }

  void lock() {
    _key = null;
    _entries = [];
  }

  Future<void> upsert(CredentialEntry entry) async {
    _ensureUnlocked();
    final index = _entries.indexWhere((e) => e.id == entry.id);
    if (index >= 0) {
      _entries[index] = entry.copyWith(
        name: entry.name,
        username: entry.username,
        password: entry.password,
        uris: entry.uris,
        packageNames: entry.packageNames,
      );
    } else {
      _entries.add(entry);
    }
    await _persist();
  }

  Future<void> delete(String id) async {
    _ensureUnlocked();
    _entries.removeWhere((e) => e.id == id);
    await _persist();
  }

  CredentialEntry? findById(String id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  List<CredentialEntry> search(String query) {
    return _entries.where((e) => e.matchesQuery(query)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<CredentialEntry> matchAutofill({
    String? packageName,
    Iterable<String> domains = const [],
    bool fallbackToAll = true,
  }) {
    final matched = _entries
        .where(
          (e) => e.matchesAutofill(
            packageName: packageName,
            domains: domains,
          ),
        )
        .toList()
      ..sort((a, b) => b.recency.compareTo(a.recency));
    if (matched.isNotEmpty) {
      return matched;
    }
    if (!fallbackToAll) return const [];
    // Soft fallback: newest first so the latest login is preferred.
    return List<CredentialEntry>.from(_entries)
      ..sort((a, b) => b.recency.compareTo(a.recency));
  }

  Future<void> markUsed(String id) async {
    _ensureUnlocked();
    final index = _entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _entries[index] = _entries[index].copyWith(
      lastUsedAt: DateTime.now().toUtc(),
      touchUpdatedAt: false,
    );
    await _persist();
  }

  Future<void> _persist({List<int>? salt}) async {
    _ensureUnlocked();
    final file = await _vaultFile();
    List<int> effectiveSalt;
    if (salt != null) {
      effectiveSalt = salt;
    } else if (await file.exists()) {
      final existing =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      effectiveSalt = VaultCrypto.decodeBytes(existing['salt'] as String);
    } else {
      throw StateError('Missing vault salt');
    }

    final blob = await VaultCrypto.encrypt(
      key: _key!,
      payload: {
        'version': 1,
        'entries': _entries.map((e) => e.toJson()).toList(),
      },
    );

    final envelope = {
      'version': 1,
      'kdf': 'argon2id',
      'salt': VaultCrypto.encodeBytes(effectiveSalt),
      'nonce': VaultCrypto.encodeBytes(blob.nonce),
      'mac': VaultCrypto.encodeBytes(blob.mac),
      'ciphertext': VaultCrypto.encodeBytes(blob.ciphertext),
    };
    await file.writeAsString(jsonEncode(envelope), flush: true);
    // Best-effort: never fail a save because backup I/O hiccuped.
    try {
      await _backup.maybeBackup(file);
    } catch (_) {}
  }

  /// Take a backup even when the debounce window has not elapsed.
  Future<VaultBackupInfo> backupNow() async {
    final file = await _vaultFile();
    return _backup.backupNow(file);
  }

  Future<VaultBackupInfo?> maybeBackupOnLaunch() async {
    final file = await _vaultFile();
    return _backup.maybeBackup(file, onLaunch: true);
  }

  Future<void> restoreFromBackup(File backupFile) async {
    final live = await _vaultFile();
    await _backup.restore(backupFile, live);
    lock();
  }

  List<CredentialEntry> _parseEntries(Map<String, dynamic> payload) {
    final raw = payload['entries'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => CredentialEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  void _ensureUnlocked() {
    if (_key == null) {
      throw StateError('Vault is locked');
    }
  }
}
