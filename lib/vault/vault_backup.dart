import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snapshot of an encrypted vault backup on disk.
class VaultBackupInfo {
  const VaultBackupInfo({
    required this.file,
    required this.createdAt,
    required this.bytes,
    this.isLatest = false,
  });

  final File file;
  final DateTime createdAt;
  final int bytes;
  final bool isLatest;

  String get label {
    final local = createdAt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    final stamp = '$y-$m-$d $hh:$mm:$ss';
    return isLatest ? 'Latest ($stamp)' : stamp;
  }
}

/// Copies the already-encrypted vault file into a rotating local backup set.
///
/// Backups stay ciphertext-only (same Argon2id + AES-GCM envelope as the live
/// vault). Nothing plaintext is written.
class VaultBackup {
  VaultBackup();

  static const _prefsEnabled = 'auto_backup_enabled';
  static const _prefsLastBackupMs = 'auto_backup_last_ms';
  static const _latestName = 'vault-latest.enc.json';
  static const _filePrefix = 'vault-';
  static const _fileSuffix = '.enc.json';

  /// How many timestamped backups to keep (plus the rolling "latest" copy).
  static const maxBackups = 14;

  /// Skip another automatic snapshot if one landed this recently.
  static const debounce = Duration(seconds: 30);

  /// Also take a snapshot on launch when the last one is older than this.
  static const staleAfter = Duration(hours: 24);

  Future<Directory> _backupDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/backups');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsEnabled) ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsEnabled, enabled);
  }

  Future<DateTime?> lastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_prefsLastBackupMs);
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> _markBackupTime(DateTime when) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsLastBackupMs, when.millisecondsSinceEpoch);
  }

  /// Automatic path: respects the toggle, debounce, and optional stale check.
  Future<VaultBackupInfo?> maybeBackup(
    File vaultFile, {
    bool onLaunch = false,
  }) async {
    if (!await isEnabled()) return null;
    if (!await vaultFile.exists()) return null;

    final last = await lastBackupAt();
    final now = DateTime.now();
    if (last != null) {
      final age = now.difference(last);
      if (onLaunch) {
        if (age < staleAfter) return null;
      } else if (age < debounce) {
        return null;
      }
    }

    return backupNow(vaultFile);
  }

  /// Always writes a fresh timestamped backup + updates `vault-latest`.
  Future<VaultBackupInfo> backupNow(File vaultFile) async {
    if (!await vaultFile.exists()) {
      throw StateError('Vault file is missing');
    }

    final dir = await _backupDir();
    final now = DateTime.now();
    final stamp = _formatStamp(now);
    final target = File('${dir.path}/$_filePrefix$stamp$_fileSuffix');
    await vaultFile.copy(target.path);

    final latest = File('${dir.path}/$_latestName');
    await vaultFile.copy(latest.path);

    await _prune(dir);
    await _markBackupTime(now);

    final stat = await target.stat();
    return VaultBackupInfo(
      file: target,
      createdAt: now,
      bytes: stat.size,
    );
  }

  Future<List<VaultBackupInfo>> listBackups() async {
    final dir = await _backupDir();
    if (!await dir.exists()) return const [];

    final items = <VaultBackupInfo>[];
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final isLatest = name == _latestName;
      final isStamp = name.startsWith(_filePrefix) &&
          name.endsWith(_fileSuffix) &&
          name != _latestName;
      if (!isLatest && !isStamp) continue;

      final stat = await entity.stat();
      final created = isStamp
          ? (_parseStamp(name) ?? stat.modified)
          : stat.modified;
      items.add(
        VaultBackupInfo(
          file: entity,
          createdAt: created.toLocal(),
          bytes: stat.size,
          isLatest: isLatest,
        ),
      );
    }

    items.sort((a, b) {
      if (a.isLatest != b.isLatest) return a.isLatest ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return items;
  }

  Future<void> restore(File backupFile, File vaultFile) async {
    if (!await backupFile.exists()) {
      throw StateError('Backup file is missing');
    }
    final parent = vaultFile.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    // Write via a temp file so a crash mid-copy can't truncate the live vault.
    final tmp = File('${vaultFile.path}.restore-tmp');
    await backupFile.copy(tmp.path);
    if (await vaultFile.exists()) {
      await vaultFile.delete();
    }
    await tmp.rename(vaultFile.path);
  }

  Future<void> _prune(Directory dir) async {
    final stamped = <File>[];
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name == _latestName) continue;
      if (name.startsWith(_filePrefix) && name.endsWith(_fileSuffix)) {
        stamped.add(entity);
      }
    }
    stamped.sort((a, b) => b.path.compareTo(a.path));
    for (final extra in stamped.skip(maxBackups)) {
      try {
        await extra.delete();
      } catch (_) {}
    }
  }

  static String _formatStamp(DateTime dt) {
    final local = dt.toLocal();
    String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    return '${p(local.year, 4)}${p(local.month)}${p(local.day)}-'
        '${p(local.hour)}${p(local.minute)}${p(local.second)}';
  }

  static DateTime? _parseStamp(String name) {
    // vault-YYYYMMDD-HHMMSS.enc.json
    final core = name
        .substring(_filePrefix.length, name.length - _fileSuffix.length);
    final parts = core.split('-');
    if (parts.length != 2 || parts[0].length != 8 || parts[1].length != 6) {
      return null;
    }
    final d = parts[0];
    final t = parts[1];
    try {
      return DateTime(
        int.parse(d.substring(0, 4)),
        int.parse(d.substring(4, 6)),
        int.parse(d.substring(6, 8)),
        int.parse(t.substring(0, 2)),
        int.parse(t.substring(2, 4)),
        int.parse(t.substring(4, 6)),
      );
    } catch (_) {
      return null;
    }
  }
}
