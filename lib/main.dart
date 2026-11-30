import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';

import 'autofill/autofill_bridge.dart';
import 'ui/autofill_pick_screen.dart';
import 'ui/save_credential_screen.dart';
import 'ui/setup_screen.dart';
import 'ui/theme_controller.dart';
import 'ui/unlock_screen.dart';
import 'ui/vault_list_screen.dart';
import 'vault/vault_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PassvaultApp(launchedByAutofill: false));
}

@pragma('vm:entry-point')
void autofillEntryPoint() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PassvaultApp(launchedByAutofill: true));
}

class PassvaultApp extends StatefulWidget {
  const PassvaultApp({super.key, required this.launchedByAutofill});

  final bool launchedByAutofill;

  @override
  State<PassvaultApp> createState() => _PassvaultAppState();
}

class _PassvaultAppState extends State<PassvaultApp>
    with WidgetsBindingObserver {
  late final VaultController _vault = VaultController();
  late final AutofillBridge _autofill = AutofillBridge(_vault);
  late final ThemeController _themeController = ThemeController();

  AutofillMetadata? _metadata;
  bool _saveRequested = false;
  bool _bootstrapped = false;
  Timer? _autoLockTimer;

  /// Grace period after leaving the app before the vault locks. File pickers
  /// and system settings background the app; locking immediately made import
  /// impossible.
  static const _autoLockDelay = Duration(minutes: 5);

  static const _seed = Color(0xFF1B5E4A);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await Future.wait([
      _vault.initialize(),
      _themeController.load(),
    ]);
    await _autofill.ensurePreferences();
    await _refreshAutofillFlags();
    if (mounted) {
      setState(() => _bootstrapped = true);
    }
  }

  Future<void> _refreshAutofillFlags() async {
    _metadata = await _autofill.metadata();
    _saveRequested = _metadata?.saveInfo != null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _autoLockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _themeController.dispose();
    _vault.dispose();
    super.dispose();
  }

  void _cancelScheduledLock() {
    _autoLockTimer?.cancel();
    _autoLockTimer = null;
  }

  void _scheduleAutoLock() {
    _cancelScheduledLock();
    if (!_vault.isUnlocked ||
        widget.launchedByAutofill ||
        _saveRequested ||
        _vault.autoLockSuppressed) {
      return;
    }
    _autoLockTimer = Timer(_autoLockDelay, () {
      if (_vault.isUnlocked &&
          !widget.launchedByAutofill &&
          !_saveRequested &&
          !_vault.autoLockSuppressed) {
        // Keep the 15-minute sign-in session so OTP can still autofill.
        _vault.lock(endSignInSession: false);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _cancelScheduledLock();
      _refreshAutofillFlags();
      return;
    }
    if (state == AppLifecycleState.paused) {
      _scheduleAutoLock();
    }
  }

  ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _seed,
        brightness: brightness,
      ),
      useMaterial3: true,
    );
  }

  Widget _home() {
    if (!_bootstrapped || !_vault.ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (widget.launchedByAutofill) {
      if (!_vault.vaultExists) {
        return SetupScreen(vault: _vault);
      }
      if (!_vault.isUnlocked) {
        return UnlockScreen(
          vault: _vault,
          title: 'Unlock to autofill',
          subtitle: 'Unlock Passvault to fill this login.',
        );
      }
      return AutofillPickScreen(
        vault: _vault,
        autofill: _autofill,
        metadata: _metadata,
        autoFillLatest: true,
      );
    }

    if (_saveRequested && _metadata != null) {
      if (!_vault.vaultExists) {
        return SetupScreen(vault: _vault);
      }
      return SaveCredentialScreen(
        vault: _vault,
        autofill: _autofill,
        metadata: _metadata!,
        onFinished: () {
          setState(() {
            _saveRequested = false;
            _metadata = null;
          });
          _refreshAutofillFlags();
        },
      );
    }

    if (!_vault.vaultExists) {
      return SetupScreen(vault: _vault);
    }
    if (!_vault.isUnlocked) {
      return UnlockScreen(vault: _vault);
    }
    return VaultListScreen(
      vault: _vault,
      themeController: _themeController,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_vault, _themeController]),
      builder: (context, _) {
        return MaterialApp(
          title: 'Passvault',
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: _themeController.mode,
          home: _home(),
        );
      },
    );
  }
}
