# pH Lens

A Flutter classroom app for exploring a custom pH-sensitive dye with CIELAB color comparisons. Students compare a selected dye region and same-photo reference paper with known standards. New classroom comparisons do not report a numerical sample pH because the dye and method have not yet been independently validated. ±0.5 pH is a research target, not an established uncertainty.

The classroom workflow operates offline. An on-device MediaPipe model suggests a dye outline. If it cannot, the student may confirm a tightly drawn dye-only rectangle. Neither selection establishes dye identity. The app requires selection of reference paper and asks the student to confirm that session controls passed. This confirmation records the student's statement and does not verify the controls. Reference and capture checks are provisional.

Use **Calibration Manager** to create experimental profiles from independently known pH standards and measured dye and reference RGB. Capture both regions in the same photo or enter measured RGB values. Profiles remain experimental. The bundled profile is illustrative and is not evidence of accuracy for the paper's dye or another dye.

The comparison page shows the measured RGB, differences in CIELAB, known standards and their color distances. **Copy comparison record** exports a JSON record with the image hash, selected regions, extraction method, calibration and segmentation mask. The app keeps a temporary normalized photo on the device for analysis. If exact reproduction is needed, use **Share comparison photo** to keep it with the record. New comparisons do not go into history. Earlier numerical history entries remain accessible with their original experimental labels. Avoid personal information in photos and notes.

The Android classroom build runs without a Gemini account or API key and declares no internet permission. The separate Android research build offers optional Gemini dye-pad identity checks for approved adult participants. See the [MagicTouch model source, checksum and license](assets/models/NOTICE.md).

See the [measurement validation and rigor tracker](docs/measurement_validation.md) and [classroom materials](docs/classroom_materials.md) for the teaching workflow and the evidence still needed for measurement claims.

## Rf Calculator

Choose **Rf Calculator** at launch, then take or open a straight-on photo of a developed TLC plate or paper chromatogram. Keep the bands, marked origin line, and marked solvent front visible. Place broad plates upright with the origin below the solvent front. A narrow horizontal strip with visible edges can also be detected. The calculator accepts visible-light and UV photos with clear marks.

The app opens the photo with one lane and preplaced dots for the start line, solvent front, and bands. Tap a dot's label, then tap its correct position on the photo. A label marked **starter** is a suggested position. Place each starter dot on the corresponding mark in the photo to see the Rf estimate. Use **Add bands** for more spots in the same lane or **Add lane** to measure another lane. **View results** lists the estimates by lane. Rf is calculated from distances along the lane in the photo, without perspective correction.

Choose **Compare pH indicator colors** at launch to open the dye-paper workflow.

## Android classroom test build

The signed Android v1.0.0 test APK was built from [commit `e50120f`](https://github.com/rithvick18/pH-Lens/commit/e50120f0ef09b2d6d38c05fed1a99be627d845c0). The signature and offline asset checks passed. Physical-device testing and review of the legacy phone-state and storage permissions added by TensorFlow Lite are pending. No APK is published on [GitHub Releases](https://github.com/rithvick18/pH-Lens/releases) yet. See the [release checklist](docs/release.md).

- File: `pH-Analyzer-v1.0.0-classroom-e50120f.apk`
- Android: 7.0 or later
- SHA-256: `a0f96ee451687cf0b62455a0858d7483d050925c9ab60dc03dc62018184d9452`

To test a copy of the APK:

1. Transfer the file to the phone and open it from the file manager. If Android prompts, allow that file manager to install the app.
2. Turn on airplane mode, launch this test build (labeled **pH Analyzer**), and choose **Use default calibration**.
3. Tap **Open live camera**, turn on **Demo image**, and tap **Use labeled demo**.
4. Select a colored patch with **Dye pad** and a clean, nonoverlapping paper area with **Reference paper**. Tap **Compare colors** to see how the patch ranks against the known standards.

## Development

The intended SDK is Flutter 3.41.6 and Dart 3.11.4.

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
python3 tool/check_offline_assets.py
```

Android and iOS are the intended targets. CI checks compilation using unsigned builds. The APK above is for Android. iOS distribution requires a separately signed build.
