import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vault/credential_entry.dart';
import '../vault/totp.dart';
import '../vault/vault_controller.dart';

class EntryFormScreen extends StatefulWidget {
  const EntryFormScreen({
    super.key,
    required this.vault,
    this.existing,
  });

  final VaultController vault;
  final CredentialEntry? existing;

  @override
  State<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends State<EntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _uris;
  late final TextEditingController _packages;
  late final TextEditingController _totp;
  bool _obscure = true;
  bool _saving = false;
  Timer? _totpTick;
  String? _liveTotp;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _username = TextEditingController(text: e?.username ?? '');
    _password = TextEditingController(text: e?.password ?? '');
    _uris = TextEditingController(text: e?.uris.join('\n') ?? '');
    _packages = TextEditingController(text: e?.packageNames.join('\n') ?? '');
    _totp = TextEditingController(text: e?.totpSecret ?? '');
    _refreshTotp();
    _totpTick = Timer.periodic(const Duration(seconds: 1), (_) => _refreshTotp());
  }

  void _refreshTotp() {
    final code = Totp.generate(_totp.text);
    if (!mounted) return;
    setState(() => _liveTotp = code);
  }

  @override
  void dispose() {
    _totpTick?.cancel();
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _uris.dispose();
    _packages.dispose();
    _totp.dispose();
    super.dispose();
  }

  List<String> _lines(String value) {
    return value
        .split(RegExp(r'[\n,]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final base = widget.existing ??
        CredentialEntry(name: '', username: '', password: '');
    final totpText = _totp.text.trim();
    final entry = base.copyWith(
      name: _name.text.trim(),
      username: _username.text.trim(),
      password: _password.text,
      totpSecret: totpText.isEmpty ? null : totpText,
      clearTotpSecret: totpText.isEmpty,
      uris: _lines(_uris.text),
      packageNames: _lines(_packages.text),
    );
    try {
      await widget.vault.saveEntry(entry);
      if (mounted) Navigator.of(context).pop(entry);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final id = widget.existing?.id;
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete entry?'),
        content: Text('Delete "${widget.existing!.name}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.vault.deleteEntry(id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit entry' : 'New entry'),
        actions: [
          if (editing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Work email, Bank app',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _username,
              decoration: const InputDecoration(
                labelText: 'Username / email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Copy',
                      icon: const Icon(Icons.copy),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: _password.text),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Password copied')),
                          );
                        }
                      },
                    ),
                    IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ],
                ),
              ),
              validator: (v) {
                if ((v == null || v.isEmpty) && _totp.text.trim().isEmpty) {
                  return 'Password or TOTP secret is required';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _totp,
              onChanged: (_) => _refreshTotp(),
              decoration: InputDecoration(
                labelText: 'Authenticator OTP (TOTP)',
                hintText: 'Base32 secret or otpauth:// URI',
                border: const OutlineInputBorder(),
                helperText: _liveTotp == null
                    ? 'Optional — used to autofill 2FA codes after login'
                    : 'Current code: $_liveTotp · refreshes in ${Totp.secondsRemaining()}s',
                suffixIcon: _liveTotp == null
                    ? null
                    : IconButton(
                        tooltip: 'Copy code',
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: _liveTotp!),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('OTP copied')),
                            );
                          }
                        },
                      ),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _uris,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Website URLs (one per line)',
                hintText: 'https://example.com',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _packages,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Android package names (one per line)',
                hintText: 'com.example.app',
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
                  : Text(editing ? 'Save changes' : 'Save entry'),
            ),
          ],
        ),
      ),
    );
  }
}
