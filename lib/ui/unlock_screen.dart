import 'package:flutter/material.dart';

import '../vault/vault_controller.dart';
import 'biometric_prompt.dart';

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({
    super.key,
    required this.vault,
    this.title = 'Unlock Passvault',
    this.subtitle = 'Unlock with your fingerprint, or enter your master passphrase.',
  });

  final VaultController vault;
  final String title;
  final String subtitle;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _passphrase = TextEditingController();
  bool _obscure = true;
  bool _hardwareBiometrics = false;
  bool _checking = true;
  String? _localError;

  bool get _biometricReady =>
      _hardwareBiometrics && widget.vault.biometricEnabled;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final supported = await widget.vault.canCheckBiometrics();
    if (!mounted) return;
    setState(() {
      _hardwareBiometrics = supported;
      _checking = false;
    });
    if (_biometricReady) {
      await _unlockBiometric();
    }
  }

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _unlockPassphrase() async {
    setState(() => _localError = null);
    try {
      await widget.vault.unlock(_passphrase.text);
      _passphrase.clear();
      if (!mounted) return;
      await maybeOfferBiometricUnlock(context, widget.vault);
    } catch (_) {
      setState(() => _localError = 'Wrong passphrase or corrupted vault.');
    }
  }

  Future<void> _unlockBiometric() async {
    setState(() => _localError = null);
    try {
      await widget.vault.unlockWithBiometrics();
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _localError =
            'Fingerprint unlock failed. You can retry or use your passphrase.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 40),
                Icon(
                  _biometricReady ? Icons.fingerprint : Icons.shield_outlined,
                  size: 72,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  _biometricReady
                      ? 'Use your fingerprint to unlock. Passphrase is still available below.'
                      : widget.subtitle,
                  textAlign: TextAlign.center,
                ),
                if (_checking) ...[
                  const SizedBox(height: 32),
                  const Center(child: CircularProgressIndicator()),
                ] else ...[
                  if (_biometricReady) ...[
                    const SizedBox(height: 28),
                    FilledButton.icon(
                      onPressed:
                          widget.vault.busy ? null : _unlockBiometric,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Unlock with fingerprint'),
                    ),
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 8),
                    Text(
                      'Or use master passphrase',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passphrase,
                    obscureText: _obscure,
                    onSubmitted: (_) => _unlockPassphrase(),
                    decoration: InputDecoration(
                      labelText: 'Master passphrase',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  if (_localError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _localError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_biometricReady)
                    OutlinedButton(
                      onPressed:
                          widget.vault.busy ? null : _unlockPassphrase,
                      child: const Text('Unlock with passphrase'),
                    )
                  else
                    FilledButton(
                      onPressed:
                          widget.vault.busy ? null : _unlockPassphrase,
                      child: widget.vault.busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Unlock'),
                    ),
                  if (_hardwareBiometrics && !widget.vault.biometricEnabled) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Tip: after unlocking, you can enable fingerprint unlock so you do not need the passphrase every time.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
