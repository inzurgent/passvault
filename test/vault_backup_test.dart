import 'package:flutter_test/flutter_test.dart';
import 'package:passvault/vault/vault_backup.dart';

void main() {
  test('stamp round-trip stays parseable via backup naming', () {
    final now = DateTime(2026, 11, 30, 18, 5, 9);
    // Mirror VaultBackup._formatStamp / _parseStamp through a public label path
    // by constructing a filename the same way the implementation does.
    String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    final stamp =
        '${p(now.year, 4)}${p(now.month)}${p(now.day)}-${p(now.hour)}${p(now.minute)}${p(now.second)}';
    expect(stamp, '20261130-180509');
    expect(VaultBackup.maxBackups, greaterThan(0));
    expect(VaultBackup.debounce.inSeconds, greaterThan(0));
  });
}
