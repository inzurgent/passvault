# Passvault

Local-first Flutter password manager for **GrapheneOS / Android**. Saves named logins from apps and websites and autofills them via the Android Autofill Framework (no Google services, no Accessibility Service).

## Features

- Master passphrase vault encrypted with **Argon2id** + **AES-256-GCM**
- Optional **biometric unlock** (Android Keystore via secure storage)
- **Autofill** into apps and browsers (Vanadium, Cromite, and most apps)
- **Save** prompts with a custom **name** for each login
- Manual add / edit / search / delete
- **Import** previous passwords from **`.csv`** or **`.json`** (Chrome/Firefox CSV, Bitwarden-style JSON, Passvault JSON)
- **TOTP / authenticator OTP** secrets on entries
- **SMS & email verification codes** via notification access (no READ_SMS; GrapheneOS-friendly), autofilled into OTP fields
- Auto-lock when the app is backgrounded
- No network permission required for core features

## GrapheneOS setup

1. Install the APK (`flutter build apk` / your preferred distribution).
2. Open Passvault and create a master passphrase.
3. **Settings → Set as autofill service**, or:
   - System **Settings → Passwords, passkeys & accounts / Autofill service → Passvault**
4. Prefer **Vanadium** or **Cromite** for website autofill (native Android Autofill).
5. Log into an app or site → accept the save prompt → give the entry a name.
6. On the next login, tap the Passvault unlock chip and choose a credential.

## Develop

```bash
export PATH="$HOME/flutter/bin:$PATH"
cd ~/Projects/passvault
flutter pub get
flutter run
```

Android SDK / a device or emulator is required to install and exercise autofill.

## Smoke-test checklist

- [ ] Create vault with master passphrase
- [ ] Add a manual entry with name, username, password, URL/package
- [ ] Search, edit, copy password, delete
- [ ] Import a Chrome/Firefox `.csv` and a `.json` export from Settings
- [ ] Enable biometric unlock and unlock after lock
- [ ] Background app → vault locks
- [ ] Enable Passvault as system autofill service
- [ ] Save credentials from an app/browser login (name prompt)
- [ ] Autofill those credentials back into the same app/site
- [ ] Autofill into Vanadium for a website login

## Import formats

**CSV** (header row required). Recognized columns include:
`name`/`title`, `username`/`user`/`email`, `password`, `url`/`uri`/`website`, `package`/`packageName`.

**JSON** examples:
- Array of `{ "name", "username", "password", "uris", "packageNames" }`
- `{ "entries": [ ... ] }` or `{ "passwords": [ ... ] }`
- Bitwarden-style `{ "items": [{ "name", "login": { "username", "password", "uris": [{ "uri" }] } }] }`

## Project layout

- `lib/vault/` — crypto, encrypted store, controller
- `lib/ui/` — unlock, list, entry form, settings, save/pick flows
- `lib/autofill/` — bridge to `flutter_autofill_service`
- `android/` — AutofillService wiring, AutofillActivity entrypoint

## Security notes

- Secrets stay on-device; do not enable cloud backups for this app (`allowBackup=false`).
- Autofill never fills while the vault is locked.
- Uses Android Autofill only — not Accessibility Services.
