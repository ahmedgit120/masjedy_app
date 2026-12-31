# Android identity & release signing — Masjedy

## Application ID

- Final ID: `com.masjedy.app` (approved by Ahmed 2026-12-31),
  matching the iOS bundle ID.
- It replaced the template `com.example.mosques_app` everywhere:
  `applicationId`, Gradle `namespace`, Kotlin package
  (`android/app/src/main/kotlin/com/masjedy/app/`), manifest class
  names, App Lock intent actions, and the internal MethodChannel
  names in Dart/Kotlin/Swift.
- **Once published on Google Play under this ID it can never be
  changed.** A different ID would be a different app with no
  reviews, installs, or update path.
- Installing a build with the new ID next to an old
  `com.example.mosques_app` test build gives two separate apps;
  old test data does not carry over. Uninstall the old test app
  before device-testing the new identity.

## Release signing (upload key)

Current state: **no keystore exists yet.** Release builds fall
back to the debug key for local testing only; a debug-signed
build must never be uploaded to Google Play.

When Ahmed is ready (his step, with his own passwords — never
share them in chat or commit them):

1. Create the upload keystore (once):
   `keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
2. Copy `android/key.properties.example` to
   `android/key.properties` and fill in the real values.
   `android/key.properties`, `*.jks`, and `*.keystore` are
   git-ignored.
3. Back up the keystore file and both passwords in two safe
   places. Losing the upload key complicates future updates
   (Google can reset an upload key, but it takes support time).
4. Build the Play bundle: `flutter build appbundle --release`.
   With `key.properties` present it is signed with the upload
   key automatically; without it, it is debug-signed (local
   testing only).
5. Enroll in **Play App Signing** at first upload: Google holds
   the final app signing key, this keystore is only the upload
   key.

## What is NOT done yet

- No keystore / `key.properties` created (needs Ahmed's
  passwords).
- No Google Play account, listing, or declarations.
- No release-signed build has been produced or verified.
