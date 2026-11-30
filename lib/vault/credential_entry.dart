import 'package:uuid/uuid.dart';

import 'totp.dart';

class CredentialEntry {
  CredentialEntry({
    String? id,
    required this.name,
    required this.username,
    required this.password,
    this.totpSecret,
    List<String>? uris,
    List<String>? packageNames,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastUsedAt,
  })  : id = id ?? const Uuid().v4(),
        uris = List<String>.from(uris ?? const []),
        packageNames = List<String>.from(packageNames ?? const []),
        createdAt = createdAt ?? DateTime.now().toUtc(),
        updatedAt = updatedAt ?? DateTime.now().toUtc(),
        lastUsedAt = lastUsedAt;

  final String id;
  String name;
  String username;
  String password;

  /// Base32 TOTP secret or otpauth:// URI (Authenticator / Bitwarden style).
  String? totpSecret;
  List<String> uris;
  List<String> packageNames;
  final DateTime createdAt;
  DateTime updatedAt;
  DateTime? lastUsedAt;

  bool get hasTotp => Totp.normalizeSecret(totpSecret) != null;

  String? get currentTotp => Totp.generate(totpSecret);

  /// Recency for autofill ranking (last fill, else last edit).
  DateTime get recency => lastUsedAt ?? updatedAt;

  CredentialEntry copyWith({
    String? name,
    String? username,
    String? password,
    String? totpSecret,
    List<String>? uris,
    List<String>? packageNames,
    DateTime? lastUsedAt,
    bool touchUpdatedAt = true,
    bool clearTotpSecret = false,
  }) {
    return CredentialEntry(
      id: id,
      name: name ?? this.name,
      username: username ?? this.username,
      password: password ?? this.password,
      totpSecret:
          clearTotpSecret ? null : (totpSecret ?? this.totpSecret),
      uris: uris ?? this.uris,
      packageNames: packageNames ?? this.packageNames,
      createdAt: createdAt,
      updatedAt: touchUpdatedAt ? DateTime.now().toUtc() : updatedAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'username': username,
        'password': password,
        if (totpSecret != null && totpSecret!.isNotEmpty)
          'totpSecret': totpSecret,
        'uris': uris,
        'packageNames': packageNames,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (lastUsedAt != null) 'lastUsedAt': lastUsedAt!.toIso8601String(),
      };

  factory CredentialEntry.fromJson(Map<String, dynamic> json) {
    return CredentialEntry(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '',
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
      totpSecret: json['totpSecret'] as String? ?? json['totp'] as String?,
      uris: (json['uris'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      packageNames: (json['packageNames'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
      lastUsedAt: DateTime.tryParse(json['lastUsedAt'] as String? ?? ''),
    );
  }

  bool matchesQuery(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        username.toLowerCase().contains(q) ||
        uris.any((u) => u.toLowerCase().contains(q)) ||
        packageNames.any((p) => p.toLowerCase().contains(q));
  }

  bool matchesAutofill({
    String? packageName,
    Iterable<String> domains = const [],
  }) {
    final pkgs = packageNames.map((e) => e.toLowerCase()).toSet();
    if (packageName != null &&
        packageName.isNotEmpty &&
        pkgs.contains(packageName.toLowerCase())) {
      return true;
    }

    final entryHosts = uris.map(_hostOf).whereType<String>().toSet();
    for (final domain in domains) {
      final d = domain.toLowerCase();
      for (final host in entryHosts) {
        if (host == d || host.endsWith('.$d') || d.endsWith('.$host')) {
          return true;
        }
      }
    }
    return false;
  }

  static String? _hostOf(String uri) {
    final raw = uri.trim().toLowerCase();
    if (raw.isEmpty) return null;
    try {
      final parsed = Uri.parse(raw.contains('://') ? raw : 'https://$raw');
      return parsed.host.isEmpty ? raw : parsed.host;
    } catch (_) {
      return raw;
    }
  }
}
