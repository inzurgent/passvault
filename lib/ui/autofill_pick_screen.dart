import 'package:flutter/material.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';

import '../autofill/autofill_bridge.dart';
import '../vault/vault_controller.dart';
import 'unlock_screen.dart';

/// Autofill unlock / pick UI. After unlock, fills the most recently used
/// matching login automatically; user can still pick another entry.
class AutofillPickScreen extends StatefulWidget {
  const AutofillPickScreen({
    super.key,
    required this.vault,
    required this.autofill,
    required this.metadata,
    this.autoFillLatest = true,
  });

  final VaultController vault;
  final AutofillBridge autofill;
  final AutofillMetadata? metadata;
  final bool autoFillLatest;

  @override
  State<AutofillPickScreen> createState() => _AutofillPickScreenState();
}

class _AutofillPickScreenState extends State<AutofillPickScreen> {
  String _query = '';
  bool _submitted = false;
  bool _showPicker = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoFill());
  }

  @override
  void didUpdateWidget(covariant AutofillPickScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.vault.isUnlocked && widget.vault.isUnlocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoFill());
    }
  }

  Future<void> _maybeAutoFill() async {
    if (!widget.autoFillLatest ||
        !widget.vault.isUnlocked ||
        _submitted ||
        _showPicker) {
      return;
    }
    _submitted = true;
    try {
      // Prefer a fresh SMS/email code when present; otherwise latest login/TOTP.
      final ok = await widget.autofill.respondWithLatest(widget.metadata);
      if (!ok && mounted) {
        setState(() {
          _submitted = false;
          _showPicker = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitted = false;
          _showPicker = true;
        });
      }
    }
  }

  Future<void> _cancel() async {
    await AutofillService().resultWithDatasets(null);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.vault.isUnlocked) {
      return UnlockScreen(
        vault: widget.vault,
        title: 'Unlock to autofill',
        subtitle: 'Unlock Passvault to fill this login.',
      );
    }

    if (!_showPicker && widget.autoFillLatest && !_submitted) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final strict = widget.autofill.strictMatches(widget.metadata);
    final entries = (_query.isEmpty
            ? (strict.isNotEmpty
                ? strict
                : widget.autofill.matchingEntries(widget.metadata))
            : widget.vault.search(_query))
        .toList();

    final origin = [
      ...?widget.metadata?.webDomains.map((d) => d.domain),
      if (widget.metadata?.appId != null) widget.metadata!.appId!,
    ].join(', ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose password'),
        actions: [
          TextButton(onPressed: _cancel, child: const Text('Cancel')),
        ],
      ),
      body: Column(
        children: [
          if (origin.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('For: $origin'),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? const Center(child: Text('No saved logins yet.'))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final e = entries[index];
                      final isLatest = index == 0 && _query.isEmpty;
                      return ListTile(
                        leading: isLatest
                            ? const Icon(Icons.history)
                            : const Icon(Icons.key_outlined),
                        title: Text(e.name),
                        subtitle: Text(
                          isLatest
                              ? '${e.username} · most recent'
                              : e.username,
                        ),
                        onTap: () => widget.autofill.respondWithEntry(
                              e,
                              meta: widget.metadata,
                            ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
