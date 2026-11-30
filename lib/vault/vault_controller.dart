import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import '../autofill/sign_in_session.dart';
import 'credential_entry.dart';
import 'vault_backup.dart';
import 'vault_store.dart';

class VaultController extends ChangeNotifier {
  VaultController({
    VaultStore? store,
    LocalAuthentication? localAuth,
  })  : _store = store ?? VaultStore(),
        _localAuth = localAuth ?? LocalAuthentication();

  final VaultStore _store;
  final LocalAuthentication _localAuth;

  bool _ready = false;
  bool _exists = false;
  bool _biometricEnabled = false;
  bool _autoBackupEnabled = true;
  DateTime? _lastBackupAt;
  bool _busy = false;
  int _autoLockSuppressCount = 0;
  String? _error;

  bool get ready => _ready;
  bool get vaultExists => _exists;
  bool get isUnlocked => _store.isUnlocked;
  bool get biometricEnabled => _biometricEnabled;
  bool get autoBackupEnabled => _autoBackupEnabled;
  DateTime? get lastBackupAt => _lastBackupAt;
  bool get busy => _busy;
  bool get autoLockSuppressed => _autoLockSuppressCount > 0;
  String? get error => _error;
  List<CredentialEntry> get entries => _store.entries;

  /// Suppress background auto-lock while a system UI is open (file picker,
  /// autofill settings, etc.). Nested calls are supported.
  void suppressAutoLock() => _autoLockSuppressCount++;

  void allowAutoLock() {
    if (_autoLockSuppressCount > 0) _autoLockSuppressCount--;
  }

  /// Runs [action] without locking when the app is briefly backgrounded.
  Future<T> withoutAutoLock<T>(Future<T> Function() action) async {
    suppressAutoLock();
    try {
      return await action();
    } finally {
      allowAutoLock();
    }
  }

  Future<void> initialize() async {
    _exists = await _store.vaultExists();
    _biometricEnabled = await _store.isBiometricEnabled();
    _autoBackupEnabled = await _store.backup.isEnabled();
    _lastBackupAt = await _store.backup.lastBackupAt();
    if (_exists) {
      // AutofillActivity is a fresh engine — resume the sign-in window
      // so password + OTP don't each need biometrics.
      await _store.tryResumeSignInSession();
      try {
        final snap = await _store.maybeBackupOnLaunch();
        if (snap != null) {
          _lastBackupAt = snap.createdAt;
        }
      } catch (_) {}
    }
    _ready = true;
    notifyListeners();
  }

  Future<bool> canCheckBiometrics() async {
    try {
      return await _localAuth.canCheckBiometrics ||
          await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<void> createVault(String passphrase) async {
    await _run(() async {
      await _store.createVault(passphrase);
      _exists = true;
      await _refreshBackupMeta();
    });
  }

  Future<void> unlock(String passphrase) async {
    await _run(() async {
      await _store.unlockWithPassphrase(passphrase);
    });
  }

  Future<void> unlockWithBiometrics() async {
    await _run(() async {
      final ok = await withoutAutoLock(
        () => _localAuth.authenticate(
          localizedReason: 'Unlock Passvault',
          biometricOnly: true,
        ),
      );
      if (!ok) {
        throw StateError('Biometric authentication cancelled');
      }
      await _store.unlockWithBiometrics();
    });
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _run(() async {
      if (enabled) {
        final ok = await withoutAutoLock(
          () => _localAuth.authenticate(
            localizedReason: 'Enable biometric unlock for Passvault',
            biometricOnly: true,
          ),
        );
        if (!ok) {
          throw StateError('Biometric authentication cancelled');
        }
        await _store.enableBiometricUnlock();
        _biometricEnabled = true;
      } else {
        await _store.disableBiometricUnlock();
        _biometricEnabled = false;
      }
    });
  }

  Future<void> lock({bool endSignInSession = true}) async {
    _store.lock();
    if (endSignInSession) {
      await _store.clearSignInSession();
      await SignInSession.clear();
    }
    _error = null;
    notifyListeners();
  }

  Future<void> saveEntry(CredentialEntry entry) async {
    await _run(() async {
      await _store.upsert(entry);
      await _refreshBackupMeta();
    });
  }

  Future<void> deleteEntry(String id) async {
    await _run(() async {
      await _store.delete(id);
      await _refreshBackupMeta();
    });
  }

  Future<void> setAutoBackupEnabled(bool enabled) async {
    await _store.backup.setEnabled(enabled);
    _autoBackupEnabled = enabled;
    notifyListeners();
    if (enabled && _exists) {
      try {
        await backupNow();
      } catch (_) {}
    }
  }

  Future<VaultBackupInfo> backupNow() async {
    late final VaultBackupInfo info;
    await _run(() async {
      info = await _store.backupNow();
      _lastBackupAt = info.createdAt;
    });
    return info;
  }

  Future<List<VaultBackupInfo>> listBackups() => _store.backup.listBackups();

  Future<File> vaultFile() => _store.vaultFile();

  /// Replaces the live vault with [backupFile], then locks so the user
  /// unlocks the restored ciphertext with their passphrase.
  Future<void> restoreFromBackup(File backupFile) async {
    await _run(() async {
      await _store.restoreFromBackup(backupFile);
      await _store.clearSignInSession();
      await SignInSession.clear();
      _exists = await _store.vaultExists();
      await _refreshBackupMeta();
    });
  }

  Future<void> _refreshBackupMeta() async {
    _autoBackupEnabled = await _store.backup.isEnabled();
    _lastBackupAt = await _store.backup.lastBackupAt();
  }

  /// Imports entries into the unlocked vault. Skips duplicates that match
  /// the same name + username + password.
  Future<int> importEntries(List<CredentialEntry> entries) async {
    var imported = 0;
    await _run(() async {
      final seen = <String>{
        for (final e in _store.entries)
          '${e.name}\u0000${e.username}\u0000${e.password}',
      };
      for (final entry in entries) {
        final key = '${entry.name}\u0000${entry.username}\u0000${entry.password}';
        if (!seen.add(key)) continue;
        await _store.upsert(entry);
        imported++;
      }
      if (imported > 0) {
        try {
          await _store.backupNow();
        } catch (_) {}
        await _refreshBackupMeta();
      }
    });
    return imported;
  }

  List<CredentialEntry> search(String query) => _store.search(query);

  List<CredentialEntry> matchAutofill({
    String? packageName,
    Iterable<String> domains = const [],
    bool fallbackToAll = true,
  }) {
    return _store.matchAutofill(
      packageName: packageName,
      domains: domains,
      fallbackToAll: fallbackToAll,
    );
  }

  Future<void> markUsed(String id) async {
    await _store.markUsed(id);
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
