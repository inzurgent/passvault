import 'package:flutter/services.dart';

import 'otp_inbox.dart';
import '../vault/credential_entry.dart';

/// Native short-lived cache so password + SMS/email OTP fill without re-unlock.
class SignInSession {
  SignInSession._();

  static const _channel = MethodChannel('com.passvault.passvault/otp_inbox');

  static Future<bool> isActive() async {
    try {
      return await _channel.invokeMethod<bool>('isSignInSessionActive') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> save({
    required CredentialEntry entry,
    required Iterable<String> domains,
    String? packageName,
    String? totpOverride,
  }) async {
    final sms = await OtpInbox.latestFresh();
    final totp = totpOverride ?? sms?.code ?? entry.currentTotp ?? '';
    try {
      await _channel.invokeMethod<void>('saveSignInSession', <String, dynamic>{
        'label': entry.name,
        'username': entry.username,
        'password': entry.password,
        'totp': totp,
        'domains': [
          ...domains,
          ...entry.uris,
        ].map(_hostOf).whereType<String>().toSet().toList(),
        'packages': [
          if (packageName != null && packageName.isNotEmpty) packageName,
          ...entry.packageNames,
        ].map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList(),
      });
    } catch (_) {}
  }

  static Future<void> touch() async {
    try {
      await _channel.invokeMethod<void>('touchSignInSession');
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clearSignInSession');
    } catch (_) {}
  }

  static String? _hostOf(Object raw) {
    final text = raw.toString().trim().toLowerCase();
    if (text.isEmpty) return null;
    try {
      final uri = Uri.parse(text.contains('://') ? text : 'https://$text');
      if (uri.host.isNotEmpty) return uri.host;
    } catch (_) {}
    return text
        .replaceFirst(RegExp(r'^https?://'), '')
        .split('/')
        .first
        .trim();
  }
}
