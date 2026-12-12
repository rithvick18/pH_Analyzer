# Release configuration and checks

## Android identity and signing

Use the registered application ID for this product. The debug namespace remains unchanged so existing development installs remain usable. Set `PH_APPLICATION_ID` when building production:

```sh
export PH_APPLICATION_ID=your.registered.applicationid
flutter build appbundle --release
```

Create `android/key.properties` locally with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`. Paths are relative to the Android project directory unless absolute. This file and keystores are ignored by Git. Supply them through protected CI secrets for a real release. No signing material is included in the repository.

Normal release builds fail if the application ID is missing/an example or signing configuration is incomplete. `PH_UNSIGNED_VALIDATION=true flutter build apk --release` is an explicit compile-only path used by CI. Its artifact is unsigned and must not be distributed as a production release. Do not set that flag for store uploads.

## Android research APK

Use the separate research build for approved adult participants. Set `PH_APPLICATION_ID` to the research build's application ID ending in `.research`, provision the signing key as above, and build one universal APK.

```sh
flutter build apk --release --dart-define=PH_GEMINI_RESEARCH=true
```

On the phone, open **Settings → Gemini API key**, confirm adult research use, and choose **Test connection and save**. The user enters their own key, which the app stores in Android secure storage. Select **Send photo to Gemini** on a sample comparison to send the full photo and selected crop to Google for a dye-pad identity check. Use the approved research procedure for photo handling and distribution. CIELAB comparisons are calculated locally.

## iOS identity

The project keeps the existing development team and development bundle identifiers. Select the owner's registered production bundle ID and signing profile in Xcode before archiving. CI runs `flutter build ios --release --no-codesign` only; this checks compilation, not distribution readiness.

To update a development-signed install on a paired iPhone, use the same signing team and bundle identifier as the installed app:

```sh
flutter build ios --release
xcrun devicectl device install app --device "<device-id>" build/ios/iphoneos/Runner.app
```

## Required verification

- CI passes formatting, analysis, regression tests, offline asset checks, and unsigned Android/iOS compilation.
- On real Android and iOS devices: grant/deny/revoke camera permission; background/resume; rotate; navigate away during initialization; choose gallery photos; cancel selection; capture/confirm/save/reopen/share; try offline mode; test interrupted Android image picking.
- With system Dark Mode enabled, verify that launch, measurement screens, and results use the light appearance.
- Select known colored image patches in portrait, landscape, and EXIF-rotated photos. Verify selected pixels, thumbnails, stored overlays, and PDF annotations agree.
- Verify camera failure never shows or records a demo without explicit selection. Verify every demo, unvalidated result, and legacy record stays identified after saving and sharing.
- Test missing/corrupted history, storage exhaustion, interrupted saves, older records, orphan cleanup, and user-controlled deletion. Do not erase history to hide an initialization failure.
- Test large text, screen readers, move/resize controls, small phones, reduced motion, long/Unicode notes, and iPad sharing.
- Inspect a release bundle for `.env` assets or credentials, and inspect the merged Android manifest to ensure no dependency adds unauthorized permissions such as microphone permission.
- Approve the measurement validation described in `measurement_validation.md`, or retain experimental labeling and limit the release claims accordingly.
- Use a small beta first and monitor actionable user-reported diagnostics. Keep a known-good build and retain schema compatibility for rollback.

No cloud telemetry is enabled. Diagnostics are local and exclude image bytes, notes, paths, and exception messages. Previously distributed Gemini keys, if any, must be rotated/revoked by the account owner; removing them from this build does not revoke old copies.

## Classroom candidate provenance

Record the reviewed commit, Flutter and Dart versions, calibration hash, MagicTouch model SHA-256, dependency lockfile, exact signed artifact hashes, signing identities, device test results, and archival DOI or stable URL. Confirm all source and model files are included in a clean clone and verify model redistribution notices. Archive the exact signed binaries used in student pilots with the corresponding source. Reviewer instructions must identify supported operating systems, installation steps, an offline example, and the exact build.

For Android 1.0.0 build 4, both APK signatures verify with signer certificate SHA-256 `29c2ea2df85527a2ab5606b7634119d5e9d219858805e0d2c26ea8792b9469ad`. The released manifests specify Android API 24 as the minimum. Only the research APK includes the internet permission. Physical-device results have yet to be recorded. See the [release assets and file checksums](https://github.com/rithvick18/pH-Lens/releases/tag/v1.0.0-build4).
