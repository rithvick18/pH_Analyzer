import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ph_analyzer/services/analyzer_isolate.dart';
import 'package:ph_analyzer/services/ph_analyzer.dart';

void main() {
  late Directory directory;
  late String photo;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ph_guidance_');
    // A blue patch matches no calibration anchor under any paper color.
    final image = img.Image(width: 120, height: 80);
    img.fill(image, color: img.ColorRgb8(245, 245, 240));
    img.fillRect(
      image,
      x1: 10,
      y1: 10,
      x2: 49,
      y2: 39,
      color: img.ColorRgb8(30, 60, 200),
    );
    photo = '${directory.path}/input.png';
    File(photo).writeAsBytesSync(img.encodePng(image));
  });
  tearDown(() => directory.delete(recursive: true));

  Object? failure({Rect? bgRect}) {
    try {
      AnalyzerService.analyzeWithCalibration(
        imagePath: photo,
        dyeRect: const Rect.fromLTWH(10, 10, 40, 30),
        bgRect: bgRect,
        source: 'gallery',
        measuredAt: DateTime.utc(2026, 10, 22),
        calibrationJson: File('assets/calibration.json').readAsStringSync(),
      );
      return null;
    } catch (e) {
      return e;
    }
  }

  test(
    'without reference paper, the rejection asks for paper in the photo',
    () {
      final e = failure();
      expect(e, isA<MeasurementQualityException>());
      expect('$e', contains('No reference paper was measured'));
      expect('$e', contains('Measure reference paper'));
    },
  );

  test('with measured reference paper, the rejection is unchanged', () {
    final e = failure(bgRect: const Rect.fromLTWH(70, 10, 30, 30));
    expect(e, isA<CalibrationDistanceException>());
    expect('$e', isNot(contains('No reference paper')));
  });
}
