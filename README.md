# pH Analyzer

A Flutter classroom app for exploring a custom pH-sensitive dye with CIELAB color comparisons. Students compare a selected dye region and same-photo reference paper with known standards. New classroom comparisons do not report a numerical sample pH because the dye and method have not yet been independently validated. ±0.5 pH is a research target, not an established uncertainty.

The classroom workflow operates offline. An on-device MediaPipe model suggests a dye outline. If it cannot, the student may confirm a tightly drawn dye-only rectangle. Neither selection establishes dye identity. The app requires selection of reference paper and asks the student to confirm that session controls passed. This confirmation records the student's statement and does not verify the controls. Reference and capture checks are provisional.

Use **Calibration Manager** to create experimental profiles from independently known pH standards and measured dye and reference RGB. Capture both regions in the same photo or enter measured RGB values. Profiles remain experimental. The bundled profile is illustrative and is not evidence of accuracy for the paper's dye or another dye.

The comparison page shows the measured RGB, differences in CIELAB, known standards and their color distances. It allows copying a JSON comparison record containing the image hash, selected regions, extraction method, calibration and segmentation mask. Keep the normalized image with the record if exact reproduction is required. The app does not save new qualitative results to history. Earlier numerical history entries remain accessible and carry their original experimental labeling. Avoid personal information in photos and notes.

The classroom app has no route to Gemini. The classroom Android release removes internet permission. The separate Android research build offers optional Gemini dye-pad identity checks for approved adult participants who enter their own API key. The on-device model is Google's MediaPipe MagicTouch, Apache-2.0. Model source: https://storage.googleapis.com/mediapipe-models/interactive_segmenter/magic_touch/float32/1/magic_touch.tflite. SHA-256: `e24338a717c1b7ad8d159666677ef400babb7f33b8ad60c4d96db4ecf694cd25`. Model card and licensing: https://storage.googleapis.com/mediapipe-assets/Model%20Card%20MagicTouch.pdf.

See [measurement validation and rigor tracker](docs/measurement_validation.md), [classroom materials](docs/classroom_materials.md), and [release checks](docs/release.md). Lab validation, student pilots, physical-device testing, and signed distribution remain outstanding.

## Development

The intended SDK is Flutter 3.41.6 and Dart 3.11.4.

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
python3 tool/check_offline_assets.py
```

Android and iOS are the intended targets. CI's unsigned builds check compilation. Production identities, signing credentials, model and software redistribution notices, and tests of the exact signed candidate are needed for release.
