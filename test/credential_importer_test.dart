import 'package:flutter_test/flutter_test.dart';
import 'package:passvault/vault/credential_importer.dart';

void main() {
  const importer = CredentialImporter();

  test('parses Chrome-style CSV', () {
    const csv = 'name,url,username,password\n'
        'Example,https://example.com,user@ex.com,s3cret\n'
        'Bank,https://bank.test,alice,hunter2\n';

    final result = importer.parse(contents: csv, fileName: 'passwords.csv');
    expect(result.format, 'csv');
    expect(result.entries, hasLength(2));
    expect(result.entries.first.name, 'Example');
    expect(result.entries.first.username, 'user@ex.com');
    expect(result.entries.first.password, 's3cret');
    expect(result.entries.first.uris, ['https://example.com']);
  });

  test('parses Passvault / generic JSON array', () {
    const json = '''
[
  {
    "name": "Mail",
    "username": "me@mail.test",
    "password": "pw",
    "uris": ["https://mail.test"],
    "packageNames": ["com.mail.app"]
  }
]
''';
    final result = importer.parse(contents: json, fileName: 'export.json');
    expect(result.entries, hasLength(1));
    expect(result.entries.single.name, 'Mail');
    expect(result.entries.single.packageNames, ['com.mail.app']);
  });

  test('parses Bitwarden-style JSON items', () {
    const json = '''
{
  "items": [
    {
      "name": "Site",
      "login": {
        "username": "bob",
        "password": "pw123",
        "totp": "JBSWY3DPEHPK3PXP",
        "uris": [{"uri": "https://site.test"}]
      }
    }
  ]
}
''';
    final result = importer.parseJson(json);
    expect(result.entries, hasLength(1));
    expect(result.entries.single.username, 'bob');
    expect(result.entries.single.uris, ['https://site.test']);
    expect(result.entries.single.totpSecret, 'JBSWY3DPEHPK3PXP');
    expect(result.entries.single.hasTotp, isTrue);
  });

  test('handles quoted CSV commas', () {
    const csv = 'name,username,password\n'
        '"My, Site",user,"p,ass"\n';
    final result = importer.parseCsv(csv);
    expect(result.entries.single.name, 'My, Site');
    expect(result.entries.single.password, 'p,ass');
  });
}
