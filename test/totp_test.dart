import 'package:flutter_test/flutter_test.dart';
import 'package:passvault/vault/totp.dart';

void main() {
  test('normalizes otpauth URI and raw secrets', () {
    expect(
      Totp.normalizeSecret('otpauth://totp/Example:user?secret=JBSWY3DPEHPK3PXP&issuer=Example'),
      'JBSWY3DPEHPK3PXP',
    );
    expect(Totp.normalizeSecret('jbsw y3dp ehpk 3pxp'), 'JBSWY3DPEHPK3PXP');
  });

  test('generates a 6-digit code', () {
    final code = Totp.generate('JBSWY3DPEHPK3PXP');
    expect(code, isNotNull);
    expect(code, hasLength(6));
    expect(int.tryParse(code!), isNotNull);
  });
}
