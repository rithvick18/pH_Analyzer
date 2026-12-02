import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ph_analyzer/screens/first_run_screen.dart';
import 'package:ph_analyzer/services/analyzer_isolate.dart';
import 'package:ph_analyzer/models/calibration_data.dart';

void main() {
  testWidgets('first launch offers a calibration path without a Gemini key', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const path = 'assets/calibration.json';
    final fixture = File(path);
    final profile = CalibrationData.fromJsonString(fixture.readAsStringSync());
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = const StringCodec().decodeMessage(message);
      if (key != path) {
        return messenger.delegate.send('flutter/assets', message);
      }
      return ByteData.sublistView(fixture.readAsBytesSync());
    });
    addTearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.evict(path);
    });
    await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Choose a dye profile'), findsOneWidget);
    expect(find.text('Enter Gemini API key'), findsNothing);
    expect(find.text('Use default calibration'), findsOneWidget);
    for (final anchor in profile.anchors) {
      expect(find.text(anchor.ph.toStringAsFixed(1)), findsOneWidget);
    }
  });

  test(
    'manual sample estimates pH locally and records lack of AI validation',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final directory = Directory.systemTemp.createTempSync('ph_manual_');
      try {
        final image = img.Image(width: 20, height: 20);
        img.fill(image, color: img.ColorRgb8(111, 92, 81));
        final path = '${directory.path}/sample.png';
        File(path).writeAsBytesSync(img.encodePng(image));
        final result = await AnalyzerService.analyze(
          imagePath: path,
          dyeRect: const Rect.fromLTWH(0, 0, 20, 20),
          manualMode: true,
        );
        expect(result.measurement.validationStatus, 'manual_unvalidated');
        expect(
          result.measurement.validationReason,
          contains('no AI dye-pad identity check'),
        );
        expect(result.measurement.ph, inInclusiveRange(0, 14));
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
