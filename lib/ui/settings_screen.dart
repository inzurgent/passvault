import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';

import '../autofill/autofill_bridge.dart';
import '../autofill/otp_inbox.dart';
import '../vault/credential_importer.dart';
import '../vault/vault_backup.dart';
import '../vault/vault_controller.dart';
import 'theme_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.vault,
    required this.themeController,
  });

  final VaultController vault;
  final ThemeController themeController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final AutofillBridge _autofill = AutofillBridge(widget.vault);
  AutofillServiceStatus? _status;
  bool _biometricsAvailable = false;
  bool _notificationAccess = false;
  CapturedOtp? _latestOtp;
  List<VaultBackupInfo> _backups = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final status = await _autofill.status();
    final bio = await widget.vault.canCheckBiometrics();
    final notif = await OtpInbox.isNotificationAccessEnabled();
    final otp = await OtpInbox.latest();
    final backups = await widget.vault.listBackups();
    await _autofill.ensurePreferences();
    if (!mounted) return;
    setState(() {
      _status = status;
      _biometricsAvailable = bio;
      _notificationAccess = notif;
      _latestOtp = otp;
      _backups = backups;
      _loading = false;
    });
  }

  String get _lastBackupLabel {
    final at = widget.vault.lastBackupAt;
    if (at == null) return 'No backup yet';
    final local = at.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return 'Last backup ${local.year}-${p(local.month)}-${p(local.day)} '
        '${p(local.hour)}:${p(local.minute)}';
  }

  Future<void> _backupNow() async {
    try {
      await widget.vault.backupNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup saved.')),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup failed: $e')),
      );
    }
  }

  Future<void> _exportBackup() async {
    try {
      final source = _backups.isNotEmpty
          ? _backups.first.file
          : await widget.vault.vaultFile();
      if (!await source.exists()) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing to export yet.')),
        );
        return;
      }
      final bytes = await source.readAsBytes();
      final stamp = DateTime.now().toLocal();
      String p(int n) => n.toString().padLeft(2, '0');
      final name =
          'passvault-backup-${stamp.year}${p(stamp.month)}${p(stamp.day)}-'
          '${p(stamp.hour)}${p(stamp.minute)}.enc.json';
      final saved = await widget.vault.withoutAutoLock(
        () => FilePicker.saveFile(
          dialogTitle: 'Export Passvault backup',
          fileName: name,
          bytes: bytes,
          mimeType: 'application/json',
        ),
      );
      if (!mounted) return;
      if (saved == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Encrypted backup exported.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  Future<void> _restoreBackup(VaultBackupInfo backup) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Text(
          'Replace the current vault with:\n${backup.label}\n\n'
          'You will need to unlock again afterward. '
          'Your master passphrase must match this backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.vault.restoreFromBackup(backup.file);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backup restored. Unlock with your passphrase.'),
        ),
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    }
  }

  Future<void> _restoreFromFile() async {
    final picked = await widget.vault.withoutAutoLock(
      () => FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      ),
    );
    if (picked.isEmpty) return;
    if (!mounted) return;
    final path = picked.single.path;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open that file.')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from file?'),
        content: const Text(
          'Replace the current vault with this encrypted backup. '
          'You will need to unlock again afterward.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.vault.restoreFromBackup(File(path));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backup restored. Unlock with your passphrase.'),
        ),
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    }
  }

  Future<void> _showBackupList() async {
    final backups = await widget.vault.listBackups();
    if (!mounted) return;
    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No backups yet.')),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Restore a backup'),
                subtitle: Text('Encrypted snapshots kept on this device.'),
              ),
              for (final backup in backups)
                ListTile(
                  leading: Icon(
                    backup.isLatest
                        ? Icons.bookmark_added_outlined
                        : Icons.history,
                  ),
                  title: Text(backup.label),
                  subtitle: Text('${backup.bytes} bytes'),
                  onTap: () {
                    Navigator.pop(context);
                    _restoreBackup(backup);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  String get _statusLabel {
    switch (_status) {
      case AutofillServiceStatus.enabled:
        return 'Enabled — Passvault is your autofill service';
      case AutofillServiceStatus.disabled:
        return 'Disabled — tap below to enable in system settings';
      case AutofillServiceStatus.unsupported:
        return 'Unsupported on this device';
      case null:
        return 'Checking…';
    }
  }

  Future<void> _importPasswords() async {
    if (!widget.vault.isUnlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlock the vault before importing.')),
      );
      return;
    }

    // File picker backgrounds the app; keep the vault unlocked for the pick.
    final picked = await widget.vault.withoutAutoLock(
      () => FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'json'],
      ),
    );
    if (picked.isEmpty) return;

    final file = picked.single;
    late final String contents;
    try {
      contents = utf8.decode(await file.readAsBytes());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read file: $e')),
      );
      return;
    }

    late final ImportResult parsed;
    try {
      parsed = const CredentialImporter().parse(
        contents: contents,
        fileName: file.name,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import parse failed: $e')),
      );
      return;
    }

    if (parsed.entries.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No passwords found in that ${parsed.format.toUpperCase()} file'
            '${parsed.skipped > 0 ? ' ($parsed.skipped skipped)' : ''}.',
          ),
        ),
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import passwords?'),
        content: Text(
          'Found ${parsed.entries.length} login'
          '${parsed.entries.length == 1 ? '' : 's'} '
          'in ${file.name}'
          '${parsed.skipped > 0 ? ' (${parsed.skipped} skipped)' : ''}.\n\n'
          'Duplicates (same name, username, and password) will be skipped.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final imported = await widget.vault.importEntries(parsed.entries);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported $imported of ${parsed.entries.length} password'
            '${parsed.entries.length == 1 ? '' : 's'}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const ListTile(
                  title: Text('Autofill'),
                  subtitle: Text(
                    'Works with apps and browsers that use Android Autofill '
                    '(Vanadium, Cromite, and most apps on GrapheneOS).',
                  ),
                ),
                ListTile(
                  leading: Icon(
                    _status == AutofillServiceStatus.enabled
                        ? Icons.check_circle
                        : Icons.warning_amber_outlined,
                  ),
                  title: const Text('Autofill service'),
                  subtitle: Text(_statusLabel),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: FilledButton.icon(
                    onPressed: _status == AutofillServiceStatus.unsupported
                        ? null
                        : () async {
                            await widget.vault.withoutAutoLock(() async {
                              await _autofill.requestEnable();
                            });
                            await _refresh();
                          },
                    icon: const Icon(Icons.password),
                    label: const Text('Set as autofill service'),
                  ),
                ),
                const Divider(height: 32),
                const ListTile(
                  title: Text('SMS & email codes'),
                  subtitle: Text(
                    'Read verification codes from SMS/email notifications '
                    '(no SMS permission; notification access only) and autofill them.\n'
                    'After you unlock once, Passvault stays ready for ~15 minutes '
                    'so password + OTP can fill without unlocking again.',
                  ),
                ),
                ListTile(
                  leading: Icon(
                    _notificationAccess
                        ? Icons.mark_chat_read_outlined
                        : Icons.mark_chat_unread_outlined,
                  ),
                  title: const Text('Notification access'),
                  subtitle: Text(
                    _notificationAccess
                        ? (_latestOtp == null
                            ? 'Enabled — waiting for a code'
                            : 'Latest code: ${_latestOtp!.code}'
                                '${_latestOtp!.fresh ? '' : ' (expired)'}'
                                ' · ${_latestOtp!.source}')
                        : 'Disabled — required to catch SMS/email OTPs',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await widget.vault.withoutAutoLock(() async {
                        await OtpInbox.openNotificationListenerSettings();
                      });
                      await Future<void>.delayed(const Duration(seconds: 1));
                      await _refresh();
                    },
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: Text(
                      _notificationAccess
                          ? 'Open notification access settings'
                          : 'Enable notification access',
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'On GrapheneOS / Android 15+: Settings → Apps → Special app access → '
                    'Notification access → Passvault OTP (enable), and allow sensitive '
                    'notifications if SMS codes are still not detected. Then toggle it off/on once.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                const Divider(height: 32),
                const ListTile(
                  title: Text('Backups'),
                  subtitle: Text(
                    'Automatic encrypted copies of your vault stay on this '
                    'device (last ${VaultBackup.maxBackups} snapshots). '
                    'Export a file if you also want an off-app copy.',
                  ),
                ),
                SwitchListTile(
                  title: const Text('Automatic backups'),
                  subtitle: Text(_lastBackupLabel),
                  value: widget.vault.autoBackupEnabled,
                  onChanged: !widget.vault.vaultExists
                      ? null
                      : (value) async {
                          await widget.vault.setAutoBackupEnabled(value);
                          await _refresh();
                        },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed:
                            widget.vault.vaultExists ? _backupNow : null,
                        icon: const Icon(Icons.backup_outlined),
                        label: const Text('Backup now'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            widget.vault.vaultExists ? _exportBackup : null,
                        icon: const Icon(Icons.ios_share_outlined),
                        label: const Text('Export backup'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            widget.vault.vaultExists ? _showBackupList : null,
                        icon: const Icon(Icons.restore),
                        label: const Text('Restore'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _restoreFromFile,
                        icon: const Icon(Icons.folder_open_outlined),
                        label: const Text('Restore from file'),
                      ),
                    ],
                  ),
                ),
                if (_backups.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      '${_backups.where((b) => !b.isLatest).length} snapshot'
                      '${_backups.where((b) => !b.isLatest).length == 1 ? '' : 's'}'
                      ' on device'
                      '${widget.vault.lastBackupAt == null ? '' : ' · $_lastBackupLabel'}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                const Divider(height: 32),
                const ListTile(
                  title: Text('Import'),
                  subtitle: Text(
                    'Bring in previous passwords from a .csv or .json export '
                    '(Chrome, Firefox, Bitwarden-style, or Passvault JSON).',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed:
                        widget.vault.isUnlocked ? _importPasswords : null,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Import from CSV or JSON'),
                  ),
                ),
                const Divider(height: 32),
                const ListTile(
                  title: Text('Appearance'),
                  subtitle: Text('Light, dark, or follow the system setting.'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.brightness_auto),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {widget.themeController.mode},
                    onSelectionChanged: (selected) {
                      widget.themeController.setMode(selected.first);
                      setState(() {});
                    },
                  ),
                ),
                const Divider(height: 32),
                SwitchListTile(
                  title: const Text('Biometric unlock'),
                  subtitle: Text(
                    _biometricsAvailable
                        ? 'Unlock with fingerprint / face after first passphrase unlock'
                        : 'Biometrics unavailable on this device',
                  ),
                  value: widget.vault.biometricEnabled,
                  onChanged: !_biometricsAvailable || !widget.vault.isUnlocked
                      ? null
                      : (value) async {
                          try {
                            await widget.vault
                                .withoutAutoLock(
                                  () => widget.vault.setBiometricEnabled(value),
                                );
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('$e')),
                              );
                            }
                          }
                          setState(() {});
                        },
                ),
                const Divider(height: 32),
                const ListTile(
                  title: Text('GrapheneOS tips'),
                  subtitle: Text(
                    '1. Settings → Passwords, passkeys & autofill → Autofill service → Passvault\n'
                    '2. Prefer Vanadium or Cromite for website autofill\n'
                    '3. Passvault never needs network permission; secrets stay on-device',
                  ),
                ),
                const ListTile(
                  title: Text('About'),
                  subtitle: Text(
                    'Passvault v1.0 — local-first password manager for GrapheneOS.',
                  ),
                ),
              ],
            ),
    );
  }
}
