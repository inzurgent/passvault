import 'package:flutter_test/flutter_test.dart';

import 'package:passvault/vault/credential_entry.dart';

void main() {
  test('CredentialEntry matches domain and package', () {
    final entry = CredentialEntry(
      name: 'Example',
      username: 'user',
      password: 'secret',
      uris: ['https://login.example.com'],
      packageNames: ['com.example.app'],
    );

    expect(
      entry.matchesAutofill(domains: ['example.com']),
      isTrue,
    );
    expect(
      entry.matchesAutofill(packageName: 'com.example.app'),
      isTrue,
    );
    expect(
      entry.matchesAutofill(packageName: 'com.other'),
      isFalse,
    );
    expect(entry.matchesQuery('exam'), isTrue);
  });
}
