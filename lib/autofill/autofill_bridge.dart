import 'package:flutter_autofill_service/flutter_autofill_service.dart';

import '../vault/credential_entry.dart';
import '../vault/vault_controller.dart';
import 'otp_inbox.dart';
import 'sign_in_session.dart';

class AutofillBridge {
  AutofillBridge(this._vault);

  final VaultController _vault;
  final AutofillService _service = AutofillService();

  Future<AutofillServiceStatus> status() => _service.status;

  Future<bool> requestEnable() => _service.requestSetAutofillService();

  /// Prefer fill-dialog + keyboard suggestions, and in-app selection so we can
  /// immediately fill the most recently used matching login after unlock.
  Future<void> ensurePreferences() async {
    final prefs = await _service.preferences;
    await _service.setPreferences(
      prefs.copyWith(
        enableSaving: true,
        enableIMERequests: true,
        enableFillDialog: true,
        useInAppSelection: true,
        useEphemeralDataset: false,
      ),
    );
  }

  Future<AutofillMetadata?> metadata() => _service.autofillMetadata;

  Future<bool> fillRequestedAutomatic() => _service.fillRequestedAutomatic;

  Future<bool> fillRequestedInteractive() => _service.fillRequestedInteractive;

  Future<bool> isSaveRequested() async {
    final meta = await metadata();
    return meta?.saveInfo != null;
  }

  ({String? packageName, List<String> domains}) _matchKeys(
    AutofillMetadata? meta,
  ) {
    final domains = <String>[
      if (meta?.focusedWebDomain?.domain != null)
        meta!.focusedWebDomain!.domain,
      ...?meta?.webDomains.map((d) => d.domain),
    ];
    final seen = <String>{};
    final uniqueDomains = <String>[];
    for (final d in domains) {
      final key = d.toLowerCase();
      if (seen.add(key)) uniqueDomains.add(d);
    }

    final packageName =
        (meta != null && !meta.appIsBrowser && meta.appId != null)
            ? meta.appId
            : null;
    return (packageName: packageName, domains: uniqueDomains);
  }

  List<CredentialEntry> matchingEntries(
    AutofillMetadata? meta, {
    bool fallbackToAll = true,
  }) {
    if (!_vault.isUnlocked) return const [];
    final keys = _matchKeys(meta);
    return _vault.matchAutofill(
      packageName: keys.packageName,
      domains: keys.domains,
      fallbackToAll: fallbackToAll,
    );
  }

  List<CredentialEntry> strictMatches(AutofillMetadata? meta) {
    return matchingEntries(meta, fallbackToAll: false);
  }

  CredentialEntry? latestMatch(AutofillMetadata? meta) {
    final strict = strictMatches(meta);
    if (strict.isNotEmpty) return strict.first;
    final soft = matchingEntries(meta, fallbackToAll: true);
    return soft.isEmpty ? null : soft.first;
  }

  Future<List<PwDataset>> datasetsFor(AutofillMetadata? meta) async {
    final sms = await _freshSmsOrEmailCode();
    return matchingEntries(meta)
        .take(10)
        .map((e) => _toDataset(e, smsOtp: sms))
        .toList();
  }

  PwDataset _toDataset(CredentialEntry e, {String? smsOtp}) {
    return PwDataset(
      id: e.id,
      label: e.name,
      username: e.username,
      password: e.password,
      totp: smsOtp?.isNotEmpty == true ? smsOtp! : (e.currentTotp ?? ''),
    );
  }

  Future<String?> _freshSmsOrEmailCode() async {
    final otp = await OtpInbox.latestFresh();
    return otp?.code;
  }

  Future<bool> respondWithMatches(AutofillMetadata? meta) async {
    final datasets = await datasetsFor(meta);
    if (datasets.isEmpty) {
      return _service.resultWithDatasets(null);
    }
    return _service.resultWithDatasets(datasets);
  }

  Future<bool> respondWithEntry(
    CredentialEntry entry, {
    AutofillMetadata? meta,
  }) async {
    await _vault.markUsed(entry.id);
    final sms = await _freshSmsOrEmailCode();
    final totp =
        (sms != null && sms.isNotEmpty) ? sms : (entry.currentTotp ?? '');
    final keys = _matchKeys(meta);
    await SignInSession.save(
      entry: entry,
      domains: keys.domains,
      packageName: keys.packageName,
      totpOverride: totp,
    );
    final ok = await _service.resultWithDataset(
      id: entry.id,
      label: entry.name,
      username: entry.username,
      password: entry.password,
      totp: totp,
    );
    if (ok && sms != null) {
      await OtpInbox.clear();
    }
    return ok;
  }

  /// Fills the newest matching login (or an SMS/email code alone) in one shot.
  Future<bool> respondWithLatest(AutofillMetadata? meta) async {
    final entry = latestMatch(meta);
    if (entry != null) {
      return respondWithEntry(entry, meta: meta);
    }
    final sms = await _freshSmsOrEmailCode();
    final keys = _matchKeys(meta);
    if (sms != null && sms.isNotEmpty) {
      final placeholder = CredentialEntry(
        name: 'SMS / Email code',
        username: '',
        password: '',
      );
      await SignInSession.save(
        entry: placeholder,
        domains: keys.domains,
        packageName: keys.packageName,
        totpOverride: sms,
      );
      final ok = await _service.resultWithDataset(
        id: 'sms-email-otp',
        label: 'SMS / Email code',
        username: '',
        password: '',
        totp: sms,
      );
      if (ok) await OtpInbox.clear();
      return ok;
    }
    return _service.resultWithDatasets(null);
  }

  Future<void> completeSave() => _service.onSaveComplete();

  CredentialEntry draftFromSave(AutofillMetadata meta) {
    final save = meta.saveInfo;
    final domain = meta.focusedWebDomain?.domain ??
        (meta.webDomains.isNotEmpty ? meta.webDomains.first.domain : null);
    final packageName =
        (!meta.appIsBrowser && meta.appId != null) ? meta.appId! : null;

    final name = domain ?? packageName ?? 'Saved login';

    return CredentialEntry(
      name: name,
      username: save?.username ?? '',
      password: save?.password ?? '',
      uris: domain == null ? const [] : ['https://$domain'],
      packageNames: packageName == null ? const [] : [packageName],
      lastUsedAt: DateTime.now().toUtc(),
    );
  }
}
