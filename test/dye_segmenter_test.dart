import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ph_analyzer/models/measurement.dart';
import 'package:ph_analyzer/services/analyzer_isolate.dart';
import 'package:ph_analyzer/services/dye_segmenter.dart';
import 'package:ph_analyzer/services/ph_analyzer.dart';
import 'package:ph_analyzer/services/robust_extractor.dart';
import 'package:ph_analyzer/services/strip_validator_service.dart';

const size = DyeSegmenter.inputSize;

/// A model output with confident squares at the given model-pixel bounds.
Float32List probabilities(List<Rect> blobs) {
  final out = Float32List(size * size);
  for (final b in blobs) {
    for (var y = b.top.toInt(); y < b.bottom; y++) {
      for (var x = b.left.toInt(); x < b.right; x++) {
        out[y * size + x] = .9;
      }
    }
  }
  return out;
}

DyeMask? process(Float32List out, Offset seed, {int width = size}) =>
    DyeSegmenter.postProcess(
      out,
      roi: const Rect.fromLTWH(0, 0, 10, 10),
      region: Rect.fromLTWH(0, 0, width * 2, size * 2),
      width: width,
      height: size,
      seed: seed,
    );

void main() {
  test('crop region contains the box and stays inside the image', () {
    const roi = Rect.fromLTWH(10, 20, 40, 30);
    final region = DyeSegmenter.cropFor(roi, 200, 100, 4);
    expect(region.left, 0);
    expect(region.top, 0);
    expect(region.right, 110);
    expect(region.bottom, 100);
    expect(region.intersect(roi), roi);
    final tiny = DyeSegmenter.cropFor(
      const Rect.fromLTWH(100, 50, 2, 2),
      400,
      400,
      4,
    );
    expect(tiny.width, 64);
  });

  test('input scales RGB to [0, 1], letterboxes, and peaks at the seed', () {
    final image = img.Image(width: 200, height: 100);
    img.fill(image, color: img.ColorRgb8(255, 0, 51));
    final input = DyeSegmenter.buildInput(
      image,
      const Rect.fromLTWH(0, 0, 200, 100),
      const Offset(50, 25),
    );
    expect(input.width, size);
    expect(input.height, size ~/ 2);
    expect(input.seed, const Offset(128, 64));
    final t = input.tensor;
    expect(t[0], closeTo(1, 1e-6));
    expect(t[1], 0);
    expect(t[2], closeTo(.2, 1e-6));
    final padding = ((size - 1) * size) * 4;
    expect(t.sublist(padding, padding + 3), [0, 0, 0]);
    var peak = 0;
    for (var i = 1; i < size * size; i++) {
      if (t[i * 4 + 3] > t[peak * 4 + 3]) peak = i;
    }
    expect((peak % size, peak ~/ size), (128, 64));
    expect(t[peak * 4 + 3], closeTo(1, 1e-6));
  });

  test('keeps only the eroded component under the seed', () {
    final mask = process(
      probabilities([
        const Rect.fromLTWH(100, 100, 60, 40),
        const Rect.fromLTWH(300, 300, 50, 50),
      ]),
      const Offset(130, 120),
    )!;
    var count = 0;
    for (final v in mask.bits) {
      count += v;
    }
    expect(count, (60 - 4) * (40 - 4));
    // Region is twice the model grid, so model pixel (x, y) is image (2x, 2y).
    expect(mask.contains(2 * 103.5, 2 * 120), isTrue);
    expect(mask.contains(2 * 101.5, 2 * 120), isFalse);
    expect(mask.contains(2 * 320, 2 * 320), isFalse);
  });

  test('a seed just off the object still selects it', () {
    final out = probabilities([const Rect.fromLTWH(100, 100, 60, 40)]);
    expect(process(out, const Offset(98, 120)), isNotNull);
    expect(process(out, const Offset(90, 120)), isNull);
  });

  test('rejects objects cut by the crop edge, specks, and whole frames', () {
    expect(
      process(
        probabilities([const Rect.fromLTWH(0, 100, 60, 40)]),
        const Offset(30, 120),
      ),
      isNull,
    );
    expect(
      process(
        probabilities([const Rect.fromLTWH(100, 100, 8, 8)]),
        const Offset(104, 104),
      ),
      isNull,
    );
    expect(
      process(
        probabilities([const Rect.fromLTWH(1, 1, 510, 510)]),
        const Offset(256, 256),
      ),
      isNull,
    );
  });

  test('only a mask for the current box is applied', () {
    final image = img.Image(width: 20, height: 20);
    final bits = Uint8List(400)..fillRange(0, 400, 1);
    const roi = Rect.fromLTWH(2, 2, 10, 10);
    final mask = DyeMask(
      roi: roi,
      region: const Rect.fromLTWH(0, 0, 20, 20),
      width: 20,
      height: 20,
      bits: bits,
    );
    expect(dyeMaskFor(image, roi, mask), hasLength(100));
    expect(dyeMaskFor(image, const Rect.fromLTWH(3, 2, 10, 10), mask), isNull);
    expect(dyeMaskFor(image, roi, null), isNull);
  });

  group('a loose box around a pad on bright paper', () {
    // 40x40 box, centred 20x20 pad, surrounded by clipped white paper.
    final patch = img.Image(width: 40, height: 40);
    img.fill(patch, color: img.ColorRgb8(255, 255, 255));
    img.fillRect(
      patch,
      x1: 10,
      y1: 10,
      x2: 29,
      y2: 29,
      color: img.ColorRgb8(96, 87, 68),
    );
    final mask = Uint8List(1600);
    for (var y = 10; y < 30; y++) {
      mask.fillRange(y * 40 + 10, y * 40 + 30, 1);
    }

    test('is reported as glare without a mask but passes with one', () {
      expect(
        () => StripValidatorService.checkPatch(patch),
        throwsA(isA<MeasurementQualityException>()),
      );
      expect(
        () => StripValidatorService.checkPatch(patch, mask: mask),
        returnsNormally,
      );
    });

    test('measures the pad color, not the paper', () {
      expect(RobustColorExtractor.extract(patch), isNot([96, 87, 68]));
      expect(RobustColorExtractor.extract(patch, mask: mask), [96, 87, 68]);
    });

    test('rejects a mask with too few pad pixels', () {
      expect(
        () => StripValidatorService.checkPatch(
          patch,
          mask: Uint8List(1600)..fillRange(0, 10, 1),
        ),
        throwsA(isA<MeasurementQualityException>()),
      );
    });

    test('full analysis uses the segmented pad', () async {
      final directory = await Directory.systemTemp.createTemp('ph_mask_');
      addTearDown(() => directory.delete(recursive: true));
      final photo = img.Image(width: 120, height: 80);
      img.fill(photo, color: img.ColorRgb8(245, 245, 240));
      img.compositeImage(photo, patch, dstX: 20, dstY: 20);
      final path = '${directory.path}/input.png';
      File(path).writeAsBytesSync(img.encodePng(photo));
      const roi = Rect.fromLTWH(20, 20, 40, 40);
      final bits = Uint8List(120 * 80);
      for (var y = 30; y < 50; y++) {
        bits.fillRange(y * 120 + 30, y * 120 + 50, 1);
      }
      AnalysisResult run(DyeMask? dyeMask) =>
          AnalyzerService.analyzeWithCalibration(
            imagePath: path,
            dyeRect: roi,
            source: 'gallery',
            measuredAt: DateTime.utc(2026, 10, 21),
            calibrationJson: File('assets/calibration.json').readAsStringSync(),
            dyeMask: dyeMask,
          );
      expect(() => run(null), throwsA(isA<MeasurementQualityException>()));
      final result = run(
        DyeMask(
          roi: roi,
          region: const Rect.fromLTWH(0, 0, 120, 80),
          width: 120,
          height: 80,
          bits: bits,
        ),
      );
      expect(result.measurement.dyeRgb, [96, 87, 68]);
    });
  });
}
