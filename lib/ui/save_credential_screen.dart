import 'package:flutter/material.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';

import '../autofill/autofill_bridge.dart';
import '../vault/credential_entry.dart';
import '../vault/vault_controller.dart';
import 'unlock_screen.dart';

class SaveCredentialScreen extends StatefulWidget {
  const SaveCredentialScreen({
    super.key,
    required this.vault,
    required this.autofill,
    required this.metadata,
    this.onFinished,
  });

  final VaultController vault;
  final AutofillBridge autofill;
  final AutofillMetadata metadata;
  final VoidCallback? onFinished;

  @override
  State<SaveCredentialScreen> createState() => _SaveCredentialScreenState();
}

class _SaveCredentialScreenState extends State<SaveCredentialScreen> {
  late CredentialEntry _draft;
  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _password;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.autofill.draftFromSave(widget.metadata);
    _name = TextEditingController(text: _draft.name);
    _username = TextEditingController(text: _draft.username);
    _password = TextEditingController(text: _draft.password);
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!widget.vault.isUnlocked) return;
    setState(() => _saving = true);
    final entry = _draft.copyWith(
      name: _name.text.trim().isEmpty ? _draft.name : _name.text.trim(),
      username: _username.text.trim(),
      password: _password.text,
    );
    try {
      await widget.vault.saveEntry(entry);
      await widget.autofill.completeSave();
      widget.onFinished?.call();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _dismiss() async {
    await widget.autofill.completeSave();
    widget.onFinished?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.vault.isUnlocked) {
      return UnlockScreen(
        vault: widget.vault,
        title: 'Unlock to save',
        subtitle: 'Unlock Passvault to name and store this login.',
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Save password'),
        actions: [
          TextButton(onPressed: _dismiss, child: const Text('Skip')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Give this login a name so you can find it later.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _username,
            decoration: const InputDecoration(
              labelText: 'Username',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save to Passvault'),
          ),
        ],
      ),
    );
  }
}
