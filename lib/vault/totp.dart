import 'package:otp/otp.dart';

class Totp {
  const Totp._();

  /// Accepts a raw Base32 secret or an `otpauth://totp/...` URI.
  static String? normalizeSecret(String? input) {
    if (input == null) return null;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.toLowerCase().startsWith('otpauth://')) {
      try {
        final uri = Uri.parse(trimmed);
        final secret = uri.queryParameters['secret'];
        if (secret == null || secret.trim().isEmpty) return null;
        return _cleanSecret(secret);
      } catch (_) {
        return null;
      }
    }
    return _cleanSecret(trimmed);
  }

  static String _cleanSecret(String secret) {
    return secret.replaceAll(RegExp(r'[\s\-]+'), '').toUpperCase();
  }

  /// Current 6-digit TOTP code, or null if [secret] is missing/invalid.
  static String? generate(String? secret) {
    final normalized = normalizeSecret(secret);
    if (normalized == null || normalized.isEmpty) return null;
    try {
      return OTP.generateTOTPCodeString(
        normalized,
        DateTime.now().millisecondsSinceEpoch,
        algorithm: Algorithm.SHA1,
        isGoogle: true,
        length: 6,
        interval: 30,
      );
    } catch (_) {
      return null;
    }
  }

  static int secondsRemaining({int interval = 30}) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return interval - (now % interval);
  }
}
