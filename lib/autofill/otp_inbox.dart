import 'package:flutter/services.dart';

class CapturedOtp {
  const CapturedOtp({
    required this.code,
    required this.source,
    required this.capturedAtMs,
    required this.fresh,
  });

  final String code;
  final String source;
  final int capturedAtMs;
  final bool fresh;

  factory CapturedOtp.fromMap(Map<dynamic, dynamic> map) {
    return CapturedOtp(
      code: map['code']?.toString() ?? '',
      source: map['source']?.toString() ?? '',
      capturedAtMs: (map['capturedAtMs'] as num?)?.toInt() ?? 0,
      fresh: map['fresh'] == true,
    );
  }
}

class OtpInbox {
  OtpInbox._();

  static const _channel = MethodChannel('com.passvault.passvault/otp_inbox');

  static Future<bool> isNotificationAccessEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotificationListenerSettings() async {
    await _channel.invokeMethod<void>('openNotificationListenerSettings');
  }

  static Future<CapturedOtp?> latest() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('getLatestOtp');
      if (raw is Map) {
        final otp = CapturedOtp.fromMap(raw);
        if (otp.code.isEmpty) return null;
        return otp;
      }
    } catch (_) {}
    return null;
  }

  static Future<CapturedOtp?> latestFresh() async {
    final otp = await latest();
    if (otp == null || !otp.fresh) return null;
    return otp;
  }

  static Future<void> clear() async {
    await _channel.invokeMethod<void>('clearLatestOtp');
  }
}
