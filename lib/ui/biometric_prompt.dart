import 'package:flutter/material.dart';

import '../vault/vault_controller.dart';

/// Offers to enable biometric unlock after a passphrase unlock / vault create.
Future<void> maybeOfferBiometricUnlock(
  BuildContext context,
  VaultController vault,
) async {
  if (!context.mounted || !vault.isUnlocked || vault.biometricEnabled) {
    return;
  }
  final supported = await vault.canCheckBiometrics();
  if (!supported || !context.mounted) return;

  final enable = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Use fingerprint unlock?'),
      content: const Text(
        'Unlock Passvault with your fingerprint instead of typing the '
        'master passphrase each time. You can change this later in Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Enable'),
        ),
      ],
    ),
  );

  if (enable != true || !context.mounted) return;

  try {
    await vault.withoutAutoLock(() => vault.setBiometricEnabled(true));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fingerprint unlock enabled')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not enable biometrics: $e')),
      );
    }
  }
}
