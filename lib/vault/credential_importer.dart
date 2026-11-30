import 'dart:convert';

import 'credential_entry.dart';
import 'totp.dart';

class ImportResult {
  const ImportResult({
    required this.entries,
    this.skipped = 0,
    this.format = 'unknown',
  });

  final List<CredentialEntry> entries;
  final int skipped;
  final String format;
}

class CredentialImporter {
  const CredentialImporter();

  ImportResult parse({
    required String contents,
    required String fileName,
  }) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.json')) {
      return parseJson(contents);
    }
    if (lower.endsWith('.csv')) {
      return parseCsv(contents);
    }

    final trimmed = contents.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return parseJson(contents);
    }
    return parseCsv(contents);
  }

  ImportResult parseJson(String contents) {
    final decoded = jsonDecode(contents);
    final rows = <Map<String, dynamic>>[];

    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          rows.add(Map<String, dynamic>.from(item));
        }
      }
    } else if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      final nested = map['entries'] ??
          map['passwords'] ??
          map['items'] ??
          map['logins'] ??
          map['credentials'];
      if (nested is List) {
        for (final item in nested) {
          if (item is Map) {
            rows.add(Map<String, dynamic>.from(item));
          }
        }
      } else if (_looksLikeEntry(map)) {
        rows.add(map);
      } else {
        throw const FormatException(
          'JSON must be an array of entries or an object with '
          'entries/passwords/items/logins.',
        );
      }
    } else {
      throw const FormatException('Unsupported JSON structure');
    }

    final entries = <CredentialEntry>[];
    var skipped = 0;
    for (final row in rows) {
      final entry = _entryFromMap(row);
      if (entry == null) {
        skipped++;
      } else {
        entries.add(entry);
      }
    }
    return ImportResult(entries: entries, skipped: skipped, format: 'json');
  }

  ImportResult parseCsv(String contents) {
    final table = _parseCsv(contents);
    if (table.isEmpty) {
      return const ImportResult(entries: [], format: 'csv');
    }

    final header = table.first.map((h) => h.trim().toLowerCase()).toList();
    final nameIdx = _indexOf(header, const [
      'name',
      'title',
      'label',
      'account',
      'entry',
    ]);
    final userIdx = _indexOf(header, const [
      'username',
      'user',
      'login',
      'email',
      'user_name',
      'login_username',
    ]);
    final passIdx = _indexOf(header, const [
      'password',
      'pass',
      'passwd',
      'login_password',
    ]);
    final urlIdx = _indexOf(header, const [
      'url',
      'uri',
      'website',
      'origin',
      'login_uri',
      'formactionorigin',
      'httprealm',
    ]);
    final packageIdx = _indexOf(header, const [
      'package',
      'packagename',
      'package_name',
      'android_app',
      'appid',
      'app_id',
    ]);
    final totpIdx = _indexOf(header, const [
      'totp',
      'otp',
      'otpauth',
      'totpsecret',
      'totp_secret',
      'twofactororsecret',
    ]);

    if (passIdx < 0 && userIdx < 0) {
      throw const FormatException(
        'CSV needs at least username/password columns '
        '(Chrome/Firefox/Bitwarden-style headers work).',
      );
    }

    final entries = <CredentialEntry>[];
    var skipped = 0;
    for (var i = 1; i < table.length; i++) {
      final row = table[i];
      String cell(int idx) =>
          (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

      final password = cell(passIdx);
      final username = cell(userIdx);
      final url = cell(urlIdx);
      final packageName = cell(packageIdx);
      final totp = cell(totpIdx);
      var name = cell(nameIdx);

      if (password.isEmpty && username.isEmpty && totp.isEmpty) {
        skipped++;
        continue;
      }
      if (name.isEmpty) {
        name = url.isNotEmpty
            ? _hostLabel(url)
            : (packageName.isNotEmpty ? packageName : username);
      }
      if (name.isEmpty) name = 'Imported login';

      entries.add(
        CredentialEntry(
          name: name,
          username: username,
          password: password,
          totpSecret: Totp.normalizeSecret(totp),
          uris: url.isEmpty ? const [] : [url],
          packageNames: packageName.isEmpty ? const [] : [packageName],
        ),
      );
    }

    return ImportResult(entries: entries, skipped: skipped, format: 'csv');
  }

  bool _looksLikeEntry(Map<String, dynamic> map) {
    final keys = map.keys.map((k) => k.toLowerCase()).toSet();
    return keys.contains('password') ||
        keys.contains('username') ||
        keys.contains('login') ||
        (map['login'] is Map);
  }

  CredentialEntry? _entryFromMap(Map<String, dynamic> raw) {
    // Bitwarden-style nested login object
    final login = raw['login'];
    Map<String, dynamic>? loginMap;
    if (login is Map) {
      loginMap = Map<String, dynamic>.from(login);
    }

    final username = _stringOf(raw, const [
          'username',
          'user',
          'email',
        ]) ??
        _stringOf(loginMap ?? const {}, const ['username', 'user', 'email']);

    final password = _stringOf(raw, const [
          'password',
          'pass',
          'passwd',
        ]) ??
        _stringOf(loginMap ?? const {}, const ['password', 'pass']);

    final totp = _stringOf(raw, const ['totp', 'totpSecret', 'otp']) ??
        _stringOf(loginMap ?? const {}, const ['totp', 'otp']);

    if ((username == null || username.isEmpty) &&
        (password == null || password.isEmpty) &&
        (totp == null || totp.isEmpty)) {
      return null;
    }

    final name = _stringOf(raw, const [
          'name',
          'title',
          'label',
          'account',
        ]) ??
        '';

    final uris = <String>[];
    final packages = <String>[];

    void addUri(dynamic value) {
      if (value == null) return;
      if (value is String && value.trim().isNotEmpty) {
        uris.add(value.trim());
      } else if (value is List) {
        for (final item in value) {
          if (item is String && item.trim().isNotEmpty) {
            uris.add(item.trim());
          } else if (item is Map) {
            final uri = item['uri'] ?? item['url'] ?? item['href'];
            if (uri is String && uri.trim().isNotEmpty) {
              uris.add(uri.trim());
            }
          }
        }
      }
    }

    addUri(raw['uris']);
    addUri(raw['urls']);
    addUri(raw['url']);
    addUri(raw['uri']);
    addUri(raw['website']);
    addUri(loginMap?['uris']);
    addUri(loginMap?['uri']);
    addUri(loginMap?['url']);

    final packageValue = raw['packageNames'] ??
        raw['packageName'] ??
        raw['package'] ??
        raw['androidApp'] ??
        raw['appId'];
    if (packageValue is String && packageValue.trim().isNotEmpty) {
      packages.add(packageValue.trim());
    } else if (packageValue is List) {
      for (final p in packageValue) {
        if (p is String && p.trim().isNotEmpty) packages.add(p.trim());
      }
    }

    final resolvedName = name.isNotEmpty
        ? name
        : (uris.isNotEmpty
            ? _hostLabel(uris.first)
            : (packages.isNotEmpty
                ? packages.first
                : (username ?? 'Imported login')));

    return CredentialEntry(
      name: resolvedName,
      username: username ?? '',
      password: password ?? '',
      totpSecret: Totp.normalizeSecret(totp),
      uris: uris,
      packageNames: packages,
    );
  }

  String? _stringOf(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      for (final entry in map.entries) {
        if (entry.key.toLowerCase() == key.toLowerCase()) {
          final value = entry.value;
          if (value == null || value is Map || value is List) return null;
          final text = value.toString().trim();
          return text.isEmpty ? null : text;
        }
      }
    }
    return null;
  }

  int _indexOf(List<String> header, List<String> candidates) {
    for (final candidate in candidates) {
      final idx = header.indexOf(candidate.toLowerCase());
      if (idx >= 0) return idx;
    }
    return -1;
  }

  String _hostLabel(String url) {
    try {
      final parsed = Uri.parse(url.contains('://') ? url : 'https://$url');
      if (parsed.host.isNotEmpty) return parsed.host;
    } catch (_) {}
    return url;
  }

  /// Minimal RFC4180-ish CSV parser (commas, quotes, CRLF/LF).
  List<List<String>> _parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var i = 0;
    var inQuotes = false;

    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      endCell();
      // Skip completely empty trailing lines
      if (row.length == 1 && row.first.isEmpty && rows.isNotEmpty) {
        row = <String>[];
        return;
      }
      rows.add(row);
      row = <String>[];
    }

    while (i < input.length) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cell.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        cell.write(ch);
        i++;
        continue;
      }

      if (ch == '"') {
        inQuotes = true;
        i++;
        continue;
      }
      if (ch == ',') {
        endCell();
        i++;
        continue;
      }
      if (ch == '\r') {
        if (i + 1 < input.length && input[i + 1] == '\n') i++;
        endRow();
        i++;
        continue;
      }
      if (ch == '\n') {
        endRow();
        i++;
        continue;
      }
      cell.write(ch);
      i++;
    }

    if (cell.isNotEmpty || row.isNotEmpty) {
      endRow();
    }
    return rows;
  }
}
