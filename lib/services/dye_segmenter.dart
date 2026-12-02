import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'image_geometry.dart';
import 'ph_analyzer.dart';

/// Pixels of the dye paper found inside a cropped region around the user's
/// box. The mask grid covers [region] in EXIF-normalized image pixels.
class DyeMask {
  /// The dye box this mask was computed for.
  final Rect roi;
  final Rect region;
  final int width;
  final int height;
  final Uint8List bits;
  const DyeMask({
    required this.roi,
    required this.region,
    required this.width,
    required this.height,
    required this.bits,
  });

  bool contains(double x, double y) {
    final gx = ((x - region.left) * width / region.width).floor();
    final gy = ((y - region.top) * height / region.height).floor();
    if (gx < 0 || gy < 0 || gx >= width || gy >= height) return false;
    return bits[gy * width + gx] != 0;
  }

  /// One byte per pixel of a patch cropped at integer [bounds]; 1 = dye.
  Uint8List patchMask(Rect bounds) {
    final w = bounds.width.toInt(), h = bounds.height.toInt();
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (contains(bounds.left + x + .5, bounds.top + y + .5)) {
          out[y * w + x] = 1;
        }
      }
    }
    return out;
  }
}

/// On-device dye paper segmentation with MediaPipe's class-agnostic
/// interactive segmenter (magic_touch.tflite, Apache-2.0). The model only
/// separates the pad from its surroundings; it says nothing about identity.
class DyeSegmenter {
  static const assetPath = 'assets/models/magic_touch.tflite';
  static const inputSize = 512;

  /// Seed spread in model pixels; a Gaussian seed held up best on stained pads.
  static const seedSigma = 6.0;
  static const erosionRadius = 2;
  static Uint8List? _model;

  /// Root-isolate only. Null when the model cannot be loaded.
  static Future<Uint8List?> loadModel() async {
    try {
      return _model ??= (await rootBundle.load(assetPath)).buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// A square region around [roi]. On a full photo the model selects the whole
  /// sheet of paper, so the pad must fill a meaningful part of the input.
  static Rect cropFor(
    Rect roi,
    int imageWidth,
    int imageHeight,
    double factor,
  ) {
    final half = math.max(32.0, factor * math.max(roi.width, roi.height) / 2);
    return Rect.fromLTRB(
      math.max(0, roi.center.dx - half).floorToDouble(),
      math.max(0, roi.center.dy - half).floorToDouble(),
      math.min(imageWidth.toDouble(), roi.center.dx + half).ceilToDouble(),
      math.min(imageHeight.toDouble(), roi.center.dy + half).ceilToDouble(),
    );
  }

  /// RGB in [0, 1] plus a Gaussian seed channel, letterboxed to the top left.
  static ({Float32List tensor, int width, int height, Offset seed}) buildInput(
    img.Image image,
    Rect region,
    Offset seed,
  ) {
    final crop = img.copyCrop(
      image,
      x: region.left.toInt(),
      y: region.top.toInt(),
      width: region.width.toInt(),
      height: region.height.toInt(),
    );
    final scale = inputSize / math.max(crop.width, crop.height);
    final width = math.max(1, (crop.width * scale).round());
    final height = math.max(1, (crop.height * scale).round());
    final resized = img.copyResize(
      crop,
      width: width,
      height: height,
      interpolation: img.Interpolation.linear,
    );
    final sx = (seed.dx - region.left) * scale;
    final sy = (seed.dy - region.top) * scale;
    final tensor = Float32List(inputSize * inputSize * 4);
    for (var y = 0; y < inputSize; y++) {
      for (var x = 0; x < inputSize; x++) {
        final i = (y * inputSize + x) * 4;
        if (x < width && y < height) {
          final p = resized.getPixel(x, y);
          tensor[i] = p.r / 255;
          tensor[i + 1] = p.g / 255;
          tensor[i + 2] = p.b / 255;
        }
        final dx = x - sx, dy = y - sy;
        tensor[i + 3] = math.exp(
          -(dx * dx + dy * dy) / (2 * seedSigma * seedSigma),
        );
      }
    }
    return (tensor: tensor, width: width, height: height, seed: Offset(sx, sy));
  }

  /// Keeps the confident component under the seed, eroded so the paper edge
  /// and adjacent shadow are excluded. Null when the result is not a pad-sized
  /// object fully inside the region.
  static DyeMask? postProcess(
    Float32List probabilities, {
    required Rect roi,
    required Rect region,
    required int width,
    required int height,
    required Offset seed,
  }) {
    final raw = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (probabilities[y * inputSize + x] > .5) raw[y * width + x] = 1;
      }
    }
    int? start;
    var best = double.infinity;
    final cx = seed.dx.floor(), cy = seed.dy.floor();
    for (var y = math.max(0, cy - 3); y <= math.min(height - 1, cy + 3); y++) {
      for (var x = math.max(0, cx - 3); x <= math.min(width - 1, cx + 3); x++) {
        final d = (x - cx) * (x - cx) + (y - cy) * (y - cy) + .0;
        if (raw[y * width + x] != 0 && d < best) {
          best = d;
          start = y * width + x;
        }
      }
    }
    if (start == null) return null;

    final component = Uint8List(width * height);
    final queue = <int>[start];
    component[start] = 1;
    for (var head = 0; head < queue.length; head++) {
      final index = queue[head], x = index % width, y = index ~/ width;
      if (x == 0 || y == 0 || x == width - 1 || y == height - 1) return null;
      for (final n in [index - 1, index + 1, index - width, index + width]) {
        if (raw[n] != 0 && component[n] == 0) {
          component[n] = 1;
          queue.add(n);
        }
      }
    }

    final bits = Uint8List(width * height);
    var count = 0;
    for (final index in queue) {
      final x = index % width, y = index ~/ width;
      var keep = true;
      for (var dy = -erosionRadius; keep && dy <= erosionRadius; dy++) {
        for (var dx = -erosionRadius; dx <= erosionRadius; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 ||
              ny < 0 ||
              nx >= width ||
              ny >= height ||
              component[ny * width + nx] == 0) {
            keep = false;
            break;
          }
        }
      }
      if (keep) {
        bits[index] = 1;
        count++;
      }
    }
    final fraction = count / (width * height);
    if (fraction < .002 || fraction > .6) return null;
    return DyeMask(
      roi: roi,
      region: region,
      width: width,
      height: height,
      bits: bits,
    );
  }

  /// Runs in a background isolate. Null on any failure so callers keep the
  /// plain rectangle.
  static DyeMask? segment(img.Image image, Rect roi, Uint8List model) {
    Interpreter? interpreter;
    try {
      interpreter = Interpreter.fromBuffer(model);
      // Retry with more context when the user's box sits inside a large pad.
      for (final factor in const [4.0, 8.0]) {
        final region = cropFor(roi, image.width, image.height, factor);
        final input = buildInput(image, region, roi.center);
        interpreter.getInputTensor(0).data = input.tensor.buffer.asUint8List();
        interpreter.invoke();
        final out = interpreter.getOutputTensor(0).data;
        final probabilities = Float32List.fromList(
          out.buffer.asFloat32List(out.offsetInBytes, out.lengthInBytes ~/ 4),
        );
        final mask = postProcess(
          probabilities,
          roi: roi,
          region: region,
          width: input.width,
          height: input.height,
          seed: input.seed,
        );
        if (mask != null) return mask;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      interpreter?.close();
    }
  }
}

DyeMask? segmentDyeRegion(Map<String, Object> params) => DyeSegmenter.segment(
  PHAnalyzer.loadAndNormalizeImage(params['path']! as String),
  params['roi']! as Rect,
  params['model']! as Uint8List,
);

/// The segmented pad pixels inside [dyeRect], or null to measure the whole box
/// (no mask, a stale mask, or too little overlap to be meaningful).
Uint8List? dyeMaskFor(img.Image image, Rect dyeRect, DyeMask? dyeMask) {
  if (dyeMask == null || dyeMask.roi != dyeRect) return null;
  final mask = dyeMask.patchMask(ImageGeometry.pixelBounds(image, dyeRect));
  return mask.where((v) => v != 0).length >= 16 ? mask : null;
}
