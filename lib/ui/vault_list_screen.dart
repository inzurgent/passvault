import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vault/vault_controller.dart';
import 'entry_form_screen.dart';
import 'settings_screen.dart';
import 'theme_controller.dart';

class VaultListScreen extends StatefulWidget {
  const VaultListScreen({
    super.key,
    required this.vault,
    required this.themeController,
  });

  final VaultController vault;
  final ThemeController themeController;

  @override
  State<VaultListScreen> createState() => _VaultListScreenState();
}

class _VaultListScreenState extends State<VaultListScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final entries = widget.vault.search(_query);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Passvault'),
        actions: [
          IconButton(
            tooltip: 'Lock',
            onPressed: () => widget.vault.lock(endSignInSession: true),
            icon: const Icon(Icons.lock_outline),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    vault: widget.vault,
                    themeController: widget.themeController,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by name, user, site…',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      _query.isEmpty
                          ? 'No passwords yet.\nTap + to add one, or log in somewhere to save.'
                          : 'No matches.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            entry.name.isEmpty
                                ? '?'
                                : entry.name.characters.first.toUpperCase(),
                          ),
                        ),
                        title: Text(entry.name),
                        subtitle: Text(
                          entry.hasTotp
                              ? '${entry.username} · OTP'
                              : entry.username,
                        ),
                        trailing: IconButton(
                          tooltip: 'Copy password',
                          icon: const Icon(Icons.copy),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: entry.password),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Password copied'),
                                ),
                              );
                            }
                          },
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => EntryFormScreen(
                                vault: widget.vault,
                                existing: entry,
                              ),
                            ),
                          );
                          setState(() {});
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => EntryFormScreen(vault: widget.vault),
            ),
          );
          setState(() {});
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
